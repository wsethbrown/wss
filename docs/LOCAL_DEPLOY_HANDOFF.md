# Handoff: deploying from the owner's Mac

Written 12 December 2026 for a Claude Code session running locally in `~/Documents/wss`.
A cloud session cannot reach the Mac, the production secrets or the server, so the deploy
itself has to happen here. This is the short version: what the system is, where it runs, and
the exact steps to update it. Where this document and a file it names disagree, the file wins.

The repository is public. This document holds no secrets, no server address, no customer
data and no email addresses. Keep it that way.

## Before you do anything

- Read `CLAUDE.md`, then `.claude/skills/wss-orientation`, then
  `.claude/skills/wss-production-launch` (the full operations runbook) and
  `.claude/skills/wss-testing`.
- Production is live and takes real payments (Stripe live mode). Do not deploy, merge, roll
  back or change DNS unless the owner asks in their own words, in this session.
- Never print, log or paste the contents of `~/.wss-production.env`, `config/master.key`,
  `.env`, or any key or token. Check that a variable exists by name only.
- Real customer data is on this Mac (the local database is a production restore). Do not
  print email addresses or send them anywhere.
- The owner is not a command-line person. Give one exact command at a time, each in its own
  block, with one plain sentence on what it does. Tell them what a deploy contains before it
  runs.
- Never delete Docker volumes and never run any `docker ... prune`. The local database lives
  in a volume.
- Two other folders on the Mac, `~/wss-deploy` and `~/Documents/wss-deploy-clean`, were used
  for earlier production deploys. Do not touch them unless the owner asks. If it is unclear
  which folder the owner wants to deploy from, ask.

## Architecture in one screen

A conventional Rails monolith. No separate frontend, no Node build, no Redis in production.

| Layer | Choice |
|---|---|
| Framework | Ruby 3.4.12, Rails 8.1 |
| Database | PostgreSQL 15 (four logical databases: primary, cache, queue, cable) |
| Frontend | Hotwire (Turbo, Stimulus), server-rendered ERB, importmap, Propshaft, Tailwind v4 |
| Auth | Devise, magic links, OmniAuth (Google; Apple only when configured), admin invitations |
| Authorization | Pundit |
| Payments | Stripe Checkout and webhooks at `POST /webhooks/stripe`; credits ledger in `credit_transactions` |
| Jobs, cache, websockets | Solid Queue, Solid Cache, Solid Cable |
| Files | Active Storage on Cloudflare R2 |
| Mail | Action Mailer over Resend SMTP |
| Errors and logs | Sentry; lograge, one line per request |

Queues (`config/queue.yml`): one worker for `default` and `mailers`, and a separate
single-thread worker for `renders` so a LibreOffice render can never hold up a sign-in email.
Scheduled jobs (`config/recurring.yml`): nightly database backup, Sunday restore drill,
hourly clearing of finished jobs, daily monthly-credit grant.

## Hosting

| Piece | Where |
|---|---|
| Server | One VPS (OVHcloud, since the November 2026 relaunch). Its address is under `servers:` in `config/deploy.yml` and nowhere else. Kamal logs in as root over SSH with the Mac's key. |
| Containers | Kamal service `wss`: a `web` role and a `job` role (`bin/jobs`) from one image, a Postgres 15 accessory (`wss-db`, bound to localhost on the server), and Kamal's proxy. |
| Image registry | GitHub Container Registry, image `wsethbrown/wss` |
| DNS and TLS | Cloudflare, proxied, SSL mode Full. Hosts: the apex and `www`. |
| Uploads and backups | Cloudflare R2. Nightly dumps under `db-backups/`, 14 kept. The server's `wss_storage` volume is scratch only. |
| Mail | Resend, from a verified sending subdomain. Senders off that subdomain are rejected. |
| Health check | `/up` |

## What the Mac needs

- Docker Desktop running. There is no local Ruby; `bin/kamal-deploy` runs the official Kamal
  image against this folder.
- `~/.wss-production.env` (outside the repo, mode 600) holding every production secret.
  `.kamal/secrets` only refers to them by name, so forgetting to load the file deploys with
  empty secrets.
- `config/master.key` present in the deploy folder (it is not in git).
- The `gh` command signed in, because the deploy gate asks GitHub for the CI result.
- An SSH key in `~/.ssh` that the server accepts.

## Deploying an update

`bin/kamal-deploy deploy` ships whatever is committed at HEAD of the folder it runs in. It
refuses when there are uncommitted changes, when HEAD is not pushed, or when the CI run for
HEAD is not green. It runs migrations as the container starts and then runs `bin/smoke`.

1. Load the production secrets into this terminal. This prints nothing, and every
   `bin/kamal-deploy` command needs it:
   ```bash
   source ~/.wss-production.env
   ```
2. See what production is running now, then agree with the owner which branch and commit
   is going out and tell them what it contains:
   ```bash
   bin/kamal-deploy app version
   ```
3. Check the tree is clean and pushed, and that CI is green for that commit:
   ```bash
   git status
   ```
   ```bash
   gh run list --commit "$(git rev-parse HEAD)" --limit 1
   ```
4. If the deploy carries a migration that deletes or rewrites data, take a backup first:
   ```bash
   bin/kamal-deploy backup
   ```
5. Deploy. The image is built for amd64 under emulation on an Apple Silicon Mac, so expect
   ten minutes or more:
   ```bash
   bin/kamal-deploy deploy
   ```
6. The wrapper finishes with the smoke check. To run it again by hand:
   ```bash
   bin/smoke
   ```
   A green deploy only proves the container booted. The smoke check walks the pages that
   matter. Then ask the owner to look at the live site and sign in.

If the smoke check fails, the new version is live and broken. Tell the owner and offer a
rollback; do not roll back unasked.

## Other controls

All of these need step 1 first.

| Command | What it does |
|---|---|
| `bin/kamal-deploy app version` | Which version (git commit) is running |
| `bin/kamal-deploy logs` | Follow production logs |
| `bin/kamal-deploy console` | Rails console on production |
| `bin/kamal-deploy shell` | A shell in the app container |
| `bin/kamal-deploy dbc` | Database console |
| `bin/kamal-deploy backup` | Take a database backup to R2 now |
| `bin/kamal-deploy rollback VERSION` | Go back to an earlier image |
| `bin/kamal-deploy app boot` | Restart the app so changed secrets take effect |
| `bin/kamal-deploy deploy --force` | Skip the CI gate. Emergencies only, and only when the owner says so. |

## Rules for updates

- Never deploy on a red or unverified suite. Never judge a test run by a pipeline's exit
  code: write the run to a file and look for the text ` 0 failures, 0 errors`.
- A rollback changes the code, not the database. A migration that has run stays run, so a
  migration must be one the previous version can live with.
- A setting under `env.clear` in `config/deploy.yml` (such as the Maps switch) changes with
  a commit plus a deploy.
- To change a secret: edit `~/.wss-production.env`, load it again, run
  `bin/kamal-deploy app boot`. Then run `bin/backup-secrets`.
- To add a secret: add it to the Mac file, to `.kamal/secrets`, to `env.secret` in
  `config/deploy.yml` and to the variable list in `bin/kamal-deploy`, then deploy.
- `DATABASE_HOST` must stay `wss-db`. Never add `ALLOW_MISSING_STRIPE`.
- Keep the Docker base image on `-slim-bookworm`: its `pg_dump` matches Postgres 15.
- Losing `config/master.key` signs everyone out; losing the `AR_ENCRYPTION_*` values cannot
  be undone. `bin/backup-secrets` backs both up.

## When something goes wrong

| Symptom | First look |
|---|---|
| "Docker Desktop isn't running" | Start Docker Desktop, try again. |
| The gate says CI is running, failed or not found | Wait or fix. Do not reach for `--force`. |
| Registry or SSH login fails | The secrets were not loaded in this terminal, or the SSH key is not available. Check by name only. |
| App will not boot after deploy | `bin/kamal-deploy logs`. A missing Stripe key or price id stops boot on purpose. |
| Magic links do not arrive | `SMTP_ADDRESS` empty means mail is dropped silently; then check the Resend dashboard. |
| The server itself is gone | `bin/relaunch-production` and `docs/relaunch.md`. |

## State on 12 December 2026

- `main` was last updated 20 November 2026. The work since then is in two draft pull
  requests into `main`: 39 (`claude/sleepy-thompson-wfneis`) and 60 (`explore/two-concepts`,
  which contains 39 plus the December design work). Merging is the owner's decision.
- Which commit production is running is not recorded in the repo. Check with
  `bin/kamal-deploy app version` before proposing a deploy.

## Where the detail lives

| Subject | File |
|---|---|
| Operations runbook | `.claude/skills/wss-production-launch/SKILL.md` |
| Deploy configuration | `config/deploy.yml`, `.kamal/secrets`, `bin/kamal-deploy`, `bin/smoke` |
| New server | `docs/relaunch.md`, `docs/relaunch-handoff.md`, `bin/relaunch-production` |
| Where each secret comes from | `docs/launch-checklist.md` |
| Local stack (`./wss up`, port 3000) | `.claude/skills/wss-dev-environment/SKILL.md` |
| Tests and the gate | `.claude/skills/wss-testing/SKILL.md` |
| Money rules | `.claude/skills/wss-payments-credits/SKILL.md` |
| Pending work | `.claude/skills/wss-backlog/SKILL.md`, GitHub Issues |
