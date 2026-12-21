# Bottle catalog

A reference row helps a member identify a bottle. Only a catalog bottle can receive reviews or appear in a lineup. Do not bulk-copy the reference table into the catalog.

## Setup and refresh

Run migrations before serving the new code. The database owner needs permission to enable PostgreSQL's pg_trgm extension. In the intended Rails environment, run

```sh
bin/rails db:migrate
bin/rails 'bottles:reference:import[all]'
```

The task reads the latest monthly Oregon price list first, then Connecticut registrations, using the Oregon brand prefixes to help filter registrations. It also loads the international selections from `config/catalog/world.yml`. To retry one source, substitute `or`, `ct` or `world` for `all` in the brackets. Source identifiers keep repeated imports from creating additional rows for the same listing. An interrupted write can leave some batches updated. Rerun to finish. Old listings stay available because discontinued bottles can still be tasted.

The two trade sources are [Oregon's monthly listings](https://data.oregon.gov/d/vmf2-f83h) and [Connecticut's registrations](https://data.ct.gov/d/u6ds-fzyp). They cover products registered or sold in those states. Multiple sizes, trade abbreviations, older releases and incomplete details are common. Counts of rows or search keys do not measure total distinct whiskeys. The import takes no photos from either source.

International selections are hand-checked product facts. Each group records the source URL, country and style. Keep the release key stable across spelling changes. Include ABV only when documented for that release. The country is an editable starting point for the region field. Check the label before saving. To load international entries alone without a network request, run `bin/rails 'bottles:reference:import[world]'`.

## Member experience

Search for an existing bottle first. A reference suggestion opens an editable form. Check the label, including release, age, batch and strength. A name suggestion expires after one hour. The typed name remains available if the suggestion expires. Only saving the form can create a bottle. Choosing an existing match returns to the review or event.

The catalog works without an external model. The integrated branch includes an optional second opinion when ANTHROPIC_API_KEY is configured. It sends bottle details for ambiguous matches and cannot authorize a merge. Leave the key unset for local-only matching.

## Staff review

Open Admin → Bottles → Needs review. New entries are immediately available. Check identity fields, compare similar entries, and mark the details checked. Editing the identity reopens the entry. Use aliases for genuine alternative spellings. Include release details in the name for variants. Never merge two releases solely because they share a brand.

Before a merge, inspect the collision counts. If the same member reviewed both bottles at one event or reviewed both outside an event, the merge stops. Both bottles and all reviews stay intact. Check the release details and the linked reviews. Reviews from distinct events can move together. The merge updates draft lineups and redirects old URLs. Wait for live tastings to finish before merging. If a draft changed, reopen it before publishing.

## Label photos

Members can contribute a photo while adding a bottle or on an existing bottle without a staff pin. Both paths require permission, decode and re-encode the upload as WebP and strip metadata. The submission stays out of the catalog until approved. Existing review photos and legacy label attachments keep their previous behavior.

Open Admin → Bottles → Photo submissions. Compare the submitted name with the current bottle, especially after a merge. Inspect the full image for the age, cask, strength, legibility, bystanders and private details. Approval makes the submission the pinned image. Unpin the current image before approving a replacement. A full admin can decline a submission, which schedules removal of the image. The decision and consent time stay on record. If a member has a pending photo on both bottles, decide one before merging.

Pinned images take priority over exact catalog photos. The bottle page falls back to an existing review image or legacy label, then a generic illustration. Search shows pins and exact catalog photos only.

The local photo register in `config/catalog/photographs.yml` records the original file page, author, SHA-256 digest, license and approved label spellings. Check the original and its license individually. Use [CC0](https://creativecommons.org/publicdomain/zero/1.0/) photographs here. Keep producer marks in their product identification context. CC0 does not grant trademark rights or imply endorsement. A strength mismatch always blocks display. Use `require_strength: true` when a name spans multiple strengths. Never map a family name to an arbitrary release.

For each key, place two upright, metadata-free WebP files under `app/assets/images/catalog/`. Fit the full photo inside 1080 × 1440 pixels and the `-thumb` version inside 192 × 240, preserving the aspect ratio. Check both sizes against the label. Restart the app after updating the photo register.
