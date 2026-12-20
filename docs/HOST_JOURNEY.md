# From deck to tasting

## What the admin report measures

Under Admin → Tastings, open **Visitor conversion and referral sources**. A visitor is a browser that opted in. Its first measured page may come after earlier unmeasured visits. Declined visits, tracking protection, switching devices and cleared cookies limit the estimate. A referral category describes where a visit came from. It cannot establish why someone subscribed.

- The first 30 days show counts in progress. The paid rate includes only browsers with a complete 30 days of observation. A checkout starts when a subscription checkout session exists. Payment requires a positive invoice. Previewing a script means opening it.
- Returning account holders do not count as new signups. A browser that signs up can be linked to an account, so these records are pseudonymous. The analytics row omits IP addresses, raw URLs, invite codes and form contents. The footer control removes that browser's record. Production expires records daily after 180 days.
- Visitor follow-up measures reviewing and repeat hosting within 90 days of the visit. The separate member repeat measure uses the first completed tasting of a society the member created, provided that tasting finished after the welcome credit. It allows 60 days for that same society to finish a second tasting. Plans without that credit are outside this particular measure.

## Catalog and hosting

After the migration, preview the reviewed pours with `bin/rails catalog:link_deck_pours`. Preview rolls back. `APPLY=yes bin/rails catalog:link_deck_pours` applies the reviewed list on the selected database. Inspect **Admin → Bottle matching** for ambiguous releases. The source list is in `db/catalog/approved_pours.json`. Existing links and flexible pours are skipped.

Check an owned deck with slides and one with a file only. The owner should see one title and the available actions together. Open a draft twice and confirm it keeps its lineup and spends no further credit. Swap a bottle, check the host's shopping list, publish, then follow an invite from a signed-out browser. Confirm the correct event opens after joining. Check a blind tasting as a guest before revealing the bottles.

## Visual checks

- On a phone, compare the actual deck cover, first slides and speaker notes to the owner's page. A visitor should recognize the deck after buying it. Keep the hosting action beside the deck and remove duplicate confirmation panels.
- In a draft-only account, check that the saved tasting takes precedence over empty lists. Check a scheduled tasting, a live one and the results separately.
- In the library, type part of a bottle name, wait for results, then keep typing. Check keyboard focus, sorting, results count and clearing filters. At 320, 390, 768 and 1280 pixels, check both signed-in and guest navigation.
- Read the screen without the logo. Where a generic slogan could fit any club, use a specific bottle, a line from the actual script or a fact about the group's next tasting. Keep real cover credits legible even when they need to wrap.
