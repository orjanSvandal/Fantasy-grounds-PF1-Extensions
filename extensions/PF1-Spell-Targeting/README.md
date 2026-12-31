# Spell Targeting

Current version: 1.33.0

Active native area previews can carry a shared execution identifier and release an optional hold on cancellation. Preview dispatch resumes at most once.

[Native layout and compatibility checks](../../docs/native-layout.md)

Copy the .ext to the Fantasy Grounds data folder under `extensions/`. Replace any earlier copy before enabling it. See [installation](../../README.md#installation).

Enable **Feature: PF1 Spell Targeting**. In PFRPG or 3.5E, configure a compatible Cast action and use its targeting preview to place an area and review targets before resolving the native Cast. The code includes range and area settings, target restrictions, spell suggestions, 3D/grid placement, and optional spell tokens with duration. The map launcher is gated by ruleset; the source also contains conditional compatible cast adapters for 5E, PFRPG2/SFRPG2 and AD&D/2E, plus a shared core path. Those adapters do not establish full ruleset coverage.

Cast settings use the `pf1at` child, duration records and runtime drafts use `pf1at_*` nodes, and map marker metadata is tied to the campaign and Combat Tracker. Preview state and temporary targets are session state. The extension runs without Wall Draw, Combat Rewind, or Power Words.

The wall placement API declares version 7. Wall Draw registers a provider and a spell-name matcher via `PF1SpellTargeting.registerWallPlacementProvider(provider, matchesSpell)`, then shares placement, map capture and marker helpers. This is a single provider slot. See [integration and runtime checks](../../docs/integration.md).

The native adapter wraps `SpellManager.onSpellAction`, `PowerActionManagerCore.performAction`, and `ActionsManager.actionDirect`. It temporarily wraps `TargetingManager.getFullTargets` for target substitution and attaches marker cleanup to combat callbacks. Compatible cast adapters wrap available ruleset managers. Other map-capture or Cast extensions can affect preview and dispatch.

## Map alignment and UI scaling

Keep your preferred UI scale. Spell Targeting reads it when refreshing a map preview. Targeting clicks, marker positions, grid cells and the passive range ring share one conversion. WASD pans by a map cell and preserves native zoom.

For live verification, try 75%, 100%, 125%, 150% and 200% at low, normal and high map zoom. Pan to put the caster away from the centre. Check the creature ring, each cone corner, grid outlines for circle, burst, line and cubes, and a large teleport footprint. Repeat after panning, resizing and changing scale. Check both a player and the GM.

To investigate a mismatch, enter `/pf1atscale on`, open Targets, and click the centre of the caster away from the viewport centre. In `/console`, compare clickUI with sourceUI and clickMap with sourceMap. Repeat after panning and zooming. Record the scale, map zoom, engine build and a screenshot. A scale value of unavailable means the client did not provide a UI scale and the original conversion was used. Enter `/pf1atscale off` to stop. Samples stay local and contain no token names or hidden map geometry.

## Teleport

Use **Area Targets → Teleport** on a PFRPG or 3.5E Cast action with a square map and [Geometry Map Manager](../PF1-Map-Geometry-Manager/TELEPORT.md) on host and clients. Geo API version 1 with teleport version 2 is required. Disabling Geo hides Teleport for new configurations and preserves existing spells.

**First target self** reads the previous Self/Targets choice. Yes selects the caster first, counting toward the limit. No lets you click the caster when eligible. Teleport ignores the old **Caster in selection** value and clears the exclusion when saved. Other shapes keep their existing caster filter.

| Destination | Selection |
| --- | --- |
| Group Teleport | Select creatures, choose **Choose destination** and point at the caster's projected position, even when the caster stays behind. Click again to adjust. The whole formation translates without rotation, preserving gaps and token sizes. |
| Individual Teleport | Click a creature, then its square. Repeat in any order. With First target self the first prompt asks for the caster's destination. Earlier footprints stay blue. The summary shows names and top-left grid cells. Hover for the full list. |
| Creature Swap | Select primaries, choose **Choose destination**, then pick an equal number of distinct partners in order. First swaps with first and second with second. Each participant retains its own footprint and elevation at the partner's original top-left cell. |

In Individual mode, **Undo** reopens the last destination. Use it again to remove the pending creature. The required first caster stays selected. **Cast** is available between completed pairs, including before the limit. At the limit, Cast or Undo. No selection moves a token or spends the spell. Cancel or close the map to discard the preview. If the source, grid, settings or participants change, check the updated selection or reopen it after cancellation.

### Two ranges

* **Targeting range** uses native distance between the caster and a live creature. Enter feet or Unlimited. Leave blank to follow Placement range, including formulas.
* **Placement range** applies separately to every intended destination from the original caster. Geo supplies snapped footprints. Hypothetical distance uses the nearest occupied cells, elevation difference and campaign diagonal setting. The blue boundary shows where the cursor can place the formation. Red footprints indicate an out-of-range request. The numeric readout shows the farthest destination and remains available when the outline is suppressed at low zoom or extreme range. The client never checks destination occupancy or undiscovered walls.
* **Direction & Distance** uses the current creature for Individual and the caster for Group. Click the dial, drag the slider or edit degrees and feet. Bearings run clockwise from north at 0°, east at 90°, south at 180° and west at 270°. Cancel returns to the map. Confirm applies Geo's snapped displacement to the preview. The slider bounds travel, which can exceed placement range. A creature 40 ft east can travel 100 ft west to land 60 ft west of the caster. Moving 25 ft farther east would be out of range.
* Existing creature filters, count formulas, spacing and line-of-effect warnings still apply. Blind placement needs no destination sight, clear path or line of effect. No new destination visibility override is introduced.

### Saving throws

Set **Saving throws** alongside **Creatures** on the Cast action. This applies to native configured shapes including Targets and areas, independently of who can be selected. It leaves the configured save type and DC intact. Manual save sub-rolls are unchanged.

| Setting | Who attempts a configured save |
| --- | --- |
| Normal (default) | All targets selected by native Cast |
| Enemies only | Friend versus foe in either direction |
| Allies only | Same known friend or foe faction, plus the caster themself |
| None | Nobody |

Neutral, missing and unrecognized factions match neither selective option. The caster always counts as their own ally. Select Normal if an unknown relationship should roll. With All creatures, Enemies only and Will negates, two allies remain affected without rolling, while each enemy makes its own Will save. All four still undergo applicable attack and spell resistance checks.

### Resolution and compatibility

The host reconstructs player choices from the owned PC's Cast record and issues one native Cast. The player's local modifier stack does not transfer. Teleport waits for actual results, filters by CT identity and submits one batch. Independent survivors keep their original cells. A successful save, missed attack or failed SR check removes both members of a swap pair. Geo must validate all surviving swaps at their exact positions before submission. An invalid batch stops. For other modes Geo can offer GM review with a conservative alternative radius, sometimes zero near a range boundary. Cancellation after casting does not refund the spell.

See [the public API and integration limits](API.md) for the save predicate, linked actions, mounted creatures, Geo rollback and the Power Words change needed for ONCAST on exempt targets. Use Normal for existing Power Words automation that must resolve on every target until that integration is available.

## Verification

From the repository root run the following commands. The optional last test uses locally installed ruleset scripts with a simulated engine.

```sh
lua5.1 extensions/PF1-Spell-Targeting/tests/teleport.lua
lua5.1 extensions/PF1-Spell-Targeting/tests/saves.lua
lua5.1 extensions/PF1-Map-Geometry-Manager/tests/teleport.lua
lua5.1 extensions/PF1-Map-Geometry-Manager/tests/mounted.lua
lua5.1 tests/smoke.lua
python3 tools/build.py validate all
python3 tools/build.py build all
python3 tools/build.py verify all
lua5.1 extensions/PF1-Spell-Targeting/tests/saves.lua /tmp/fg-native-rulesets/current
```

The teleport test includes a simulated UI scale matrix with five scales, three zoom levels and two viewport positions. It models the viewpoint zoom in display pixels per image pixel. The Lua tests exercise Geo projection, map controls, filtering, roll order, actor IDs, permissions, stale callbacks, failed checks, repeated notifications and batch submission with simulated inputs. They do not start Fantasy Grounds Unity.

### Live Fantasy Grounds checklist, still required

Repeat with PFRPG and 3.5E, recording the engine build and extension versions.

1. **P0 — Player and GM.** On a five-foot grid set three targets, All creatures, Will negates and Enemies only. Alternate ally → cell, enemy → cell. Cast early and then repeat to the cap with First target self. Delay saves and SR. Verify one Cast, one resource use, no premature movement and no reassignment of a resisted target's cell. Test two allies and two foes with both PC and NPC casters, then Normal, Allies only, None and no save configured.
2. **P0 — Swap.** Swap an ally and enemy, then two pairs including the caster. Try two allies and two enemies. Test both, one and neither saving, a failed attack and SR. Verify intact surviving pairs and no movement on an occupied, overlapping or invalid footprint. Repeat with a Large participant, elevation, a rider and a mount. Inspect movement and reaction events.
3. **P0 — Placement.** Test the 40/60 ft example by pointer and compass, including all cardinal bearings and an oblique angle. Include the caster, a 2×2 token, elevation and separated group members. Compare the outline and final cells. Hide an NPC and mask terrain. Confirm no disclosure. Test GM conflict choices and cancellation after delayed resolution.
4. **P1 — Lifecycle.** Undo, cancel during each stage, close and reopen the map, change settings, delete a CT participant, move the caster to another map and disconnect the owner. Check stale callbacks, resource use and marker cleanup. Disable Geo and reopen saved spells. Repeat ordinary targeting without optional extensions.
5. **P1 — Integration.** Compare ordinary Chain Lightning, circles, burst, cone, line, cubes, marker durations and automatic save removal. Repeat with Auto Damage linked rows, Trigger reactions and Power Words ONCAST, PASSSAVE, FAILSAVE and ROLLVAR. Verify exempt actors cause no save events and check the Power Words limitation in the API notes.

With Wall Draw 1.9.0, players can preview walls from owned PFRPG and 3.5E Cast actions. Reset or cancel locally. Confirm sends the route to the host. Native Cast waits for creation and optional GM approval.
