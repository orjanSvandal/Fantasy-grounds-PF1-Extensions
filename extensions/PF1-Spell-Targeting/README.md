# Spell Targeting

Current version: 1.28.0

Copy the .ext to the Fantasy Grounds data folder under `extensions/`. Replace any earlier copy before enabling it. See [installation](../../README.md#installation).

Enable **Feature: PF1 Spell Targeting**. In PFRPG or 3.5E, configure a compatible Cast action and use its targeting preview to place an area and review targets before resolving the native Cast. The code includes range and area settings, target restrictions, spell suggestions, 3D/grid placement, and optional spell tokens with duration. The map launcher is gated by ruleset; the source also contains conditional compatible cast adapters for 5E, PFRPG2/SFRPG2 and AD&D/2E, plus a shared core path. Those adapters do not establish full ruleset coverage.

Cast settings use the `pf1at` child, duration records and runtime drafts use `pf1at_*` nodes, and map marker metadata is tied to the campaign and Combat Tracker. Preview state and temporary targets are session state. The extension runs without Wall Draw, Combat Rewind, or Power Words.

The wall placement API declares version 7. Wall Draw registers a provider and a spell-name matcher via `PF1SpellTargeting.registerWallPlacementProvider(provider, matchesSpell)`, then shares placement, map capture and marker helpers. This is a single provider slot. See [integration and runtime checks](../../docs/integration.md).

The native adapter wraps `SpellManager.onSpellAction`, `PowerActionManagerCore.performAction`, and `ActionsManager.actionDirect`. It temporarily wraps `TargetingManager.getFullTargets` for target substitution and attaches marker cleanup to combat callbacks. Compatible cast adapters wrap available ruleset managers. Other map-capture or Cast extensions can affect preview and dispatch.
