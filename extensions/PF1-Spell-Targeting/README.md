# Spell Targeting

Current version: 1.30.0

Copy the .ext to the Fantasy Grounds data folder under `extensions/`. Replace any earlier copy before enabling it. See [installation](../../README.md#installation).

Enable **Feature: PF1 Spell Targeting**. In PFRPG or 3.5E, configure a compatible Cast action and use its targeting preview to place an area and review targets before resolving the native Cast. The code includes range and area settings, target restrictions, spell suggestions, 3D/grid placement, and optional spell tokens with duration. The map launcher is gated by ruleset; the source also contains conditional compatible cast adapters for 5E, PFRPG2/SFRPG2 and AD&D/2E, plus a shared core path. Those adapters do not establish full ruleset coverage.

Cast settings use the `pf1at` child, duration records and runtime drafts use `pf1at_*` nodes, and map marker metadata is tied to the campaign and Combat Tracker. Preview state and temporary targets are session state. The extension runs without Wall Draw, Combat Rewind, or Power Words.

The wall placement API declares version 7. Wall Draw registers a provider and a spell-name matcher via `PF1SpellTargeting.registerWallPlacementProvider(provider, matchesSpell)`, then shares placement, map capture and marker helpers. This is a single provider slot. See [integration and runtime checks](../../docs/integration.md).

The native adapter wraps `SpellManager.onSpellAction`, `PowerActionManagerCore.performAction`, and `ActionsManager.actionDirect`. It temporarily wraps `TargetingManager.getFullTargets` for target substitution and attaches marker cleanup to combat callbacks. Compatible cast adapters wrap available ruleset managers. Other map-capture or Cast extensions can affect preview and dispatch.

## Teleport in 1.30.0

For a PFRPG or 3.5E Cast action, choose **Area Targets → Teleport**. Enable [Geometry Map Manager 0.5.0](../PF1-Map-Geometry-Manager/TELEPORT.md) on host and clients and use a square grid. New configurations require `PF1MapGeometry.version == 1`, `teleportVersion == 2` and both projection and request functions. Older or missing Geo versions leave saved settings intact. Re-enable a compatible Geo version to use or edit them.

**Self** starts with the caster selected. **Targets** uses the ordinary creature picker, faction, caster exclusion, count, spacing, range and formula controls. Review the highlights and choose **Choose destination**. The original `pf1at.destination` values `map` and `swap` keep their meaning.

| Destination | How to use it |
| --- | --- |
| Group Teleport | Place the caster's reference point, even if the caster stays behind. The preview follows the pointer and preserves each occupied square, gap and orientation. |
| Individual Teleport | Choose a destination for each creature in selection order. The name and progress appear on the map. The range ring and compass follow the current creature. Earlier destinations stay blue. Click **Next creature** to continue or **Back** to revise a choice. |
| Creature Swap | Select the same number of distinct partners in order. First swaps with first, second with second, and so on. Both groups participate in the Cast. Each creature keeps its own footprint at its partner's original top-left cell. |

Click a square to lock a map destination and click again to change it. **Direction & Distance** accepts compass clicks, dragging and numeric input. Bearings increase clockwise from north (0°, east 90°, south 180°, west 270°). Set feet with the slider or edit the field. With unlimited range the slider starts at 100 ft and larger values can be typed. Confirm returns to the map with the choice selected. Cancel keeps the existing selections. Geo snaps to cells, so the final displacement may differ from the entered distance.

**Cast** starts resolution after all selections are complete. Map destinations require no sight, line of effect or path. Previews draw requested cells only and never query occupancy, walls or possible alternatives at the destination.

### Resolution and authority

* `PF1MapGeometry.calculateTeleport(request)` projects a group or a single creature using `anchor`, `tokens` and either `position` or `direction` with `distance`. Spell Targeting stores each `requested` position and renders the returned `footprint`. Swap derives both endpoints from a zero-distance projection.
* A player uses their own PC sheet. Targets can include other PCs and NPCs. The player sends ordered choices via the temporary owner-writable `pf1at_teleport_cast` field. The GM clears the field, checks the sheet, action, participants, map and settings, then rebuilds the preview with Geo. A mismatch rejects the request. The host runs the native Cast once for that PC. The player's local modifier stack is not transferred. Only a private outcome goes back over OOB. The client never supplies a verdict or issues a movement request.
* CoreRPG's `onActionPostTargeting` binds the host's native roll group and target list to the plan. Result wrappers observe Cast, attack, castclc and any resulting clc roll. The native save description carries the cast ID to `onSavePostResolve` after native target removal. Each target waits only for phases present in this Cast. Successful saves and failed SR checks exclude creatures even if automatic removal is disabled. Duplicates are ignored. No timer or extra resource deduction is used.
* The host consumes the job once all results arrive and dispatch succeeds. It drops resisted creatures, or the entire original pair if either partner resisted. An empty result ends there. Otherwise it checks the map with a projection and calls `PF1MapGeometry.requestTeleport({anchor=caster, tokens=ids, destinations=positions}, callback)` once. Each remaining CT path has exactly one original `{x,y}` cell. No group translation or re-pairing is applied at execution.
* Geo handles validation, alternatives, GM review, movement and geometry updates. The callback can run during submission or later. Cancellation, rejection and failure do not retry or refund resources. Pending rolls are session-local and cleared on shutdown. If a native result never arrives the spell cannot authorize movement. Both peers need matching extensions and an active connection.

### Verification

Run from the repository root with Lua 5.1 and Python 3.

```sh
lua5.1 extensions/PF1-Spell-Targeting/tests/teleport.lua
lua5.1 extensions/PF1-Map-Geometry-Manager/tests/teleport.lua
lua5.1 tests/smoke.lua
python3 tools/build.py build PF1-Spell-Targeting
python3 tools/build.py verify PF1-Spell-Targeting
```

The Spell Targeting suite uses Geo's projection code and simulated map controls, rolls, transport and request callbacks. Geo's own simulation exercises conflicts and GM decisions. No live Fantasy Grounds version has been verified. Repeat these checks in PFRPG and 3.5E with a GM and a player. Other rulesets retain their existing adapters without Teleport.

1. Open a five-foot grid. Place caster A and creatures B, C and D apart. Make C Large (2×2). Hide another token and mask part of the map. Set 50 ft range. With Self, Group Teleport and no save or SR, click four cells east and Cast. Expect one native Cast and one resource use.
2. Select B and C. Verify count, filters and spacing. Move the cursor across a wall and over masked cells. Expect five highlighted cells, unchanged gaps, no rotation and no hidden information. Lock four cells east of A. Both participants should move four cells east and A should stay put.
3. Select B then C for Individual Teleport. Set B's square and advance. Check C's name, progress, 2×2 footprint and B's blue cell. Enter 180° and 20 ft for C. Go back, edit B, advance and Cast. C should land four cells south of its own origin. Check all four cardinal bearings and an oblique angle. Reject 51 ft. Cancel the compass and verify selections remain.
4. Give B and C Will saves and C spell resistance. Delay the last roll and vary the order. Expect no GM review or movement before all results. Let B save and C fail with SR overcome. Expect only C at its planned destination. Repeat with both resisting, SR alone, and automatic target removal on and off.
5. Test Creature Swap with Self and one partner, then A/B followed by C/D. Reject duplicate, overlapping and incomplete groups. Confirm A↔C and B↔D. Let C save and verify only B↔D moves. Have one member of each pair save and expect no request.
6. Cast as a player on another PC and an NPC. Block a landing. Verify the GM alone sees one review after resolution. Try alternative placement, force, cancellation and closing the review in separate casts. Verify the player's outcome and that cancellation leaves all tokens in place. Check modifier handling and resource use on both machines.
7. Reload with Geo disabled or 0.4.0. Check a new spell and a previously saved Teleport, then re-enable Geo 0.5.0 and verify settings. Repeat ordinary Chain Lightning with primary spacing, a normal save spell, circle, burst, line, cone and cubes. Compare highlights, target removal, markers and resource use with the previous release.
