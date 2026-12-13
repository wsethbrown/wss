---
name: wss-reviews
description: The review system — bottle catalog, solo + event reviews, event pours with the secret toggle, provenance veiling, society review boards, society verdict cards, and the flavor lexicon/palate wheel. Use for anything touching bottles, reviews, tastings, or verdicts. Social layer (favorites/votes/feeds/Century) lives in wss-community.
---

# WSS Reviews

Spec: `docs/superpowers/specs/2026-07-06-review-system-design.md` (owner-approved;
read before extending). Plans in `docs/superpowers/plans/2026-07-06-*` and `-07-*`.

## Phase 1 — the public bottle database

- **Public section is `/reviews`** (`ReviewsController#index`) — the bottle
  library: search + result rows (name, style/region, distillery, avg rating,
  reviewer count) plus a "Latest tastings" feed. Sort control uses `Bottle::SORTS`
  (top rated, most reviewed, A–Z, recently added; `Bottle.with_score`, default `top`).
- **Bottle detail/new/create under `/bottles`**: `bottle_path` (`/bottles/<slug>`,
  slug via `to_param`). No hard uniqueness; creation shows "Did you mean one of
  these?" (`confirmed_duplicate=1` bypasses). See "Bottle matching" below.
- **Autocomplete**: `GET /bottles/search?q=` → JSON `[{id,name,display_name,url,review_url}]`,
  consumed by `bottle_search_controller.js`.
- **Every review has a public page** (`review_path`, `ReviewsController#show`) — the
  drill-down from bottle pages, the feed, and profile tastings. Feed cards are
  whole-card `<a>` links, equal-height and line-clamped.
- `Review` — user + bottle + **nullable event_id** + rating (decimal 2,1; half-steps
  0.5–5.0, `Review::VALID_RATINGS`) + `notes` (free text, NOT `body`) +
  nose/palate/finish/body_notes. Two unique indexes: `(user_id, bottle_id, event_id)`
  and partial `(user_id, bottle_id) WHERE event_id IS NULL` — one per tasting context,
  one solo per bottle.
- Aggregation: `Bottle#average_rating` = mean of each user's LATEST review across
  contexts. `Bottle.with_score` computes the same in SQL (`avg_rating`/`reviewers`).
- Scores are DISPLAYED with `shared/_score` (one glass from `shared/_glass` at level score/5, beside the number in tabular-nums, sr-only "out of 5"); the old star display partial is gone. Stars survive only as the INPUT control (`star_rating_controller`, `reviews/_form`, `shared/_star_input`). Never draw a second glass or show a glass without its number.
- Solo CRUD: create nested under bottle (`Bottles::ReviewsController`); edit/delete
  top-level (`ReviewsController`, scoped `current_user.reviews` → 404 for non-authors).

## Phase 2 — events and societies

- `event_bottles` (`event`, `bottle`, `position`, `label`; unique per event+bottle;
  `EventBottle.ordered`). Managed on the EVENT SHOW page by `policy(event).update?`
  holders (`events/_pours.html.erb`) — events/edit is an unstyled stub.
- **Secret toggle**: `events.pours_hidden_until_complete`. `Event#pours_revealed?`
  (off-toggle OR past end_time); `Event#pours_visible_to?(user)` (revealed OR
  `managed_by?` — organizer/society admin/global admin). Review buttons AND the gate
  use `pours_revealed?` — even the organizer can't review a secret pour early
  (pinned by `EventReviewTest`; NO organizer bypass).
- **Event reviews**: created via `POST /events/:event_id/reviews?bottle_id=<slug>`
  (`Events::ReviewsController`). `Review#event_review_gates` (`on: :create`): bottle on
  the pour list, pours revealed, reviewer has a `status:"yes"` RSVP. Gates run once at
  creation — edits never re-check and can't move a review between events (strong params
  omit event_id).
- **Event adoption (owner rule, July 2026)**: a SOLO review created within 7 days of an
  attended event (RSVP yes) that poured that bottle is auto-linked to that event
  (`Bottles::ReviewsController#recent_attended_event_for`; most recent qualifying night
  wins; skips events whose (user,bottle) slot is already reviewed; past events are always
  revealed, so the gates hold by construction). The flash tells the reviewer it linked.
  Event provenance now has TWO entry points; don't "fix" the solo path back to solo-only.
- **Event page "The pours"**: ordered rows, per-pour group mean (event-tagged reviews
  ONLY, from `@pour_reviews`), expandable reviews, Review/Edit buttons.
- **Provenance veiling** (`reviews/_event_card.html.erb`, on bottle pages, profile
  tastings, review show): public society → clickable event card (title, date, society
  name, pour count → `society_event_path`). **Private society → title + date show,
  UNLINKED, no society name/link/pour count, line reads "A private society."** Rule is
  `society.public?`, NOT per-viewer — members and the author see the veil too. Second
  partial `reviews/_event_line` exists ONLY because feed cards are already `<a>`-wrapped
  (nested `<a>` is invalid HTML): same veiled info as plain text with a calendar glyph.
  Both partials share the exact rule; don't let them drift.
- **Society review board** (`SocietiesController#show` → `@review_board`,
  societies_controller.rb:57): bottles ranked by AVG of THIS society's event reviews,
  latest-per-member (`DISTINCT ON (user_id, bottle_id)` newest-first) so a re-taster
  refreshes rather than double-votes; `COUNT(DISTINCT user_id)` reviewers. Inherits the
  page's Pundit gate. **DECIDED (owner ruling, July 2026): plain latest-per-member AVG
  stays.** Every member gets one vote, their most recent take, weighted equally; it is
  explainable and weighting schemes only matter at volumes a club never reaches. Do NOT
  convert this to per-event or per-reviewer weighting.
- Events/pours with reviews refuse destroy (`dependent: :restrict_with_error` on
  `Event#reviews`; `before_destroy` guard on `EventBottle`) — the night is on the record.

## Society verdicts (bottle pages)

- `Bottle#society_verdicts` (bottle.rb:99): each PUBLIC society's collective take on the
  bottle from its event reviews — same latest-per-member math (`DISTINCT ON (user_id,
  society_id)`) as the board. Rows expose `verdict_avg` / `verdict_reviewers`. These
  cards LEAD the Tastings list on `bottles#show` (`_society_verdict_card.html.erb`).
- Card body: aggregate score (glass + number) + `Review.common_descriptors(reviews)` (review.rb:95 — most
  common lexicon words per tasting section, each review counts a word once so one wordy
  taster can't dominate) and `Review.blended_wheel(reviews)` (review.rb:144 — mean of
  each member's wheel profile per family, renormalized).
- **Drill-in**: `GET /bottles/:id/verdicts/:society_id` (`bottles#verdict`, route
  `verdict`, `bottles/verdict.html.erb`) — aggregate up top, every individual tasting
  card below. **Private societies 404 there** (`Society.public_societies.find` +
  `find { }` guard raises `RecordNotFound`) — same veil as everywhere.
- **Tasting-nights feed** (`/reviews?feed=nights`, reviews_controller.rb:38): one card
  per NIGHT (the events, newest first, per-bottle room scores from `@night_pours`), built
  from `Event.joins(:society).where(societies: { is_private: false })`. A private society id in
  `?society=` silently falls back to unfiltered (same veil). NOTE: the
  `Review.from_tasting_nights` scope (review.rb:32) is defined but the controller does NOT
  call it — it queries Events directly; the scope is currently used only in tests.

## What's next (do NOT improvise — the spec decides)

- Phase 3 (deck ties): `events.presentation_id`, deck pour-list ↔ bottle links, deck
  names on provenance cards, "search by chapter," review badges on deck pages.

## Bottle matching, aliases and merging (December 2026)

One matcher for every bottle lookup: `Bottle.match(term, distillery:, limit:, search:,
except:)` returns ranked `Bottle::Match` rows (bottle, score, relation, conflict) in two
queries however many candidates. `Bottle.search(q)` is a scope over the same matcher.
Never write a bottle-name ILIKE again; distillery search goes through the key too.

- **Keys**: `Bottles::NameKey.key(name, distillery)` lower-cases, strips accents and
  punctuation, drops filler words (the documented `FILLER` list, style words such as
  whiskey/bourbon/scotch included), folds phrases to one token ("bottled in bond" → `bib`,
  "cask strength"/"barrel proof" → `caskstrength`), turns ages and proofs into bare
  numbers and ABV into proof. Stored on `bottles.name_key` and `bottle_aliases.normalized`
  (set in callbacks), both with GIN trigram indexes (`pg_trgm`, enabled in the migration).
- **Score** = 0.6 × share of typed tokens found + 0.25 × share of the candidate's tokens
  typed + 0.15 × `word_similarity`, then × 0.8 when one side has an unmatched number or
  marker (age, proof, cask strength, single barrel, a finish, a pick…) and × 0.6 when both
  do. Relations: `:same` (equal token sets), `:likely` (≥ 0.7), `:similar` (≥ 0.5).
  Different ages, proofs and variants are never `:same` or `:likely`. This is for all
  whiskey; nothing in the lists is bourbon-only, and additions must not be either.
- **Add-a-bottle** (`BottlesController#new`/`#create`): candidates are listed above the
  form, each with "Use this bottle" (`POST /bottles/:id/use`), which goes to the bottle or
  the internal `return_to`, and saves the typed name as a `BottleAlias` (source `member`)
  only when the matcher itself puts that name on that bottle with no hard conflict. When
  every candidate differs by age, proof or variant the bottle is created at once (the
  event pour form relies on this: "Springbank 15" after "Springbank 10").
- **Second opinion**: `Bottles::SameBottleJudge` asks a Claude model about the uncertain
  middle (no `:same` candidate; hard conflicts are not sent), on `create` only, when
  `ANTHROPIC_API_KEY` is set. It sends bottle facts and nothing about the member, has a 4s
  timeout and no retries, caches a day, and on any failure returns `{}` so the matcher's
  order stands. A candidate judged the same moves first with "This looks like the same
  bottle". It only reorders: nothing is ever linked or merged without the member's click.
  The key is optional and must stay out of `ProductionConfigGuard`. Tests use
  `test/support/fake_claude_api.rb` (a local socket; no network).
- **Aliases** (`bottle_aliases`: source member/merge/admin) are searched like names and
  never shown on the public site. Admins add them on the admin bottle edit page.
- **Merging** is `Bottles::Merge` only (admin, full admins; see wss-admin). It moves every
  `bottle_id` row, and the merged bottle's slug goes to `bottle_slug_redirects`, which
  `bottles#show` answers with a 301. A new table with a `bottle_id` must be added to
  `Bottles::Merge` in the same change.
- **`bottles.source`** is nil for bottles people added and set for a seeded catalog (none
  imported yet). `Bottle.on_the_record` (source nil, or reviewed) is what /reviews browsing
  and the sitemap list, so a seeded, unreviewed bottle is found by search but not listed.
  Member-added bottles with no review are still listed, as before.

## The reference list of real bottle names (December 2026)

`reference_bottles` (`ReferenceBottle`) is a hidden help list of real whiskey names from
two public trade listings. **A row is never a bottle**: no page, no reviews, not in
/reviews, search, the sitemap or any link, and no member-facing text says where a name
came from (the owner wants no source that needs credit; the admin page may name the list).
Members still build the catalog; this only saves typing and tidies names.

- **Sources** (`source`, `source_ref` unique together): `or` is Oregon's monthly price list
  (data.oregon.gov `vmf2-f83h`: item code, description, category, size, age, proof; whiskey
  categories of the latest snapshot, one row per item code) and `ct` is Connecticut's brand
  registrations (data.ct.gov `u6ds-fzyp`, public domain: names and the registrant only,
  every kind of drink).
- **Import**: `bin/rails 'bottles:reference:import[all]'` (or `[or]`, `[ct]`), run by hand
  after a deploy; it is deliberately NOT in `config/recurring.yml`. `all` runs Oregon first
  because the Connecticut rule uses Oregon's brand names. Each list is read whole before
  anything is written (a failed read changes nothing and the task exits non-zero), rows
  are upserted on (source, source_ref) in batches of 500, and nothing is ever deleted.
  About 50 seconds; start, finish, counts and reasons are logged ("Reference bottle import").
- **What is kept** (`Bottles::Reference::WhiskeyFilter`, leaning toward leaving rows out):
  never gift sets, multi-packs, flavored whiskey, liqueurs, canned or mixed drinks, or
  another drink (a cask finish that names one is fine). Oregon rows also need container
  type "Bottle". A Connecticut row needs its name to say whiskey/whisky, or bourbon, rye,
  Scotch or single/blended/pure malt ("bourbon barrel/cask" alone does not count), or to
  start with the first two words of an Oregon whiskey ("EAGLE RARE 17YR OLD").
- **Names** are upper case with trade abbreviations; `Bottles::Reference::NameCleaner`
  re-cases them, spells out its `ABBREVIATIONS` (KSBW, S/B, 12YR…) and strips sizes, pack
  text and stock notes. It never adds a word. `raw_name` keeps the original.
- **Matching**: `ReferenceBottle.suggest(term, limit:, search:)` uses the same key and
  `Bottles::NameKey.compare` as the catalog, in one query. Rows with the same words and no
  disagreeing age or proof (sizes, both lists) fold into one suggestion; a different age or
  proof is always its own suggestion. Dedupe happens when suggesting, never when storing.
- **Add-a-bottle**: `GET /bottles/reference?q=` (`bottles#reference`, JSON, signed-in,
  90 a minute per member) feeds `reference_fill_controller.js`. Up to 3 "fill in"
  suggestions appear under the name box; choosing one fills name, style and ABV (proof ÷ 2),
  and the distillery only when the registrant is a distillery by name (registrants are often
  importers). Empty fields only, apart from the name. Nothing is offered when the catalog
  already matches what was typed, and a reference name the catalog already has is left out.
  Nothing is created until the member submits, through the same "Did you mean" check; the
  bottle is an ordinary member bottle (`source` nil). `reference_fill=1` on the form only
  adds a note to the creation log line.
- **Admin**: the admin bottle page shows "Closest official names" (top 3, read only, with
  the list each came from). No actions.

## Section search + three search modes

/reviews search covers bottles AND societies: `policy_scope(Society).search(q)` renders a
"Societies" group (private societies invisible to non-members — the policy scope, not the
view, enforces it; same scope backs `GET /reviews/search`).

Four dropdown modes in `bottle_search_controller.js`:
- **grouped** (/reviews): entity-grouped Bottles/Societies, NO add-a-bottle row — a name
  or typo must never become a catalog entry.
- **picker** (`GET /reviews/start`, authed "Add a review"): bottle rows link to that
  bottle's review form; the "+ Add … as a new bottle" escape lives HERE (explicit intent).
- **fill** (event pour form — hidden `bottleId` target present): rows fill the hidden
  bottle_id instead of navigating; add-new escape carries `return_to` (internal paths only).
- **chip** (account shelf editor — fill + `submitOnSelect` + `customName` target): picking
  a row submits the form immediately; the add-row fills `custom_name` (label via
  `addLabel`, `%s` = query) and submits WITHOUT creating a Bottle — the shelf must never
  become a side door into the catalog (shelf entries live in `shelf_items`, see
  wss-societies/profile notes and SECTION_NOTES §8).

## Flavor descriptors, tags, and the palate wheel

`Review::DESCRIPTOR_LEXICON` (9 families × curated words) lifts descriptors from the FOUR
TASTING FIELDS ONLY (never notes): `descriptor_tags` (word→family), `flavor_profile`
(family→strength), `Review.tagged(tags)` (AND semantics; family name matches any word;
Postgres `~*` with `\m` boundary). /reviews?tags=a,b filters bottles+feed with removable
chips. Review pages render clickable chips (tag_picker_controller → one combined tags URL)
and the palate wheel (`reviews/_palate_wheel` — server SVG, segments = families, opacity =
strength). Hand-set `flavor_wheel` values win over word counts. Tags are computed from
text, never stored — edit the lexicon freely.

## Social layer

Favorites (follows), review votes, Latest/Circle/Hot feeds, and the Century badge live in
**wss-community**. The veiled partials above are reused across all three feeds unchanged.

## Traps

- The event review, not the solo review, feeds event/society aggregates — regardless of
  creation date (owner decision, in the spec).
- Bottle public score uses latest-per-user ACROSS contexts.
- Never store society/deck on a review; always derive through the event.
- `BottlesController#create` skips the near-match check for blank names so validation
  renders (`@bottle.name.blank?` short-circuit) — don't "fix" it to always search.
- Do not make the matcher stop a member whose bottle differs only by age, proof or
  variant from what is on the shelf; those are different products (tests in
  `bottle_creation_test.rb` and `event_pours_test.rb` pin it).
- Adding a migration (review tables first hit this) requires committing the regenerated
  `db/schema.rb` or parallel workers error while single-file runs pass — full trap in wss-testing.
- Fixture landmines: `eagle_rare` must keep exactly one review (john, 4.0), `lagavulin`
  zero; `whiskey_lovers` must gain no membership fixtures (society_test pins counts). The
  Phase-2 demo chain lives on `societies(:single_malt)` with three dedicated bottles.
- `event_rsvps` fixtures must QUOTE `status: "yes"` — bare `yes` is YAML boolean true.
- `EventRsvp` validates "no RSVP after the event" — seeds for completed demo events bypass
  it with `save!(validate: false)`. The dev-only demo chain in `db/seeds.rb` (search
  "Review demo chain") builds on `societies[0]` (Athens Whiskey Society) with
  `find_or_create_by!` — idempotent, safe to re-run.
- Canonical event URL is `society_event_path(event.society, event)`; bare `event_path` is
  a legacy alias.
- Don't confuse the two veiling partials: `_event_card` is a standalone link; `_event_line`
  is plain text for `<a>`-wrapped feed cards. Both veil private societies identically.
