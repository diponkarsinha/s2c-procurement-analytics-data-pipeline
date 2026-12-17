# Issues log

Every problem I hit while building, and how I fixed it. These are my interview stories.

| Date | Step | What broke (exact error) | Why it happened | Fix | How I stop it happening again |
|------|------|--------------------------|-----------------|-----|-------------------------------|
| 2026-12-11 | GH·11 | (example) README push rejected: main is protected | main only accepts pull requests (ruleset from GH·9) | pushed a branch, opened a pull request, squash-merged | always start work with a new branch |
| 2026-12-17 | Step 2 | `/bin/bash: terraform: command not found` (also `az`, `dbt`) in the codespace | the dev container was merged, but the codespace was never rebuilt, so it still ran the default Ubuntu 20.04 image; the container also used `latest` for every tool | pinned the image, features and Python packages (`requirements-dev.txt`); rebuild the codespace | `postCreateCommand` prints `terraform`, `tflint`, `az` and `dbt` versions; start of each session runs `terraform version` |
| 2026-12-17 | Step 3 | `create_tfstate.sh` stopped with no message; the resource group existed but no storage account | `set -o pipefail` + `tr -dc ... </dev/urandom \| head -c 6`: `head` closes the pipe, `tr` gets SIGPIPE (exit 141), so the script exits silently | random suffix made with Python `secrets` (no pipe); re-ran the script, it reuses existing objects | the script prints `state storage ready` as its last line; no output = failed; avoid `\| head` on endless streams under pipefail |
| 2026-12-17 | Step 3 | a saved Terraform plan file (`infra/azure/tfplan-dev`) was committed and pushed to a public pull request; plan files hold sensitive variables and IDs in plain text | the `tfplan` ignore line was appended to a `.gitignore` with no final newline and became `.idea/tfplan`, so plan files were not ignored; `git add -A` picked it up | closed that pull request, redid the change on a clean branch, fixed `.gitignore` (`tfplan*`); old branch to be deleted and GitHub asked to purge cached views | check `git check-ignore` on a dummy plan file; stage files by path, never `git add -A`; scan staged diff for emails and IDs before every push |
| 2026-12-17 | Step 4 | workflow `terraform` ended with `startup_failure` (no job ran); `checks` failed: `Neither Terraform nor OpenTofu binary could be found` | a called (reusable) workflow cannot get more permissions than its caller: caller jobs had only `contents: read`, the apply job asks for `id-token: write`; the lint runner had no Terraform for the `terraform_fmt` hook | gave each `apply-*` caller job `id-token: write`; added `setup-terraform` to the lint job | `actionlint` on every workflow change; a startup_failure means "check permissions and `uses:` paths" first |

## How to use it
- Add a row the moment something fails, before you fix it: copy the exact error.
- Blur nothing here: never paste keys, passwords, account IDs or emails into this file.
- Before an interview, pick the 10 best rows and practise telling each as: problem → how I found it → fix → prevention.
