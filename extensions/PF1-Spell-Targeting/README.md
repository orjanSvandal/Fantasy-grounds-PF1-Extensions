# Spell Targeting

Current version: 1.29.0

Copy the .ext to the Fantasy Grounds data folder under `extensions/`. Replace any earlier copy before enabling it. See [installation](../../README.md#installation).

Enable **Feature: PF1 Spell Targeting**. In PFRPG or 3.5E, configure a compatible Cast action and use its targeting preview to place an area and review targets before resolving the native Cast. The code includes range and area settings, target restrictions, spell suggestions, 3D/grid placement, and optional spell tokens with duration. The map launcher is gated by ruleset; the source also contains conditional compatible cast adapters for 5E, PFRPG2/SFRPG2 and AD&D/2E, plus a shared core path. Those adapters do not establish full ruleset coverage.

Cast settings use the `pf1at` child, duration records and runtime drafts use `pf1at_*` nodes, and map marker metadata is tied to the campaign and Combat Tracker. Preview state and temporary targets are session state. The extension runs without Wall Draw, Combat Rewind, or Power Words.

The wall placement API declares version 7. Wall Draw registers a provider and a spell-name matcher via `PF1SpellTargeting.registerWallPlacementProvider(provider, matchesSpell)`, then shares placement, map capture and marker helpers. This is a single provider slot. See [integration and runtime checks](../../docs/integration.md).

The native adapter wraps `SpellManager.onSpellAction`, `PowerActionManagerCore.performAction`, and `ActionsManager.actionDirect`. It temporarily wraps `TargetingManager.getFullTargets` for target substitution and attaches marker cleanup to combat callbacks. Compatible cast adapters wrap available ruleset managers. Other map-capture or Cast extensions can affect preview and dispatch.

## Teleport in 1.29.0

For a PFRPG or 3.5E Cast action, choose **Area Targets → Teleport**. This requires [Geometry Map Manager 0.4.0](../PF1-Map-Geometry-Manager/TELEPORT.md) on a square grid. New configurations omit Teleport if the projection or request API is missing. Existing Teleport records remain readable. Re-enable Geo to use or edit their teleport settings. These settings are separate from manual map presets.

* **Self** starts with the caster selected. **Targets** uses the ordinary ordered creature picker, faction, caster exclusion, count, spacing, range and formula controls. Choose **Choose destination** after reviewing the highlights.
* **Map Location** follows the pointer with all occupied cells. The cursor positions the caster's reference point even when only allies move. Click to lock, click another square to change it, then Cast. The destination requires no sight, line of effect or path. A preview describes the requested shape only. It never tests hidden occupancy or predicts a safe landing.
* **Direction & Distance** opens the compass. Click or drag, or enter degrees clockwise from east (south 90°, west 180°, north 270°). Enter feet or drag the slider. With unlimited range the slider starts at 100 ft and larger values can be typed. Confirm returns to the map with the destination selected. Cancel keeps the current selection. Geo rounds the vector to cells, so the final displacement can differ from the entered distance.
* **Swap is preview only with Geo 0.4.0.** Select the same number of distinct secondary creatures. Review pairs in selection order. The preview stores paired top-left coordinates with each creature's own size. It stops before Cast. Geo on main at 9c18442 accepts one translation per request and has no individual destination API. Separate moves would break atomic pairing and GM review. Swap execution remains blocked.

The GM can cast for mixed groups. A player needs their own PC anchor and may move only PCs they own. Run mixed or NPC casts on the GM machine. Keep both extensions enabled on both sides.

### Resolution and authority

Spell Targeting uses the v1 dot functions `PF1MapGeometry.calculateTeleport(request)` and `PF1MapGeometry.requestTeleport(request, callback)`. The first projects CT paths in `tokens` relative to `anchor` using `position={x,y}` or `distance,direction`. The preview uses returned `dx,dy`, per-token `requested` cells and complete `footprint` arrays. Swap obtains original cells with a zero displacement. All plans are temporary. Only Geo validates placements, handles conflicts, obtains GM decisions, moves tokens and updates geometry.

The normal Cast runs once through the existing preview continuation. CoreRPG's `onActionPostTargeting` binds the native roll group to that confirmed plan. Result wrappers observe Cast, attack and the native castclc decision. When it starts a clc roll, that roll's final native result or SR message settles resistance. Native save descriptions carry the cast ID to the host's `onSavePostResolve` event after native target removal. For player casts the host returns the verdict privately to the owner. No player message can create a host teleport job.

Each target waits only for phases present in the Cast. Duplicate verdicts are ignored. Once dispatch returns successfully and all phases finish, the job is consumed before submitting at most one request. A successful save or failed SR check excludes that creature even if automatic removal is disabled. No eligible targets means no request. A second projection checks the remaining absolute destinations against the original plan. A changed map or incompatible formation cancels the operation. Geo may complete inline, reject submission, or call back later after GM review. Cancellation and failure do not retry or refund resources. Pending rolls are session-local and cleared on shutdown. If a result is never delivered the spell cannot authorize movement.

### Verification

Run from the repository root with Lua 5.1 and Python 3.

```sh
lua5.1 extensions/PF1-Spell-Targeting/tests/teleport.lua
lua5.1 tests/smoke.lua
python3 tools/build.py build PF1-Spell-Targeting
python3 tools/build.py verify PF1-Spell-Targeting
```

The teleport suite uses Geo's projection code. Map controls, native results, network delivery and final request handling are simulated. No live Fantasy Grounds version has been verified. PFRPG and 3.5E require the following manual checks. Other rulesets retain their existing adapters without Teleport.

1. Open a five-foot square grid as GM and player. Place caster A and creatures B, C and D at separated cells. Make C Large (2×2). Hide another token and mask part of the map. Set a 50 ft range. Start with Self and no save or SR. Click four cells east and Cast. Expect only A to move four cells, with one ordinary resource use.
2. Choose Targets and select B and C. Verify count, filters and spacing. Move the cursor across a wall and over masked cells. Expect five highlighted cells, unchanged gaps, no rotation and no hidden information. Lock four cells east of A. Both participants should move four cells east and A should stay put.
3. Open the compass, drag to a non-cardinal bearing, edit feet and check slider synchronization. Reject 51 ft. Cancel and verify both selections remain. Confirm 90° and 20 ft, then Cast. Expect four cells south. Repeat with a caster-level range.
4. Give B and C a Will save and C spell resistance. Use manual rolls to delay the last result. Resolve in both orders. No movement or GM review should occur while any save or SR check is outstanding. Let B save and C fail its save with SR overcome. Expect one request for C at its original planned destination. Repeat with both resisting and expect no request. Repeat with SR alone and automatic target removal on and off.
5. Block a landing with a token. Verify the GM alone gets a single review after resolution. Try alternative placement, force and cancellation in separate casts. Cancel and close must leave all tokens in place. Verify a player-owned Self cast and the GM-only restriction for mixed ownership.
6. For Swap, try Self with one partner, then select A/B followed by C/D. Reject overlaps, duplicates and incomplete groups. Review A↔C and B↔D with no Cast or movement. The simulation verifies that A resisting leaves only B↔D. **Deferred until Geo supports individual destinations** — repeat in FGU with one successful save per pair, check that neither member of a resisted pair moves, and verify one GM operation for all intact pairs.
7. Reload without Geo. Check a new spell and a previously saved Teleport, then re-enable Geo and verify settings. Repeat ordinary Chain Lightning with primary spacing, a normal save spell, circle, burst, line, cone and cubes. Verify highlights, target removal, markers and resource consumption against the previous release.
