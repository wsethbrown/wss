---
name: wss-design-system
description: WSS visual identity, tokens, layout rules, CSS traps (sticky/overflow), and REJECTED design directions. Use for any UI change, new page, or layout bug.
---

# WSS Design System

**The 2026 redesign replaced the char/amber/Fraunces system.** Source of truth:
`docs/redesign/DESIGN_SYSTEM.md` (rules, tokens, components, rejected directions) and
`app/assets/tailwind/application.css` (tokens). Reference implementation: the homepage,
`app/views/home/index.html.erb`. Read the design-system doc before any UI change; when this skill and the doc
disagree, the doc wins (and the homepage beats both).

## Shared pieces
`shared/_page_header` (page title with one optional `<em>`, shown the same as the rest of the heading; lede, actions, back link),
`DesignHelper#deck_cover` (first slide → featured image → plain `bg-char`; a deck page
with no cover drops the cover column instead) and `DesignHelper#avatar` (profile image →
initials on `bg-whiskey-100`; never `avatar_color`). Both layouts have `lang="en"` and a
skip link (`#main-content`, `#admin-main`).

## In one paragraph
Warm paper ground; white rounded cards with a hairline edge and no shadow; bottle green
(`char`/`ink`) for headings, primary buttons, the floating nav, the footer and at most one
solid panel per view; the logo orange (`mark`) only as a small mark. Instrument Sans for
headings and UI, Source Serif 4 for long reads only. Headings are one upright face: a page
heading's `<em>` turning phrase looks the same as the rest of the heading: never italic, never serif, no lighter weight
(one base rule in `application.css`). Every visual is real product data. Sentence case, no small-caps eyebrows.
Meta lines are joined with commas through `DesignHelper#meta_line`, never a middle dot
("Bourbon, beginner, 45 min"; `test/integration/no_middle_dots_test.rb` guards it; the admin
panel and the footer tagline are the exceptions). Photographs go through `shared/_duotone`,
at most one per screenful.

## Traps (each cost hours)
1. **`whiskey-*` is green now.** The scale kept its name; 50-200 are paper and hairlines,
   500-950 are greens. `bg-whiskey-600` on a `bg-char` surface is invisible.
2. **position: sticky dies if any ancestor is a scroll container.** Never `height: 100%`
   or `overflow-x: hidden` on body/main; body uses `overflow-x: clip`. The homepage's
   pinned presentation depends on this.
3. **The nav floats** 12px from the top, so pages start at `pt-24`. Full-bleed pages
   (see the `full_bleed` list in `layouts/application.html.erb`) clear it themselves.
4. **Admin layout**: fixed sidebar from `lg` + `main` with `lg:ml-60 min-w-0` (a top
   bar with a menu below `lg`). Never `flex-1` on main. Admin pages use the pattern
   partials in `app/views/admin/shared/` (see the `wss-admin` skill).
5. **Attachments have no filename column**: order `slide_images` by `:id`.
6. **Tailwind can't see dynamic classes** (`bg-<%= color %>-50`). Never interpolate.
7. **A global `.btn` exists.** Don't reuse that class name for a page-scoped style.
8. **Turbo ignores `data-confirm`.** Use `data: { turbo_confirm: ... }` (on the form for
   `button_to`: `form: { data: { turbo_confirm: ... } }`).
9. **Rebuild CSS** after touching `application.css`: `bin/rails tailwindcss:build`
   (the dev Procfile watcher does it; a bare `rails server` does not).

## Copy
User-facing copy is proposed, never just edited. Redesign work reuses existing words and
lists anything new for owner approval. No fabricated content.

## REJECTED directions — do not re-propose
Brown/amber palette; any yellow or mustard; flat full-bleed colour-block sections with
oversized type; letterspaced small-caps eyebrows; display-serif headings; an italic serif phrase inside a sans heading; glassmorphism,
gradient text, blur blobs; skeuomorphism (shelves, spines, plaques); hard offset sticker
shadows; title-on-a-box deck covers.

## Design studies kept for reference
`/?design=next`, `/?design=next2` and `/?design=next4` render earlier homepage studies
(admin-only in production). The owner asked to keep them; do not delete without asking.
