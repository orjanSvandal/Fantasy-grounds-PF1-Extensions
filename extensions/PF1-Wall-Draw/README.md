# Wall Draw

Current version: 1.9.0

Deleting a linked wall marker or its Combat Tracker entry also removes the managed wall.

Copy the .ext to the Fantasy Grounds data folder under `extensions/`. Replace any earlier copy before enabling it. See [installation](../../README.md#installation).

Enable **Feature: PF1 Wall Draw** alongside **PF1 Spell Targeting** with wall placement API 7 or later. Use the map tools to draw or manage walls, or configure a compatible Cast in PFRPG or 3.5E. Use the [Wall Art companion](modules/PF1-Wall-Art/README.md) for bundled wall images. The module and extension are separate packages.

Wall settings and spell profiles include dimensions, panel and hardness controls. Wall records live under `pf1walldraw.walls`; per-spell settings use `pf1wd`. Managed wall combatants use `pf1wd_*` links and state. Line-of-sight editing and rendering depend on the map APIs available at runtime.

Wall Draw registers a provider with Spell Targeting, uses its placement and marker helpers, and attaches to the map toolbar and token double-click events. In the primary rulesets it observes Combat Tracker wound updates for managed wall panels. Other extensions that capture the map, edit layers/occluders, or target managed wall combatants should be tested alongside it.

## Player placement

Use Spell Targeting 1.32.0 or later in PFRPG or 3.5E. Put your owned PC on a shared square-grid map through the Combat Tracker. Use Cast on a recognized wall spell or choose **From Wall Draw** in Area Targets. The GM can save custom spell formulas. Choose an allowed form, adjust height for area budgets or halve thickness where offered, then place corners or a circle center on the map. Use Reset to redraw or Cancel to discard the preview. Cast submits the placement and clears the preview.

**Wall Draw – Require GM approval for player walls** defaults to Off in campaign options. When enabled, the GM reviews the caster, dimensions and route relative to the caster in a text dialog. OK accepts. Cancel or closing declines. The host rechecks the proposal before creating the wall. The original Cast resumes only on success. One request may be outstanding per sheet.

The host uses the current sheet, token, scale, range, section budget and the same available barrier data as GM placement. Requests are limited to 512 points, 4096 panels and 64 KiB. Manual map drawing and managed wall editing remain GM functions.

Simulated PFRPG and 3.5E tests cover player placement. Live two-client testing, native dialog scaling and artwork checks remain outstanding. Try an owned Wall of Stone, a ring and an out-of-range route with approval both off and on. Verify only accepted walls appear once with artwork, LoS, panels and a tracker entry.

## Automatic line of sight

Enable line of sight on the map. In the wall setup, choose **Wall** under **Map occlusion** to block vision and movement. **Sight only** lets tokens pass, **Transparent barrier** lets them see through, and **Off** creates no barrier.

The GM's host creates barriers along intact base panels on placement, breach, restoration and redraw. Use **Walls → Redraw** on an existing wall to retry. Check for any barriers you previously duplicated by hand, as separate GM-created layers remain under your control.

With Wall Art installed, Wall Draw checks the endpoints and blocking settings of the transparent image layers against a live map export. If the assets are absent or do not match, it tries a single layer using an isolated test import before updating the image field. This second method requires a writable map and a 4.6 or newer image export. The host uses `PF1-Wall-Draw-sight.xml` in the campaign folder as temporary storage. If verification fails, the wall manager gives a reason and offers the **Wall points** layer for manual conversion.

For a module map, Wall Draw keeps the module name on the database path and looks for the plain image field in the export. If direct export fails, it can check the placed layers in a temporary campaign copy. It never writes that copy back to the live map. If this check fails, try an editable campaign copy of the map.

For troubleshooting, open `/console`, draw a new wall and check the lines beginning with `Wall Draw LoS`. The wall manager shows the failure reason even when the points guide fails. A module map's saved layer changes can be in `campaigns/<campaign>/moduledb/<module>.xml`. The campaign's `db.xml` stores the wall status under `pf1walldraw.walls`.

The 1.8.7 tests use simulated APIs and include a reproduction based on a PFRPG campaign saved with Fantasy Grounds 5.1.18, Wall Draw 1.8.6 and Spell Targeting 1.28.0. Native asset placement, live image updates and player visibility still need testing in Fantasy Grounds Unity with PFRPG and 3.5E. Test in a copy of your campaign first. 5E compatibility remains experimental.
