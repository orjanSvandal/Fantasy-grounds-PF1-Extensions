# Wall Draw

Current version: 1.8.5

Copy the .ext to the Fantasy Grounds data folder under `extensions/`. Replace any earlier copy before enabling it. See [installation](../../README.md#installation).

Enable **Feature: PF1 Wall Draw** alongside **PF1 Spell Targeting** with wall placement API 7 or later. Use the map tools to draw or manage walls, or configure a compatible Cast in PFRPG or 3.5E. Use the [Wall Art companion](modules/PF1-Wall-Art/README.md) for bundled wall images. The module and extension are separate packages.

Wall settings and spell profiles include dimensions, panel and hardness controls. Wall records live under `pf1walldraw.walls`; per-spell settings use `pf1wd`. Managed wall combatants use `pf1wd_*` links and state. Line-of-sight editing and rendering depend on the map APIs available at runtime.

Wall Draw registers a provider with Spell Targeting, uses its placement and marker helpers, and attaches to the map toolbar and token double-click events. In the primary rulesets it observes Combat Tracker wound updates for managed wall panels. Other extensions that capture the map, edit layers/occluders, or target managed wall combatants should be tested alongside it.
