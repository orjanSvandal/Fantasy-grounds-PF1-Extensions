# Extension integration

The reported load orders come from the packaged manifests. Actual execution order and availability also depend on Fantasy Grounds initialization, dependency handling and the ruleset version.

| Extension | Declared load order | Interaction |
| --- | ---: | --- |
| [Resource Manager](../extensions/PF1-Resource-Manager/API.md) | 1080 | Host transactions, managed abilities, native action costs, afflictions and Combat Rewind participation. |
| Map & Geometry Manager | 1090 | Standalone host geometry service and PC Combat tab controls. [API and examples](../extensions/PF1-Map-Geometry-Manager/API.md). |
| Skill Checks | 1100 | Attaches check data to native attacks. If Auto Damage is available, Stored Roll reads the active action context. |
| Auto Damage | 1150 | Observes attack/check outcomes and damage application. Can use Skill Checks results to start links. Exposes transient action data for other extensions. |
| Power Words | 1160 | Chains native Cast and effect hooks. Spell Targeting checks whether the action has ONCAST rows when handling compatible preview requests. |
| Combat Rewind | 1200 | Intercepts its configured rewind Casts and snapshots initiative changes. Spell Targeting checks `pf1rw_cast` to exclude these Casts. |
| Wall Draw | 1209 | Declares `PF1-Spell-Targeting` as an extension dependency and checks its wall placement API version at tabletop initialization. |
| Spell Targeting | 1210 | Coordinates wall placement with Wall Draw and consults existing Cast adapters. Linked Casts with explicit targets pass through its native `actionDirect` wrapper. |
| Trigger & Reaction Manager | 1220 | Installs a native result adapter at initialization and host gates after tabletop observers. Optionally calls Auto Damage 1.5 and Map & Geometry v1. |
| [PF1 Minion Combat Manager](../extensions/PF1-Minion-Combat-Manager/README.md) | 1250 | PFRPG host. Uses Geometry 0.2.8, Auto Damage 1.5.1 and Trigger & Reaction Manager 0.1.3. |

## Shared hooks and data

- **Cast dispatch.** Skill Checks, Auto Damage, Power Words, Combat Rewind and Spell Targeting all wrap `SpellManager.onSpellAction` in applicable rulesets. Preserve the wrapper chain, extra arguments, return values and the distinction between a full Cast and one sub-roll. Auto Damage and Power Words also observe result callbacks for Cast phases. Replacing an existing callback can silently suppress another extension.
- **Attack and damage.** Skill Checks and Auto Damage share attack builders, roll dispatch, and result paths. Skill Checks wraps defense calculation for Feint. Auto Damage snapshots applied damage and HP in native health/damage callbacks rather than measuring from the damage dice. Keep temporary roll metadata and hidden-roll handling intact across host/client dispatch.
- **Combat transitions.** Combat Rewind listens for initiative and turn changes. Spell Targeting checks marker expiration after combat or effect transitions, including `CombatManager.onInitChangeEvent`, `nextActor`, `nextRound`, and effect expiration methods. Rewinding combat does not guarantee arbitrary extension records, transient contexts, or external map layers roll back.
- **Merged windows.** Four extensions join `power_action_editor_cast`. Auto Damage and Skill Checks also join `char_weapon_editor_main`. Spell Targeting and Wall Draw both join native map windows and toolbars. Check control placement, script chaining and whether a map already has active input capture.
- **Map state.** Spell Targeting delegates supported wall placement to one registered provider. Wall Draw shares capture and marker functions, updates managed panel combatants, and renders with optional module assets. Spell Targeting recognizes marker/wall metadata when selecting actors. Review image API support and combatant filtering when adding geometry, pathfinding or automation.

## Interfaces in use

- **Host NPC turns.** [Minion Combat Manager](../extensions/PF1-Minion-Combat-Manager/README.md) consumes [geometry and transient route previews](../extensions/PF1-Map-Geometry-Manager/API.md#temporary-path-previews-in-028), [native NPC component completion](../extensions/PF1-Auto-Damage/src/PF1-Auto-Damage-Action-Data-API.md#native-npc-components-in-151) and the [reaction queue](../extensions/PF1-Trigger-Reaction-Manager/API.md#queue-operations). See the [turn test matrix](../extensions/PF1-Minion-Combat-Manager/TESTING.md) before changing provider callbacks.

- `PF1AutoDamageData` has the [published-in-package API and reaction example](../extensions/PF1-Auto-Damage/src/PF1-Auto-Damage-Action-Data-API.md). Action data is visible only for the context lifetime and to the session that receives the relevant native data.
- Wall Draw checks `PF1SpellTargeting.wallPlacementApiVersion` and calls `registerWallPlacementProvider(offerPlacement, PF1WallDrawProfiles.matchesSpell)`. Use [the registration code](../extensions/PF1-Wall-Draw/src/scripts/manager_wall_draw.lua) and [the dispatcher](../extensions/PF1-Spell-Targeting/src/scripts/manager_spell_targeting.lua) together when editing the provider contract. The provider is specific to wall placement. It shares helpers for manual placement and marker creation.
- The `pf1rw_cast` flag and `PF1StatEffects.hasCastRows` are existing integration points. Other exported script functions primarily serve package internals and native UI bindings. Verify their contracts before using them across extensions.

- [Trigger & Reaction Manager API](../extensions/PF1-Trigger-Reaction-Manager/API.md) describes local publication, continuations, parent identities and lifecycle notifications. See its [test matrix](../extensions/PF1-Trigger-Reaction-Manager/TESTING.md) before changing roll hooks or the Auto Damage link API.

## Fantasy Grounds Unity smoke checks

Use a disposable campaign and repeat applicable scenarios in PFRPG and 3.5E. Run extensions alone where possible, then enable the combinations that use the shared hooks.

1. Compare a normal weapon attack and a configured Attack Check. Test hit, miss, and an opposed roll. Check linked damage, temporary HP, and a Stored Roll consumer including provider absence.
2. Cast from the native spell UI with and without a targeting preview. Check attack, spell resistance, both save outcomes, and one ONCAST effect. Verify linked casts with explicit targets resolve once.
3. Create combat snapshots, apply damage or advance initiative, and rewind. Check approval, restored fields, and marker behavior. Repeat with an owned actor connecting as a player.
4. Create and manage a wall with Spell Targeting and Wall Draw, including removing or breaching a panel. Check the wall's art with Wall Art installed, then verify behavior when the asset pack is absent. Close/reopen the map and save/reload the campaign to check persisted wall settings.

Static source inspection and package validation cannot exercise the tabletop, genuine network delivery, native ruleset callbacks, or compatibility with other extensions. The repository's pure-Lua smoke checks cover selected calculations outside Fantasy Grounds.

For map compatibility and multiplayer checks follow the [geometry test plan](../extensions/PF1-Map-Geometry-Manager/TESTING.md). The service skips Spell Targeting markers and Wall Draw panel combatants. Only exported occluders affect blocking.
