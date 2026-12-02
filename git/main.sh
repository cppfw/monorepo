#!/bin/bash
# main.sh — switch every repository to the main branch at its latest commit:
# the monorepo itself, each repo under repos/, and each app under apps/.
# Run from anywhere: ./git/main.sh

cd "$(dirname "$0")/.." || exit 1
# Repos with uncommitted/untracked changes are still attempted; if the
# fast-forward fails (e.g. a change would be overwritten), the repo is skipped.

usage() {
    cat <<'EOF'
main.sh — switch every repository to the main branch at its latest commit:
the monorepo itself, each repo under repos/, and each application
under apps/.

Repos with uncommitted/untracked changes are still attempted; if the
fast-forward fails (e.g. a change would be overwritten), the repo is skipped.

Usage: main.sh [options]
Options:
  -h, --help       show this help and exit
  -j, --jobs <n>   repositories to update in parallel (default: number of
                   logical processors)
EOF
}

# Default worker count: macOS has no nproc(1), so use sysctl for the number
# of logical processors; elsewhere use nproc(1), falling back to 4.
if [[ "$(uname -s 2>/dev/null)" == "Darwin" ]]; then
    JOBS="$(sysctl -n hw.logicalcpu 2>/dev/null || echo 4)"
elif command -v nproc >/dev/null 2>&1; then
    JOBS="$(nproc)"
else
    JOBS=4
fi

while [[ $# -gt 0 ]]; do
    case "$1" in
        -h|--help) usage; exit 0 ;;
        -j|--jobs)
            [[ -n "${2:-}" ]] || { echo "error: -j/--jobs requires an argument" >&2; usage >&2; exit 1; }
            JOBS="$2"; shift 2 ;;
        --jobs=*)
            JOBS="${1#--jobs=}"; shift ;;
        *) echo "unknown option: $1" >&2; usage >&2; exit 1 ;;
    esac
done

if [[ ! "$JOBS" =~ ^[0-9]+$ ]] || [[ "$JOBS" -lt 1 ]]; then
    echo "error: --jobs must be a positive integer (got: $JOBS)" >&2
    exit 1
fi

YELLOW='\033[1;33m'
PURPLE='\033[0;35m'
GREEN='\033[1;32m'
RED='\033[1;31m'
NC='\033[0m'

# version_ge A B — true when A >= B (numeric version comparison)
version_ge() {
    [[ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -1)" == "$1" ]]
}

# git submodule update --init --jobs <n> parallelizes clones of missing
# submodules; check git support before using it (added in git 2.14).
GIT_VERSION="$(git --version 2>&1 | awk '{print $3}')"
SUBMODULE_JOBS_FLAG=()
if [[ -n "$GIT_VERSION" ]] \
   && version_ge "$GIT_VERSION" "2.14.0" \
   && git help submodule 2>/dev/null | grep -q -- '--jobs'; then
    SUBMODULE_JOBS_FLAG=(--jobs "$JOBS")
else
    printf "${YELLOW}note: git %s has no 'git submodule update --jobs' support; submodule clones will be serial${NC}\n\n" \
        "${GIT_VERSION:-unknown}"
fi

switch_to_main() {
    local dir="$1"
    local name
    name="$(basename "$dir")"

    printf "=== ${PURPLE}${name}${NC}\n"

    if [[ -n "$(git -C "$dir" status --porcelain)" ]]; then
        printf "  ${YELLOW}note: uncommitted changes present${NC}\n"
    fi

    if git -C "$dir" show-ref --verify --quiet refs/heads/main; then
        if ! git -C "$dir" switch main; then
            printf "  ${RED}skipped (cannot switch to main)${NC}\n\n"
            return 1
        fi
    elif git -C "$dir" ls-remote --exit-code --quiet origin main >/dev/null 2>&1; then
        if ! git -C "$dir" switch -c main --track origin/main; then
            printf "  ${RED}skipped (cannot create main tracking origin/main)${NC}\n\n"
            return 1
        fi
    else
        printf "  ${YELLOW}skipped (no main branch locally or on origin)${NC}\n\n"
        return 1
    fi

    if git -C "$dir" fetch --quiet origin main && git -C "$dir" merge --ff-only --quiet origin/main; then
        printf "  ${GREEN}ok (main @ $(git -C "$dir" rev-parse --short HEAD))${NC}\n"
    else
        printf "  ${RED}skipped (cannot fast-forward to latest main)${NC}\n"
        return 1
    fi
    echo
    return 0
}

# Run switch_to_main for every given directory, at most JOBS in parallel.
# Output is captured per repo and printed in the original order afterwards.
# Sets the global parallel_failed to the number of repos that failed, and
# appends each failed repo's path to the global failed_repos list.
parallel_repos() {
    local -a dirs=()
    local d
    for d in "$@"; do
        [[ -e "$d/.git" ]] && dirs+=("$d")
    done
    parallel_failed=0
    [[ ${#dirs[@]} -eq 0 ]] && return 0

    local tmp
    tmp="$(mktemp -d)"
    local idx=0
    for d in "${dirs[@]}"; do
        (
            if switch_to_main "$d" > "$tmp/$idx.out" 2>&1; then
                echo 0 > "$tmp/$idx.code"
            else
                echo 1 > "$tmp/$idx.code"
            fi
        ) &
        while [[ "$(jobs -rp 2>/dev/null | wc -l)" -ge "$JOBS" ]]; do
            sleep 0.1
        done
        idx=$((idx + 1))
    done
    wait

    local failure_count=0
    idx=0
    for d in "${dirs[@]}"; do
        [[ -f "$tmp/$idx.out" ]] && cat "$tmp/$idx.out"
        if [[ -f "$tmp/$idx.code" && "$(cat "$tmp/$idx.code")" != "0" ]]; then
            failure_count=$((failure_count + 1))
            failed_repos+=("${d%/}")
        fi
        idx=$((idx + 1))
    done
    rm -rf "$tmp"
    parallel_failed=$failure_count
    return 0
}

failed=0
failed_repos=()

echo "=============================="
printf "=== ${YELLOW}monorepo switch to main${NC} ===\n"
echo ""

if switch_to_main "."; then
    if git submodule update --init "${SUBMODULE_JOBS_FLAG[@]}"; then
        printf "  ${GREEN}submodules initialized${NC}\n"
    else
        printf "  ${RED}skipped (git submodule update --init failed)${NC}\n"
        failed=$((failed + 1))
        failed_repos+=("monorepo submodule init")
    fi
else
    failed=$((failed + 1))
    failed_repos+=("monorepo")
fi

echo "=============================="
printf "=== ${YELLOW}repos switch to main (parallel, -j %s)${NC} ===\n" "$JOBS"
echo ""

parallel_repos repos/*/
failed=$((failed + parallel_failed))

echo "=============================="
printf "=== ${YELLOW}apps switch to main (parallel, -j %s)${NC} ===\n" "$JOBS"
echo ""

parallel_repos apps/*/
failed=$((failed + parallel_failed))

echo ""
if [[ "$failed" -eq 0 ]]; then
    printf "${GREEN}all repositories on main${NC}\n"
else
    printf "${YELLOW}%d repository(ies) failed to switch to latest main:${NC}\n" "$failed"
    for r in "${failed_repos[@]}"; do
        printf "  ${RED}- %s${NC}\n" "$r"
    done
fi
