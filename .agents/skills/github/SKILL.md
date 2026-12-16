---
name: github
description: Access GitHub (repos, CI runs, job logs, releases, issues, PRs). Use when you need to interact with GitHub.
---

# GitHub — Skill

Use the `gh` CLI to access GitHub (e.g. CI runs and job logs, releases, issues, PRs, API requests).

# Rules for making changes

- Any changes must be made via Pull Request (PR).
- When submitting a new issue assign it to `igagis` (e.g. `gh issue create ...` followed by `gh issue edit <number> --add-assignee igagis`).
- When creating a PR for a corresponding GitHub issue, add "Fix #XX" as the first line of the PR description, where `XX` is the issue id. This makes GitHub close the issue automatically as soon as the PR is merged. The format of the string must be strictly followed (`Fix #XX`).
- Pushing can be done using `git` via ssh.
- After creating a PR, give a direct link to that PR so that a user could click it.
- When addressing any comments on a PR, always reply to those comments about what was done.
- Do not resolve PR comments yourself, reviewer should do it if all is ok.
- After creating a PR, invite `igagis` to review it and assign the PR to `igagis` using `gh`.
- Once the PR CI is green, the PR can be merged using `gh`.
- After the PR is merged, remove the PR branch (the local branch and the remote branch).
- When making a PR to a submodule of the monorepo, do not make a PR to bump the monorepo submodule pointer to the new commit.
