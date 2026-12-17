# Issues log

Every problem I hit while building, and how I fixed it. These are my interview stories.

| Date | Step | What broke (exact error) | Why it happened | Fix | How I stop it happening again |
|------|------|--------------------------|-----------------|-----|-------------------------------|
| 2026-12-11 | GH·11 | (example) README push rejected: main is protected | main only accepts pull requests (ruleset from GH·9) | pushed a branch, opened a pull request, squash-merged | always start work with a new branch |
| 2026-12-17 | Step 2 | `/bin/bash: terraform: command not found` (also `az`, `dbt`) in the codespace | the dev container was merged, but the codespace was never rebuilt, so it still ran the default Ubuntu 20.04 image; the container also used `latest` for every tool | pinned the image, features and Python packages (`requirements-dev.txt`); rebuild the codespace | `postCreateCommand` prints `terraform`, `tflint`, `az` and `dbt` versions; start of each session runs `terraform version` |

## How to use it
- Add a row the moment something fails, before you fix it: copy the exact error.
- Blur nothing here: never paste keys, passwords, account IDs or emails into this file.
- Before an interview, pick the 10 best rows and practise telling each as: problem → how I found it → fix → prevention.
