# Deploy handoff: put the December 2026 release live

For a Claude Code session running **on the owner's Mac** (a cloud session cannot deploy).
Paste this whole file as the first message, or tell the session to read it.

## The job

Deploy the current `main` branch of `wsethbrown/wss` to production
(whiskeysharesociety.com), check it, and report. Nothing else.

## Before you start

1. Read `.claude/skills/wss-production-launch/SKILL.md` in the repo. It is the runbook and it
   wins over this file where they differ. It says which folder on this Mac deploys are run
   from; the owner keeps deploy copies at `~/wss-deploy` and `~/Documents/wss-deploy-clean`.
   If it is not clear which one is current, ask the owner. Do not deploy from
   `~/Documents/wss`, the development copy.
2. Docker Desktop must be running.
3. The owner is not a command-line person. If you need them to do something, give one exact
   command at a time and say what it does.

## Preconditions (stop and tell the owner if any fails)

- Pull request 60 (`explore/two-concepts` into `main`) is **merged**. If it is still open,
  stop: the owner merges it, or asks you to. Do not deploy a branch other than `main`.
- CI for the commit at the tip of `main` is green (all six checks). The deploy command
  checks this itself and refuses otherwise. Do not use `--force`.
- `/concepts/1` to `/concepts/4` are gone from the code: `config/routes.rb` has no
  `concepts` route and `app/views/home/` has no `concept_*` file. **The concept pages must
  not reach the live site.** If you find them, stop.

## Steps

All in the deploy folder. Never print the contents of the secrets file or any key.

1. Bring the folder to the tip of `main` (`git fetch`, check out `main`, fast-forward only).
   No uncommitted changes may remain.
2. Load the production secrets into the shell: `source ~/.wss-production.env`
3. Record what is live now, for rollback: `bin/kamal-deploy app version`
4. Take a database backup and confirm it finished: `bin/kamal-deploy backup`
   This release runs nine migrations if production is still on the 20 November code, and
   two of them rewrite data (`CarryTastingNotesIntoSections`,
   `PourLabelsWithoutTheMiddleDot`). Do not continue without a finished backup.
5. Deploy: `bin/kamal-deploy deploy`
6. Check the live site: `bin/smoke`
7. Also confirm by hand:
   - `https://whiskeysharesociety.com/up` answers 200.
   - `https://whiskeysharesociety.com/concepts/1` answers 404.
   - The homepage shows the founding panel as a photo band with the story overlapping it.
   - `bin/kamal-deploy logs` shows no errors in the first minutes, and the job container is up.

## If something goes wrong

- A failed deploy leaves the old version running. Read the error, report it, do not retry
  blindly and do not use `--force`.
- If the new version is live and broken: `bin/kamal-deploy rollback VERSION` with the version
  recorded in step 3. A rollback changes the code, not the database; the migrations stay
  run. Tell the owner at once, with the backup's name from step 4.

## Rules

- Do not delete Docker volumes and do not run any `docker ... prune`.
- Do not change code, secrets, DNS or Stripe settings. Do not touch `.claude/settings.local.json`.
- Do not push, merge or approve anything unless the owner asks in their own words.

## Report back

The version that was live before, the version live now, the backup's name, the `bin/smoke`
result, the status codes for `/up` and `/concepts/1`, and anything in the logs worth a look.
