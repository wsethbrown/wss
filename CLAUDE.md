# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Invariants

The 2026 overhaul is finished and merged; `OVERHAUL_PLAN.md` is its record, kept for history.
These invariants came out of it. Each one closed a real hole, so do not regress them:

- **Auth:** Three self-serve paths — Devise password, magic link (`Auth::MagicLinkService`), and OmniAuth
  (Google always; Apple only when `APPLE_*` env vars are set) — plus a fourth, admin-initiated one:
  admin invitations (`Auth::InvitationService`, `InvitationsController` at `/invitations/:token`). An
  admin creates the account and emails a 14-day, single-use claim link (HMAC-digested token on dedicated
  invitation columns); accepting it signs the invitee in once, after which they use the other paths.
  There are NO hand-rolled OAuth callbacks; never add one, and never disable OAuth/JWT signature verification.
  There is no two-factor sign-in: the half-built 2FA was removed (B11). Its columns (`otp_enabled`,
  `otp_secret_key`, `backup_codes`) stay in the table, ignored by `User`, until a later migration drops them.
- **Admin:** Roles are the `users.admin_role` enum (none/limited/full). `User#admin?` is true for any
  admin tier; `User#can_delete?` is true only for full (limited admins keep every admin power except
  hard-deleting records). `admin_role` is the source of truth; the old `is_admin` boolean is vestigial.
  Do not reintroduce email-domain admin checks.
- **Credits:** `credit_transactions` is the ledger and single source of truth. `users.credits` is a
  cache recomputed from the ledger, so never write it directly. All changes go through
  `CreditTransaction.record!` / `use_credit` / `grant_monthly_credit`. Credits are never wiped
  when a membership ends; `use_credit` refuses to spend them until the member is active again.
- **Stripe webhooks:** Idempotent via the `StripeEvent` claim table — process each event once.
- **Secrets:** No `.pem`/`.key`/`.env`/`*.log` in git (see `.gitignore`); use env vars / credentials.
  The previously committed Apple signing key is compromised and must be rotated.
- **Design:** The 2026 redesign is the direction: paper ground, white hairline cards, bottle
  green for ink and solid objects, the logo orange as a small mark only (never yellow/amber).
  `whiskey-*` is now the green-neutral scale. Rules and components: **@docs/redesign/DESIGN_SYSTEM.md**.

## Issue tracker: GitHub Issues

Open work lives in GitHub Issues on `wsethbrown/wss`, not in conversations.

- At the start of a session, read the open issues (`gh issue list`) before picking up work.
- Anything found but not finished in the session becomes an issue before the session ends: a bug noticed in passing, a check nobody has done, a decision waiting on the owner.
- Reference the issue in commits and pull requests (`Fixes #N` closes it on merge). Close an issue only when the fix is verified, and say how.
- The repository is public, so issues are too. Never put secrets, customer data, email addresses, server details or an unfixed security weakness in an issue; raise those with the owner privately.

## Spelling: American

The owner, 23 November 2026: use American spelling (color, flavor, labeled, aging, center,
recognize) in everything written for this project: decks, scripts, site copy, emails, docs,
commit messages. Two exceptions: text inside a quotation keeps the source's spelling, and a
deck or page whose subject is British (Scotch, Irish and so on) may use British spelling.
"Whisky" and "whiskey" follow the bottle or the country, as they always have.
`tools/decks/american.py <files>` converts a file outside its quotation marks; read its output.

## Development Commands

### Starting the Application
- `bin/dev` - Starts the development server with Foreman (Rails server + Tailwind CSS watcher)
- `rails server` - Start Rails server only
- `rails db:create db:migrate db:seed` - Set up database

### Database Operations
- `rails db:migrate` - Run pending migrations
- `rails db:rollback` - Rollback last migration
- `rails db:seed` - Seed database with sample data
- `rails db:reset` - Drop, create, migrate, and seed database

### Asset Management
- `rails tailwindcss:watch` - Watch Tailwind CSS changes
- `rails assets:precompile` - Precompile assets for production

### Code Quality
- `rubocop` - Run Ruby linter (configured with omakase style)
- `brakeman` - Run security vulnerability scanner

### Testing
- `rails test` - Run all tests
- `rails test:models` - Run model tests only
- `rails test:controllers` - Run controller tests only
- `rails test:integration` - Run integration tests only
- `rails test:system` - Run system tests only
- `rails test test/models/society_test.rb` - Run specific test file
- `rails test test/models/society_test.rb:10` - Run specific test method (line 10)

### Email Testing (Magic Links)
- `bin/magic-links` - Show all magic link URLs for testing
- `bin/latest-email` - View the full content of the most recent email
- `bin/clear-emails` - Delete all test emails

### Development Philosophy
- **Test-Driven Development**: We use TDD at WSS. Always write tests first, then implement features to make them pass

### Docker
- `docker-compose up --build` - Build and run application in Docker
- `docker build -t whiskey-share-society .` - Build Docker image

## Architecture Overview

### Core Domain Models
- **User**: Authentication via Devise with OAuth (Google, Apple), role-based permissions
- **Society**: Whiskey clubs with public/private visibility, admin/officer/member roles
- **Event**: Society events with RSVP system
- **Presentation**: Professional whiskey presentations with purchase system
- **SocietyMembership**: Junction table managing user roles within societies
- **SocietyApplication**: Unused model (no routes or UI). Private societies are invite only.

### Authentication & Authorization
- **Devise**: User authentication with OAuth providers
- **Pundit**: Authorization policies for resource access
- **Role System**: Admin, Officer, Member roles with hierarchical permissions

### Frontend Architecture
- **Hotwire**: Modern Rails frontend with Turbo and Stimulus
- **Tailwind CSS**: Utility-first styling; tokens and rules in docs/redesign/DESIGN_SYSTEM.md
- **Stimulus Controllers**: Located in `app/javascript/controllers/`

### Key Business Logic
- Users can create societies and automatically become admins
- Private societies are joined by invite link only
- Role-based permissions control society management
- Event RSVP system integrated with society memberships
- Professional presentations available for purchase
- Once subscribed, a member receives 1 credit immediately and 1 per billing month after that,
  anchored to the day they subscribed (one grant per member per month, whatever the plan length)
- Presentations can be purchased directly for a cost or exchanged for a credit
- Presentations bought directly with money are accessible forever in a user's account
- Presentations purchased with credits are always accessible as long as they have an active subscription
  - A user can have a mix of "a la carte" and "credit-purchased" presentations available in their account


### File Structure
- `app/models/` - ActiveRecord models with associations and business logic
- `app/controllers/` - Rails controllers with Pundit authorization
- `app/policies/` - Pundit policy classes for authorization
- `app/views/` - ERB templates with Hotwire integration
- `config/routes.rb` - Conditional routing based on authentication state
- `db/migrate/` - Database schema migrations

### Notable Patterns
- Conditional root routes based on authentication state
- OAuth callback handling for social login
- Role-based scopes and helper methods on models
- Hierarchical permission system for society management

## Security

WSS holds members' personal data, payment state and private society content, and the repository is public.

- Credentials live in env vars or Rails credentials. Do not print, log, commit or paste a key, token or
  password anywhere, including screenshots and issue text. Check `.env` is still gitignored before committing.
- Every protected action checks permission through its Pundit policy; private society content is shown
  only after a membership check.
- OAuth goes through OmniAuth only, with signature verification on (see Invariants).
- Run `brakeman` and `bundle audit` before a deploy.

## Documentation
When you write a document a later session will need (architecture, schema, a setup guide, a
solved problem), add its path below in the same change. Sessions start without memory of it otherwise.

### Key Documentation References
- **@docs/redesign/DESIGN_SYSTEM.md** - The 2026 design system: surfaces, colour, type, components, rejected directions
- **docs/redesign/ARCHITECTURE_REVIEW.md** - November 2026 review (historical; its findings are tracked in TASKS.md)
- **docs/redesign/TASKS.md** - The finished redesign and backend task list (historical; open work is in GitHub Issues)
- **docs/relaunch.md** - Bringing production back on a new server with `bin/relaunch-production` (tests: `test/bin/relaunch_production_test.sh`)
- **tools/decks/README.md** - Deck build tools (pptx, branded PDFs, slide PNGs from markdown); the pilot deck's sources in `tools/decks/examples/`
- **.claude/skills/wss-research/** - How to research a factual question and report what is sourced, inferred and uncertain (used by deck research and for any fact-checking)
- **.claude/skills/wss-deck-creation/** - How to make a tasting-night deck package (with `wss-deck-outline` for research and `wss-deck-speaker-notes` for the script)

### Logging (applies to every change, not just debugging)

**Logging is part of the definition of done.** New code ships with the logging it
needs to be diagnosed in production from logs alone. Do not add it later "if there's
a problem" — by then the evidence is gone. Ask of every new path: *if this fails at
2am for one user, could I tell what happened from the logs?* If not, add a line.

Log at these points, with the IDs needed to trace the actor and the record:
- **Significant state changes** (`info`): a record created/destroyed that matters
  (invitations, memberships, hosts, decks assigned), money or credits moving, emails
  and notifications enqueued (say how many and who was skipped and why), background
  jobs starting/finishing/no-oping.
- **Rejected or refused actions** (`warn`): failed auth, invalid/expired tokens,
  permission denials, validation refusals that a user will complain about.
- **Every rescue** (`error`): never swallow an exception silently. Include the class,
  message, and the ids in play. A bare `rescue => e` with no log is a bug.
- **Silent no-ops** (`info`): guard clauses that return early (record gone, feature
  flag off, mute enabled) — the absence of an effect must be explainable.

Rules:
- Include identifiers (`user 42`, `event 17`, `society 3`), never bare "failed".
- **Do not log secrets**: tokens, API keys, passwords, session, full params, raw
  magic-link/invite/RSVP tokens. Log that a token was invalid, never its value.
  (Logs are read by more people than the database is.)
- Match existing phrasing so logs read consistently; grep a neighbouring
  controller/service/job before inventing a new format.

### Debugging
- Use extensive logging to debug problems; leave the useful lines in place afterward.

### Stripe Webhook Configuration
For the credit system and subscriptions to work properly, you need to configure Stripe webhooks:

1. **In Stripe Dashboard**:
   - Go to Developers → Webhooks
   - Add endpoint: `https://your-domain.com/webhooks/stripe`
   - Select events: 
     - `customer.subscription.created`
     - `customer.subscription.updated`
     - `customer.subscription.deleted`
     - `invoice.payment_succeeded`
     - `checkout.session.completed`
   - Copy the webhook signing secret to your `.env` file as `STRIPE_WEBHOOK_SECRET`

2. **For Local Development**:
   - Install Stripe CLI: `brew install stripe/stripe-cli/stripe`
   - Login: `stripe login`
   - Forward webhooks: `stripe listen --forward-to localhost:3000/webhooks/stripe`
   - Use the webhook secret provided by the CLI in your `.env`

3. **Testing Credits**:
   - New subscriptions automatically grant 1 credit
   - Monthly renewals grant 1 credit
   - Credits are kept when a subscription ends but cannot be spent until the member is active again

### Git Workflow
- Whenever a new feature is marked as complete by the User, make a new commit and push it up
