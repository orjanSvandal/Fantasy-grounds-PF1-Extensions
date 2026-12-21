# Power Words

Current version: 2.1.0

Copy the .ext to the Fantasy Grounds data folder under `extensions/`. Replace any earlier copy before enabling it. See [installation](../../README.md#installation).

Enable **Feature: PF1 and 3.5E Power Words** in PFRPG or 3.5E. Add tags to existing effect labels or spell Effect actions. `APPLYIF` checks actor statistics at application time, `STATDUR` sets rounds, `ROLLVAR` shares named rolls within a cast, and `ONCAST` dispatches effects after native attack, spell resistance and save outcomes. `DEATHEFFECT` applies the implemented death logic and immunity checks. See the [effect examples](src/EFFECT-EXAMPLES.txt) and [packaged guide](src/README.txt). Use `/pf1statstatus` for diagnostics.

Configuration lives in native Effect labels and action settings. A cast's pending validation and named rolls use transient state. No other extension is required. Spell Targeting consults `PF1StatEffects.hasCastRows` when validating a preview request. This is an existing integration point in the source.

The extension wraps effect evaluation and application in `EffectManager` and the legacy `EffectManager35E` adapter. Cast handling chains native spell dispatch, `ActionsManager` launch/output methods and existing result handlers. Changes to cast phases or handler order can affect ONCAST timing.

Other extensions can [query statistics and compare expressions](API.md) on the host or client with `PF1StatEffects` API v1. Run `lua5.1 tests/api.lua` from this directory for the simulated PC, NPC and effect checks.
