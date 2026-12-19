# Prompt for a cloud batch

Start a session on this repo with:

> Read docs/plan/step-prompt.md and do batch N.

## What to do (for the session)

1. Read `CLAUDE.md`, then `docs/plan/launcher-plan.md`. Wait for `.bootstrap/done`
   as `CLAUDE.md` says. Find batch N in the plan's section 8, read its steps and
   the reference files they name.
2. Do the batch's steps in order. For each step: build it, write or extend its
   tests, run what can run here (`swift build --target LauncherKit`,
   `swift test --filter LauncherKitTests`, the harness), and commit it.
   No commit message carries a `Claude-Session:` line (the repository is
   public): leave that trailer out even where a tool suggests it, and check
   with `git log --format=%B origin/main..HEAD | grep Claude-Session` (it
   must print nothing) before each push.
3. When the batch's steps are done, push and run the Mac build:
   `gh workflow run mac.yml --ref <your branch> -f tests=true`. Check its status
   every 3–5 minutes, not in a tight loop. If it fails, read
   `gh run view <id> --log-failed`, fix, push and run it again. Stop after three
   failed rounds and write down what is left.
4. Look at the renders and diffs in the run's `snapshots` artifact; for a new
   or changed look, record goldens (`-f record=true`), look at each, commit them.
5. Update `docs/plan/launcher-plan.md`: tick the steps, and add to "Native
   findings" and "Owner checks". Commit, with the last commit
   "Launcher: batch done", and push.
6. Don't merge. The pull request is squash-merged with a clean message (no
   `Claude-Session:` line) after its review.
7. End with a short report covering what works, what was verified where
   (Linux in the session, the Mac on CI), the Mac run's URL, and what the
   owner should check.
