# Bottle catalog

A reference row helps a member identify a bottle. Only a catalog bottle can receive reviews or appear in a lineup. Do not bulk-copy the reference table into the catalog.

## Setup and refresh

Run migrations before serving the new code. The database owner needs permission to enable PostgreSQL's pg_trgm extension. In the intended Rails environment, run

```sh
bin/rails db:migrate
bin/rails 'bottles:reference:import[all]'
```

The task reads the latest monthly Oregon price list first, then Connecticut registrations, using the Oregon brand prefixes to help filter registrations. To retry one source, substitute `or` or `ct` for `all` in the brackets. Source identifiers keep repeated imports from creating additional rows for the same listing. An interrupted write can leave some batches updated. Rerun to finish. Old listings stay available because discontinued bottles can still be tasted.

The sources are [Oregon's monthly listings](https://data.oregon.gov/d/vmf2-f83h) and [Connecticut's registrations](https://data.ct.gov/d/u6ds-fzyp). They cover products registered or sold in those states. Multiple sizes, trade abbreviations, older releases and incomplete details are common. Counts of rows or search keys do not measure total distinct whiskeys. The import takes no photos from either source.

## Member experience

Search for an existing bottle first. A reference suggestion opens an editable form. Check the label, including release, age, batch and strength. A name suggestion expires after one hour. The typed name remains available if the suggestion expires. Only saving the form can create a bottle. Choosing an existing match returns to the review or event.

The catalog works without an external model. The integrated branch includes an optional second opinion when ANTHROPIC_API_KEY is configured. It sends bottle details for ambiguous matches and cannot authorize a merge. Leave the key unset for local-only matching.

## Staff review

Open Admin → Bottles → Needs review. New entries are immediately available. Check identity fields, compare similar entries, and mark the details checked. Editing the identity reopens the entry. Use aliases for genuine alternative spellings. Include release details in the name for variants. Never merge two releases solely because they share a brand.

Before a merge, inspect the collision counts. When a member reviewed both entries in the same context, the kept entry's review survives and the other is deleted. The merge updates draft lineups and redirects old URLs. Wait for live tastings to finish before merging. If a draft changed, reopen it before publishing.

Use Needs a pinned photo for image work. Check that the exact release matches the label and that the photograph is cleared for publication. Upload a centered 4:5 portrait. A pinned photo takes priority. Without a photo the site renders a generic illustration, which is not a label reference.
