# Whiskey Share Society: complete handoff

Written 12 December 2026 for an engineer or AI agent (Gemini) picking this project up cold.
It covers what the site is for, how it looks and why, how the code is built, where it runs,
and how it is updated. It is a map: each section ends with the file that holds the full
detail, and where this document and that file disagree, the file wins.

The repository is **public**. This document deliberately contains no secrets, no server
address, no customer data and no email addresses. Keep it that way.

## Contents

1. Read this first
2. What the site is
3. The business model
4. The owner and how to work with them
5. House rules that must not be broken
6. Repository, branches and open work
7. Architecture
8. The domain, area by area
9. Design
10. The homepage
11. Local development
12. Testing and CI
13. Hosting
14. Deploying, updating and rolling back
15. Secrets
16. Backups, restore and disaster recovery
17. Open design item: the founding photograph
18. Open issues, owner decisions and backlog
19. Known traps
20. Where everything is written down

---

## 1. Read this first

- **The instruction files were written for Claude Code.** `CLAUDE.md` at the root is the
  project's standing instruction file; the folders under `.claude/skills/wss-*/SKILL.md` are
  plain markdown runbooks, one per area. Nothing loads them for you automatically. Read
  `CLAUDE.md`, then `.claude/skills/wss-orientation/SKILL.md`, then the skill for whatever
  area you are about to touch. `GEMINI.md` at the root points here.
- **Production is live and takes real money.** Stripe is in live mode. A mistake in credits,
  webhooks or access rules costs real members real dollars.
- **The owner is not a command-line person.** See section 4.
- **Do not deploy, merge or approve anything unless the owner asks in their own words.**

## 2. What the site is

Whiskey Share Society (WSS), at whiskeysharesociety.com, grew out of a group of friends who
took monthly turns: one person is given a whiskey topic, researches it, and presents a
**narrative slide deck** with a bottle chosen to carry the story. The site packages that
ritual for other groups.

It has four parts that feed each other:

| Part | What it is | Who can use it |
|---|---|---|
| **Deck library** (`/presentations`) | Finished tasting-night packages: a slide deck, a read-aloud script, a research outline, a pour list, a scorecard. Each has a story teaser, preview slides, and a Present mode. | Anyone browses. Buy a deck outright, or unlock it with a member's credit. |
| **Societies** (`/societies`) | Clubs, public or private, with members, officers, admins, invite links, events and RSVPs. | Joining a public society is free. Creating and running one needs a paid membership. |
| **Tasting record** (`/reviews`, `/bottles`) | A public bottle database with half-step ratings, tasting notes, a flavor wheel, event pours (optionally secret until the night ends), society review boards and verdicts. | Free for every account. This is the everyday reason to come back. |
| **Membership** (`/membership`) | A Stripe subscription. | Paid. |

The loop the homepage tells: **pick a deck, gather the table, pour, keep the record.**

## 3. The business model

Source of truth for benefit copy: `app/models/membership.rb` (`BENEFITS` and `FREE`).
Full rules: `.claude/skills/wss-membership-model/SKILL.md` and `wss-payments-credits`.

- **Free account:** join public societies, write reviews, rate and favorite bottles, follow
  tasters and societies, buy any deck outright and own it forever.
- **Paid membership:** one deck credit every month, the right to create and run a society,
  and access to credit-unlocked decks for as long as the membership is active.
- **Plans:** monthly, quarterly, yearly. All three unlock the same things; they differ only
  in price and billing cadence. Plus a **founding** offer capped at 50 slots (two founding
  prices, one of them society-only with no deck credit). Founding status, once revoked, is
  gone for good.
- **Prices are never hard-coded.** They are read live from Stripe through
  `SubscriptionProducts` (cached one hour) and shown on the homepage, `/membership` and the
  admin revenue estimate from that one source.
- **Two ways to hold a deck:** bought directly (owned forever) or unlocked with a credit
  (access only while the membership is active). A user can hold a mix. A paid checkout over a
  credit unlock upgrades the row to direct.
- **Credits are never wiped when a membership ends.** They simply cannot be spent until the
  member is active again.
- **Free decks** (price 0) are claimed instantly without Stripe.
- **Refunds** are the owner's manual action in the Stripe dashboard. There is no in-app
  refund flow. Do not build one unasked.

## 4. The owner and how to work with them

- One owner, who is also the product's author, admin and deployer. They work from a Mac.
- **Give short, exact instructions, one command at a time**, each in its own copy-able
  block. Say what the command does in plain words. Never hand over a chain of five commands.
- The owner reviews work by looking at the site, so show screenshots at desktop (1280 to
  1440px) and phone (390px) widths.
- **Copy is the owner's.** Reuse existing words. Any new sentence, label or claim is listed
  for approval before it ships. No invented reviews, numbers, ratings or guarantees, ever.
- **American spelling** in everything (owner, 23 November 2026). Exceptions: quotations keep
  their source's spelling; a deck or page about a British subject may use British spelling.
  "Whisky" and "whiskey" follow the bottle or the country.
- **No italics** anywhere except emphasis an author writes inside a deck's reading text
  (owner, December 2026).
- Unfinished work becomes a GitHub issue before the session ends. The repo is public, so an
  issue never holds a secret, customer data, an email address, a server detail or an unfixed
  security weakness; those go to the owner privately.
- When the owner marks a feature complete, commit and push.
- Listen for what the owner is actually objecting to. Section 17 records a case where the
  first reading was wrong.

## 5. House rules that must not be broken

Each of these was a real bug or a real incident. The full list is in `CLAUDE.md`.

**Auth**
- Four sign-in paths, no others: Devise password; magic link (`Auth::MagicLinkService`);
  OmniAuth (Google always, Apple only when the `APPLE_*` variables are set); and admin
  invitations (`Auth::InvitationService`, a 14-day single-use link).
- Never hand-roll an OAuth callback. Never disable OAuth or JWT signature verification.
- There is no two-factor sign-in. The old columns remain in the table, ignored.

**Admin**
- Roles are the `users.admin_role` enum: none, limited, full. `User#admin?` is true for
  either admin tier; `User#can_delete?` only for full. Never check admin by email domain.
  Never add `admin_role` to a permitted-params list.

**Credits and money**
- `credit_transactions` is the ledger and the single source of truth. `users.credits` is a
  cache recomputed from it. **Never write `users.credits` directly.** Every change goes
  through `CreditTransaction.record!`, `use_credit`, `grant_welcome_credit` or
  `grant_monthly_credit`, under `user.with_lock`.
- Stripe webhooks are processed once each, through the `StripeEvent` claim table.
- The welcome credit is granted on `invoice.payment_succeeded` with
  `billing_reason == "subscription_create"` and on the verified checkout return, never on
  `customer.subscription.created`. Its dedup is a description prefix within 24 hours. Do not
  "tidy" either rule.

**Secrets and logs**
- No `.pem`, `.key`, `.env` or `*.log` in git. Never print, log or commit a credential.
- Never log tokens, sessions, full params, or raw magic-link, invite or RSVP tokens.
- **Logging is part of done.** State changes at `info`, refusals at `warn`, every rescue at
  `error`, silent early returns at `info`, always with ids (`user 42`, `event 17`).

**Privacy**
- Private societies are invite-only and enforced at every layer (scope, `show?`, `join?`,
  profiles, autocomplete). A review from a private society's event shows the event title and
  date, unlinked, and "A private society", for every viewer.

**Process**
- Test first. The suite must be green before a commit and before any deploy.
- Never skip, disable or quarantine a test to get green.
- After any migration, commit the regenerated `db/schema.rb` in the same commit.

## 6. Repository, branches and open work

GitHub: `wsethbrown/wss`, public, default branch `main`.

```
main                               last updated 20 November 2026
 └─ claude/sleepy-thompson-wfneis   146 commits ahead of main. The main working branch.
     │                              Draft pull request 39 into main.
     └─ explore/two-concepts        14 commits ahead. Homepage concept studies plus December
         │                          design fixes. (On the owner's Mac this branch is checked
         │                          out under the local name concept4-work.)
         └─ claude/eager-knuth-1l6uxa   Draft pull request 59 into explore/two-concepts.
```

- **Pull request 59** (draft, all six CI checks green): two design-checker fixes, a Brakeman
  fix in `HomeController#concept`, nine link arrows made into proper `with_arrow` spans, the
  `duotone--crisp` photograph variant, a re-cut founding photograph, and this document.
  One small copy change in it awaits the owner: on the concept 2 bourbon slide the proof
  ladder's arrows became commas.
- **Pull request 39** (draft): the whole November and December program, waiting to merge
  into `main`.
- Eleven Dependabot pull requests are open and untouched.
- **What production is running is not recorded here.** The site answered 200 on its health
  check on 12 December 2026. To see the deployed version, the owner runs
  `bin/kamal-deploy app version` on the Mac.
- On the owner's Mac the working copy is `~/Documents/wss`. Two other folders,
  `~/wss-deploy` and `~/Documents/wss-deploy-clean`, are for production deploys. **Do not
  touch them** unless the owner asks.

## 7. Architecture

A conventional Rails monolith. No separate frontend app, no API clients, no microservices.

| Layer | Choice |
|---|---|
| Language and framework | Ruby 3.4.12 (`.ruby-version`), Rails 8.1 |
| Database | PostgreSQL 15 |
| Frontend | Hotwire (Turbo and Stimulus), server-rendered ERB, importmap (no Node build), Propshaft |
| CSS | Tailwind v4. Tokens and components in `app/assets/tailwind/application.css`; page styles such as `app/assets/stylesheets/home/index.css` |
| Auth | Devise, OmniAuth (Google, Apple), hand-rolled sessions in `AuthController` |
| Authorization | Pundit policies in `app/policies/` |
| Payments | Stripe Checkout, customer portal, webhooks at `POST /webhooks/stripe` |
| Jobs, cache, websockets | Solid Queue, Solid Cache, Solid Cable (all database-backed; no Redis in production) |
| Files | Active Storage, on Cloudflare R2 in production |
| Mail | Action Mailer over Resend SMTP |
| Bot check | Cloudflare Turnstile on sign-up (off unless both keys are set) |
| Errors and logs | Sentry; lograge with token path segments scrubbed |
| Deploy | Kamal 2, Docker image on GitHub Container Registry |

**Code layout**

- `app/models/` 32 models. `app/controllers/` with namespaces `admin/`, `events/`,
  `bottles/`, `presentations/`, `reviews/`, `users/`, `account/`.
- `app/services/` `Auth::*`, `Presentations::CheckoutFulfillment`, `SubscriptionProducts`,
  `SubscriptionRevenue`, `DeckImport`, `DeckPackageImport`, `HomepageFeature`, `Turnstile`,
  `EventIcs`, `Og::SocietyCard`, `MailingList::SignupService`, `UnusedAccounts`.
- `app/jobs/` `MonthlyCreditJob`, `DatabaseBackupJob`, `BackupRestoreDrillJob`,
  `DeckImportJob`, `DeckSlideRenderJob`, `EventNotificationJob`, `EventReminderJob`.
- `app/javascript/controllers/` about 35 Stimulus controllers. The large ones:
  `story_frame_controller.js`, `story_glass_controller.js`, `appear_controller.js`,
  `concept_*_controller.js`, `slide_viewer_controller.js`.
- `tools/decks/` Python tools that build a deck package outside the app.

**Tables** (application ones): users, societies, society_memberships, society_invitations,
society_activities, society_applications (unused, kept pending the owner), events,
event_rsvps, event_bottles, event_comments, presentations, presentation_bottles,
presentation_reviews, presentation_tags, tags, user_tags, user_presentations,
credit_transactions, stripe_events, download_logs, bottles, bottle_edits, reviews,
review_votes, review_reports, favorites, shelf_items, notifications,
mailing_list_subscribers, activity_logs, plus Active Storage and Solid Queue tables.
See `db/schema.rb`.

**Queues** (`config/queue.yml`): one worker for `default` and `mailers` (3 threads); a
separate single-thread worker for `renders`, so a LibreOffice render can never starve
sign-in email.

**Scheduled jobs** (`config/recurring.yml`): nightly database backup; weekly restore drill
on Sunday; hourly clearing of finished queue jobs; `MonthlyCreditJob` daily.

A full review of the backend, with findings by severity and what was fixed, is in
`docs/redesign/ARCHITECTURE_REVIEW.md` and `docs/redesign/TASKS.md`.

## 8. The domain, area by area

### Sign-in (`wss-auth`)
- One page, `/auth`: Google button, Apple button when configured, magic link (the primary
  method), and a password toggle.
- Magic links are single-use, HMAC-digested, 15 minutes. For an address with no account, the
  request creates **no user row**; opening the link shows a confirm page and the account is
  created by the POST from its button. This exists because a script once typed about 89
  harvested addresses into the form and mail scanners that follow links created an account
  for each. `rake users:purge_unused` removes that junk (dry run unless `CONFIRM=1`).
- Rate limits on sign-in, email check, magic link, email change and invitations. Cloudflare
  ranges are trusted proxies so the per-address limits see real visitors.
- Self-service account deletion is switched off (it redirects to `/contact`). What a real
  deletion service must do is in `docs/redesign/ACCOUNT_DELETION.md`, waiting on the owner.

### Payments and credits (`wss-payments-credits`)
- Checkout: `SubscriptionsController` and `Presentations::PurchasesController` build Stripe
  Checkout sessions. Return pages verify with Stripe before granting anything; a forged
  `?subscription=success` grants nothing.
- Webhooks: signature checked, claimed in `stripe_events`, state written from a fresh
  `Stripe::Subscription.retrieve`, events for a non-current subscription ignored, stale
  claims re-claimed after 10 minutes, fulfillment errors return 5xx so Stripe retries.
- Monthly credit: one per member per billing month on every plan, keyed by a unique
  `grant_key`, granted by the daily job, the renewal webhook or the admin button, whichever
  comes first. `rake credits:owed` reports only.
- Downloads: paid files are served through 5-minute service URLs after an access check, and
  logged in `download_logs`.

### Societies and events (`wss-societies`)
- `SocietyMembership` (roles member, officer, admin) has nothing to do with paid membership.
  Keep the two words apart.
- Private societies: invite link (`/invite/:token`, a GET shows a confirm page, the POST
  joins; regenerating the link revokes old ones) or an email invitation to an existing
  account. A signed-out visitor with a link sees a peek with no member identities.
- The founder cannot be demoted or removed. Officers cannot touch admins.
- Events: nested under societies, RSVP yes, maybe or no with Turbo Stream updates, an
  optional host, "table talk" comments (deliberately not a forum), reminders, calendar
  files, emailed RSVP links that confirm before recording. Each event stores its own time
  zone, set once at creation; mail renders in it.

### Tasting record (`wss-reviews`, `wss-community`)
- Bottles at `/bottles/<slug>`, reviews at `/reviews`. Ratings 0.5 to 5.0 in half steps.
  One review per person per bottle per tasting context.
- Event pours can be secret until the event ends; nobody, the organizer included, can review
  a secret pour early.
- Society review board: average of each member's latest review. The owner ruled that this
  stays a plain average. Do not add weighting.
- Scores are shown with one tasting glass beside the number (`shared/_score`). Stars survive
  only as the input control.
- Follows are `Favorite` rows on a user or a society. Counts are public, who follows whom is
  private. The Century badge marks 100 or more followers. Upvotes only, no downvotes.
- Moderation is after publication: members report, admins act from the Moderation page.

### Decks (`wss-deck-pipeline`, `wss-deck-creation`, `wss-deck-outline`, `wss-deck-speaker-notes`)
- A deck is made outside the app with `tools/decks/build.py`, which produces a package
  folder (`deck.json`, script, pptx, two PDFs, slide images). `rake decks:load DIR=...`
  loads packages as drafts. Admin can also upload a package or import a pptx, ppt or pdf.
- Two iron rules of import code: read an upload **once** and give each consumer its own
  `StringIO`; **LibreOffice never runs in the web process**.
- Non-owners see a teaser: the first lines of the story and a few preview slides. Hidden
  story content must be absent from the page source, not merely hidden.
- Imports are drafts, people polish, nothing publishes itself. The narrative voice is the
  product.
- Factual research for decks follows `.claude/skills/wss-research`: say what is sourced,
  what is inferred and what is uncertain.

### Admin (`wss-admin`)
- `/admin`: dashboard, decks, bottles, review analytics, moderation, users, invitations,
  subscriptions, credits and the ledger, mailing list, activity, download analytics.
- Built from pattern partials in `app/views/admin/shared/`. Status chips have three tones.
- A limited admin has every power except hard delete.
- Revenue shown is estimated monthly recurring revenue from live prices; deck sales are exact.

## 9. Design

**Full rules: `docs/redesign/DESIGN_SYSTEM.md`.** The homepage is the reference
implementation: where the document and the homepage disagree, the homepage wins and the
document gets fixed. Lessons from past visual work: `docs/redesign/VISUAL_SKILL_LESSONS.md`.
Screenshots of every page: `docs/redesign/GALLERY.md`.

**The idea.** A product-led site. Every visual is the real product showing real data:
rendered slides, real decks, real events, real scores. When the data is missing, the element
does not render. No stock color photography, no illustration, no invented numbers.

**Surfaces**
- Paper ground `#f6f4ee` everywhere.
- `.card`: white, 26px radius, hairline border, **no shadow**.
- `.inset`: paper, 18px radius, for a short list inside a card.
- `.panel-ink`: bottle green, 30px radius, cream text. At most one per view.
- Shadows only on things that float (the nav, the deck player, menus).

**Color**
- Bottle green `#16332a` is ink, primary buttons and solid objects.
- The logo orange is a mark, not a fill: `#ff6d00` on green and in the logo, `#e65c00`
  (`mark-deep`) for graphics on light surfaces. **Orange is never text on a light surface.**
- **No yellow, amber or mustard. No blue, purple or emerald one-offs.**
- The `whiskey-*` Tailwind scale keeps its old name but is now the green-neutral scale.
- Never build class names by interpolation; Tailwind cannot see them.

**Type**
- Instrument Sans for headings and interface. Source Serif 4 for long reading text only.
- Headings are one upright face at one weight. An `<em>` inside a heading looks identical to
  the rest of it. No italics. Sentence case. No letterspaced small-caps labels.
- One `h1` per page, heading levels never skip (`test/integration/heading_order_test.rb`).

**Components worth knowing**
- **The glass** (`shared/_glass`, wrapped by `shared/_score`): the logo's tasting glass with
  an orange level. One partial, never redrawn elsewhere.
- **Photographs** only through `shared/_duotone`, printed in the site's two inks. The heavy
  variant softens stock photographs of real people so faces are unrecognizable;
  `duotone--crisp` prints sharp and is for images with no real person. Every image is
  credited in `docs/redesign/IMAGE_CREDITS.md`.
- **Meta lines** use commas, never a middle dot: `meta_line(*parts)` in `DesignHelper`
  (`test/integration/no_middle_dots_test.rb`).
- **Links with arrows**: `link_to with_arrow("Words"), path`, so the arrow is its own span.
- **Deck covers**: the deck's first rendered slide, else its featured image, else a plain
  green block. Never a title typed on a box.

**Layout**
- Phone first: every page works at 390px with no horizontal scroll. Tap targets 44px.
- No `overflow-x: hidden` or `height: 100%` on `body` or `main` (it breaks sticky).
- The admin `main` is `lg:ml-60 min-w-0`, never `flex-1`.

**Motion**
- Quiet. Only transform and opacity move. Two easing curves, both tokens.
- One reveal system: the `appear` Stimulus controller. No JavaScript means everything is
  visible. Reduced motion means nothing travels.

**Rejected directions. Do not bring these back:** a brown and amber "whiskey" palette; any
yellow; full-bleed color-block sections; small-caps eyebrows; display-serif headings; an
italic serif phrase inside a heading; glassmorphism, gradient text, blur; skeuomorphism
(shelves, book spines); hard offset shadows; title-on-a-black-box deck covers; full-bleed
dark page mastheads.

**"Looks machine-made" audit, December 2026.** A design checker and a survey of common tells
were run against the site. Fixed: placeholder contrast, heading order, lone last words, the
italic heading phrase, middle-dot meta lines, bare arrows, an overshooting RSVP easing, an
over-long reading measure. Still present and worth the owner's eye: the same fade-up on many
elements; one card treatment used everywhere; a pricing-then-FAQ page tail; the hero's slide
counter and looping ticks; one stock phrase ("Start your whiskey journey"); the society
page's first-screen column overflow. The checker also flags the cream ground and Instrument
Sans on every page; those are the brand and were left alone.

## 10. The homepage

`app/views/home/index.html.erb`, `app/assets/stylesheets/home/index.css`,
`HomeController#load_homepage_data`, `StoryFrameHelper`.

Top to bottom: the hero (the showcase deck's slide); the four-step story; a spotlight on the
admin-featured deck; the founding panel (a green panel with the origin story and a
photograph); pricing (`#pricing`); questions (`#faq`).

**The story frame** is the centerpiece and the most intricate code in the repo. One frame
stays pinned beside the story and its objects travel from each step's arrangement to the
next (the hero's slide shrinks into a library row, the row opens into an invite, the invite
parts onto a table where glasses fill, the glasses lift into the tasting record). Scroll
picks the step; a clock plays the move. Every step also has a plain server-rendered "static
face" that is the page without JavaScript, in print, for screen readers, and in windows too
short for the frame. All of it runs on real data with documented fallbacks. Read the Motion
section of `DESIGN_SYSTEM.md` in full before touching it; the rules there (hysteresis,
reduced motion, phone thresholds, what is left out of the band on phones) each answer a bug.

**Homepage concept studies** live at `/concepts/1` through `/concepts/4` (templates
`home/concept_N.html.erb`, controllers `concept_*_controller.js`). They are alternatives the
owner is weighing, using the live homepage's data. Concept 4 is "The Theatre of the Pour".
The owner has not chosen between them and the current homepage; ask before investing in any.

## 11. Local development

Full detail: `.claude/skills/wss-dev-environment/SKILL.md`.

Everything runs in Docker through the `./wss` wrapper. No Ruby is needed on the host.

| Command | What it does |
|---|---|
| `./wss up` | Start the stack. Site at http://localhost:3000. |
| `./wss down` | Stop it. |
| `./wss restart` | Restart. |
| `./wss status` | Show the containers. |
| `./wss logs web` | Follow the web log (`jobs` for the worker). |
| `./wss console` | Rails console. |
| `./wss test` | Full test suite. |
| `./wss db migrate` | Run migrations (`seed`, `reset`, `console` also exist). |

Services: `web` (Puma plus the Tailwind watcher), `jobs` (Solid Queue; the only place slides
are rendered), `db` (Postgres 15), `redis` (present, unused by the app).

Mail in development is captured, not sent: `bin/magic-links`, `bin/latest-email`,
`bin/clear-emails`.

**Rules for the owner's machine**
- **Never delete Docker volumes and never run any `docker ... prune`.** The local database
  lives in a volume.
- After any `.env` change: `docker compose up -d --force-recreate web jobs`. A plain restart
  does not re-read it.
- After pulling changed gems, the `bundle_cache` volume needs
  `docker compose run --rm web bundle install`.
- If the web container will not stay up after that, remove `tmp/pids/server.pid` and
  `docker compose up -d --force-recreate web`. This was the fix on 12 December 2026.
- Leave `.claude/settings.local.json` alone. Never print `.env`.

## 12. Testing and CI

Full detail: `.claude/skills/wss-testing/SKILL.md`.

- Minitest. On 12 December 2026 the suite on the branch in pull request 59 was **1818 runs,
  8283 assertions, 0 failures, 0 errors, 10 skips**. The skips are the Apple sign-in tests
  (gated until Apple credentials exist) and one more; any other skip is a regression. That
  run used Ruby 3.3 and Postgres 16 in a cloud container; CI uses the project's versions.
- **Never gate on a pipeline's exit code.** `bin/rails test | grep` reports grep's status.
  Write the run to a file, then look for the text ` 0 failures, 0 errors`.
- Tests stay offline. Pricing in the test environment comes from fallback products on
  purpose.
- A rare parallel flake exists (one failure, never twice in a row). Re-run; if it repeats
  with the same seed, hunt it. See issues 47 and 55.
- Tests that pin design rules: heading order, no middle dots, arrows as spans, owner
  photographs, query counts, the pricing DOM contract.

**CI** (`.github/workflows/ci.yml`), on every push and pull request, six jobs: `scan_ruby`
(Brakeman), `audit_gems` (bundler-audit), `scan_js` (importmap audit), `lint` (RuboCop,
omakase style), `test` (Postgres 15), `system_test`.

## 13. Hosting

Full detail: `.claude/skills/wss-production-launch/SKILL.md`, `config/deploy.yml`,
`docs/relaunch.md`.

| Piece | Where |
|---|---|
| Server | One OVHcloud VPS. Its address is under `servers:` in `config/deploy.yml`. |
| Containers | Kamal service `wss`: a `web` role and a `job` role (`bin/jobs`) from one image, plus a Postgres 15 accessory (`wss-db`) bound to localhost only, plus Kamal's proxy. |
| Image registry | GitHub Container Registry |
| DNS and TLS | Cloudflare, proxied, SSL mode Full. Kamal's proxy holds the origin certificate and forwards headers. Hosts: the apex and `www`. |
| Uploads | Cloudflare R2. The server's `wss_storage` volume is scratch only. |
| Database backups | `DatabaseBackupJob` nightly to R2; `BackupRestoreDrillJob` weekly restores one and checks it. |
| Mail | Resend SMTP from a verified sending subdomain. Every sender must stay on that subdomain. The free tier has a monthly cap; watch it. |
| Payments | Stripe, live mode. The app refuses to boot in production without its Stripe keys. |
| Errors | Sentry |
| Bot check | Cloudflare Turnstile |
| Maps autocomplete | Google Maps, with a kill switch: `MAPS_AUTOCOMPLETE` in `config/deploy.yml` |
| Health check | `/up` |

History that explains the setup: the first production server (another provider) was lost
around 27 October 2026. The site was brought back on the current server with
`bin/relaunch-production`. The Rails master key was regenerated at that time. See
`docs/relaunch-handoff.md`.

Known operations gaps, all the owner's to decide (`docs/redesign/TASKS.md`, "Operations
items"): no memory limits on the containers; backups share a bucket and keys with uploads
and are not encrypted; nothing alerts if the nightly backup or the jobs container stops; the
Cloudflare address list in `config/initializers/trusted_proxies.rb` was written from memory
and should be checked against Cloudflare's published list.

## 14. Deploying, updating and rolling back

**Only the owner deploys, from the Mac.** Docker Desktop must be running. There is no local
Ruby; `bin/kamal-deploy` runs the official Kamal image against the repo.

The sequence:

1. The change is committed and **pushed**, and its CI run is **green**.
2. In a terminal in the deploy folder, load the production secrets into the shell:
   ```bash
   source ~/.wss-production.env
   ```
3. Deploy:
   ```bash
   bin/kamal-deploy deploy
   ```
   It ships whatever is committed at HEAD. It **refuses** if there are uncommitted changes,
   if HEAD is not pushed, or if CI for HEAD is not green. Migrations run as the container
   starts.
4. Check the live site:
   ```bash
   bin/smoke
   ```
   A green deploy only proves the container booted. `bin/smoke` walks the pages that matter.

Other controls, all run the same way after step 2:

| Command | What it does |
|---|---|
| `bin/kamal-deploy app version` | Which version is running |
| `bin/kamal-deploy logs` | Follow production logs |
| `bin/kamal-deploy console` | Rails console on production |
| `bin/kamal-deploy shell` | A shell in the app container |
| `bin/kamal-deploy dbc` | Database console |
| `bin/kamal-deploy backup` | Take a database backup now |
| `bin/kamal-deploy rollback VERSION` | Go back to an earlier image |
| `bin/kamal-deploy app boot` | Restart the app so changed secrets take effect |
| `bin/kamal-deploy deploy --force` | Skip the CI gate. For emergencies; it says so loudly. |

Rules:
- Never deploy on a red or unverified suite.
- A rollback changes the code, not the database. A migration that already ran stays run, so
  write migrations that the previous version can live with.
- Take a backup before any deploy that carries a destructive data migration.
- Changing a setting under `env.clear` in `config/deploy.yml` (such as the Maps switch) is a
  commit plus a deploy.
- Take the time to tell the owner what a deploy contains before they run it.

## 15. Secrets

- Production secrets live in one file on the owner's Mac, outside the repo
  (`~/.wss-production.env`). `.kamal/secrets` refers to each by name only; `config/deploy.yml`
  lists which the app receives under `env.secret`. Nothing secret is in the image or in git.
- `bin/backup-secrets` makes a backup of that file. If the file is lost, the Active Record
  encryption keys in it cannot be recovered, and anything encrypted with them is unreadable.
- To add a secret: add it to the Mac file, to `.kamal/secrets`, to `env.secret` in
  `config/deploy.yml` and to the list in `bin/kamal-deploy`, then deploy.
- To change one: edit the Mac file, load it again, run `bin/kamal-deploy app boot`.
- `.env.example` lists the development variables with no values.
- An Apple signing key was once committed to this repository. It is compromised and must be
  revoked and replaced in the Apple developer account before Apple sign-in is ever enabled.
- An agent working here never asks the owner to paste a secret into a chat and never prints
  one.

## 16. Backups, restore and disaster recovery

- **Nightly:** `DatabaseBackupJob` dumps the database to R2.
- **Weekly:** `BackupRestoreDrillJob` restores the latest dump into a scratch database and
  checks row counts, so a backup that cannot be restored is noticed.
- **On demand:** `bin/kamal-deploy backup`.
- **Copy production into development:** `bin/restore-production-snapshot`.
- **New server:** `bin/relaunch-production`, a ten-step wizard, documented in
  `docs/relaunch.md` and tested by `test/bin/relaunch_production_test.sh`.
  `docs/launch-checklist.md` is the original first-launch list, kept for where each secret
  comes from.
- Keep the Docker base image on `-slim-bookworm` (`Dockerfile`): its `pg_dump` matches
  Postgres 15. A newer client may produce dumps the server cannot restore.

## 17. Open design item: the founding photograph

**State.** The homepage's founding panel shows `photos/founding-circle.jpg` (an
owner-supplied, generated picture of friends around a table) as a standalone photograph in
the green panel. In pull request 59 it was re-cut for contrast and printed sharp
(`duotone--heavy duotone--crisp panel-photo`).

**The owner's verdict: that is not what was asked for.** In their words: "I don't think that
image should be a standalone image." Compared with the invite card earlier on the page, the
owner said the invite's photograph works "because it's overlaid with other things", and that
the founding image needs to be treated the same way.

**What that means.** On the invite card the photograph is one band inside a designed object:
it sits under and beside a date, a title, a tag, a place, a row of guests' glasses and a
going count. The picture is material, not the subject. The founding photograph is the
opposite: a bare picture asked to be the focal point. Making it sharper did not answer the
objection; the objection is to the picture standing alone.

**What to do.** Compose the founding photograph into an object, with real content laid over
or around it, the way `home/_story_frame` and the invite's static face do. Candidates, all
built from things the site already has (no new copy without approval): the origin story's
own words; a real artifact from the ritual such as a deck's first slide, a pour list or a
scorecard; a row of glasses from `shared/_glass`. Show the owner two or three options as
screenshots at 1280px and 390px before building any of them out. Constraints: at most one
`.panel-ink` per view, photographs only through `shared/_duotone`, never text laid directly
on a photograph without a surface under it, and credit changes go in `IMAGE_CREDITS.md`.

Files: `app/views/home/index.html.erb` (the section before `#pricing`),
`app/assets/stylesheets/home/index.css` (`.panel-photo`),
`test/integration/owner_photos_test.rb` (asserts the current classes and will need updating).

## 18. Open issues, owner decisions and backlog

**GitHub issues open on 12 December 2026**

| Issue | Subject |
|---|---|
| 58 | Deck news list: send the announcement, add the homepage form, clear unconfirmed rows |
| 57 | Decks: 16 pour slides still have no bottle photo |
| 56 | Content Security Policy: inline style attributes would be blocked once enforced |
| 55 | Tests: magic link system test failed once in CI and passed on re-run |
| 54 | Homepage: faint hairline at the frame's corners for one frame of the jump cross-fade |
| 53 | Homepage: anchors and keyboard focus can land under the nav when the frame is not live |
| 52 | The glass does not rest exactly on top of the featured deck |
| 51 | Scrolling quickly to the top of the homepage plays the animations oddly in reverse |
| 50 | Decks: owner to pick from the deck slate |
| 49 | Decks page: possible blank deck cover in WebKit |
| 47 | Tests: admin preview test errors locally depending on test order |
| 46 | Content Security Policy: homepage style blocks would be blocked on Turbo visits |
| 45 | Homepage: growing a short desktop window moves the reader's place in the story |
| 44 | Homepage: `/#pricing` on a phone lands the heading a third of the way down |
| 43 | Homepage frame: check on a real iPhone and in Safari with a trackpad |
| 40 | Homepage: rotate the top three selling decks as featured when none is featured |

**Waiting on the owner**
- The founding photograph (section 17).
- Which homepage: the current one or one of the four concepts.
- The concept 2 bourbon slide: arrows or commas in the proof ladder.
- Account deletion: the decisions listed in `ACCOUNT_DELETION.md`.
- Whether to keep or remove the unused `SocietyApplication` model (self-serve requests to
  join a private society).
- Whether to back-pay credits that `rake credits:owed` reports for quarterly and yearly
  members.
- Whether a direct purchase over a credit unlock returns the credit (today it does not).
- Whether paused members keep access; whether non-members may RSVP to public events
  (a constant in `Event` flips it).
- Enforcing the Content Security Policy (it is report-only; `CSP_REPORT_ONLY.md`).
- The operations gaps in section 13, and merging pull request 39 into `main`.

**Backlog and decided-not-to-build.** `.claude/skills/wss-backlog/SKILL.md` is the register:
cost watches (Maps, mail), real deck uploads, review-system leftovers, and features the
owner has already said no to. **Read it before building anything new.**

## 19. Known traps

- **`bin/rails test | grep` lies.** See section 12.
- **A migration without its `db/schema.rb`** gives a false green on single-file runs and
  breaks every parallel worker.
- **`docker compose restart` does not re-read `.env`.**
- **The development cache is per process.** Clearing it from a runner does not clear the web
  process.
- **Reading an upload twice** raises `ActiveStorage::IntegrityError` at save.
- **LibreOffice in the web container** kills it.
- **A stylesheet tag naming a bundle that does not exist** renders the page unstyled. The
  valid names are `tailwind` and `application`.
- **A 204 response** means the action exists and its template does not.
- **Sticky that does not stick:** an ancestor has overflow or a fixed height.
- **Order `slide_images` by `:id`.**
- **Turbo Streams must never re-render the RSVP control** (long comment in
  `application.css`).
- **Markdown rendering has no `hard_wrap`.** Adding it shreds authors' paragraphs.
- **Stripe's `customer.subscription.created` arrives as `incomplete`.** Never grant on it.
- **Senders off the verified mail subdomain are rejected** by the mail provider.
- **Keynote cannot open the built `.pptx` files**; PowerPoint and LibreOffice can.
- **Cloudflare manages `robots.txt`** for the domain; the repo's copy is not the last word.
- **Two "memberships":** the paid subscription and the society join table.
- **`whiskey-*` classes are green**, not brown.

## 20. Where everything is written down

| Subject | File |
|---|---|
| Standing instructions | `CLAUDE.md` |
| Project map and house rules | `.claude/skills/wss-orientation/SKILL.md` |
| Design system | `docs/redesign/DESIGN_SYSTEM.md` |
| Visual lessons learned | `docs/redesign/VISUAL_SKILL_LESSONS.md` |
| Image sources and licenses | `docs/redesign/IMAGE_CREDITS.md` |
| Page screenshots | `docs/redesign/GALLERY.md` |
| Backend review and task list | `docs/redesign/ARCHITECTURE_REVIEW.md`, `docs/redesign/TASKS.md` |
| November program hand-over | `docs/redesign/HANDOVER.md` |
| Section-by-section notes | `SECTION_NOTES.md` |
| Original overhaul plan | `OVERHAUL_PLAN.md` |
| Deploy and operations | `.claude/skills/wss-production-launch/SKILL.md` |
| New server | `docs/relaunch.md`, `docs/relaunch-handoff.md`, `docs/launch-checklist.md` |
| Account deletion design | `docs/redesign/ACCOUNT_DELETION.md` |
| Content Security Policy | `docs/redesign/CSP_REPORT_ONLY.md` |
| Dependencies | `docs/redesign/DEPENDENCY_AUDIT.md` |
| Auth | `.claude/skills/wss-auth/SKILL.md` |
| Money and credits | `.claude/skills/wss-payments-credits/SKILL.md`, `wss-membership-model` |
| Societies and events | `.claude/skills/wss-societies/SKILL.md` |
| Reviews and bottles | `.claude/skills/wss-reviews/SKILL.md`, `wss-community`, `docs/superpowers/specs/` |
| Decks in the app | `.claude/skills/wss-deck-pipeline/SKILL.md` |
| Making a deck | `.claude/skills/wss-deck-creation/`, `wss-deck-outline`, `wss-deck-speaker-notes`, `tools/decks/README.md` |
| Research method | `.claude/skills/wss-research/` |
| Admin | `.claude/skills/wss-admin/SKILL.md` |
| Development stack | `.claude/skills/wss-dev-environment/SKILL.md` |
| Testing | `.claude/skills/wss-testing/SKILL.md` |
| Pending work | `.claude/skills/wss-backlog/SKILL.md`, GitHub Issues |
