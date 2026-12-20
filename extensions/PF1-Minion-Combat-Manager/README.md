# PF1 Minion Combat Manager

Current version: 0.2.0

Host automation for hostile PFRPG NPCs. This is a test build. Back up the campaign and run the [live checks](TESTING.md) before using it in play.

## Getting started

Copy the compressed extensions from `dist/` to the Fantasy Grounds data folder under `extensions/`. Remove older copies. Enable PF1 Minion Combat Manager, Map & Geometry Manager 0.3.0, Auto Damage 1.5.1 and Trigger & Reaction Manager 0.1.3. Enable Skill Checks 1.5.0 for Acrobatics. See [dependencies and integration contracts](DEPENDENCIES.md).

Set Auto Damage on Hit to **Always** for unattended turns. **Ask** waits for decisions. **Off** disables automation. Open the square-grid map on the host, use feet and check geometry with `/mgstatus`. Refresh with `/mgrefresh` after door or toggleable wall edits. Use Trigger & Reaction Manager to configure actual reactions.

Choose Manual, Semi-automatic or Fully automatic when a hostile NPC first becomes active. **Remember** saves its mode. Otherwise the choice applies once. The group checkbox applies mode and persistence to identical hostile CT entries currently present. Matching uses the original source record, falling back to a name without instance numbering. Each caster warning is acknowledged separately. Use **M** to edit or reset control. Editing the active NPC this way stops its automation.

## Reviewing a turn

Both modes use the same template, scoring, Geometry request and executor. Automatic asks for one result. Semi-automatic starts with five by default and adds **End turn**. **More choices** extends the existing ordered search. Changes to settings, combat inputs or geometry require a new plan. An inconclusive objective stops the search at its priority. Earlier confirmed options remain available.

Hover over a recommendation to inspect damage, effective damage, defeat chance, cover, flanking, precision, cost and exposure. An asterisk flags an incomplete estimate. Hover also previews the route on the host map, with blue footprints and a gold destination. Enable `/mgoverlay hover` if necessary. Safe movement concerns registered departure threats only. An attack can still provoke. Conditional routes show the opponent and estimated success percentage of each required check.

Choose an action to lock it. **Manual control** and closing the picker leave initiative in place. Pause waits for a safe boundary. Finish any active prompts. Resume validates remaining work. Abort, closing the running window or `/mcm stop` leaves committed work intact. Native rolls, damage and reactions already dispatched may finish. Check chat before taking over.

## Tactics and storage

Use **Tactics** and click the template name to cycle presets and saved templates. Change weights and switches, then use the settings for this turn, remember the NPC, remember its type, or select **Auto next turns** to remember this NPC's tactics and change future control. The current choice remains with the GM. **Save custom template** writes a reusable named copy. Reusing a custom name updates that copy. Saved NPC settings are independent snapshots. Reset individual and type overrides separately. Remembering a type removes the current NPC's individual override and leaves other individual overrides intact.

The host resolves `mcm.tactics` on the CT entry before `pf1mcm.types` by source link or normalized name, then the default. Custom presets live in `pf1mcm.custom`. Control mode and spell acknowledgement stay in `mcm.mode` and `mcm.ack`. Execution IDs and temporary choices are session-local.

| Template | Policy |
| --- | --- |
| Mindless | Nearest target by footprint distance, CT path breaks ties. Stationary full then single, step full then single, normal single, double approach. Uses normal routes. |
| Standard Melee | Balances expected and effective damage, defeat probability, proximity and exposure. |
| Aggressive | Greater raw damage and defeat weights, accepts exposure. |
| Defensive | Rejects ordinary exposed movement, prefers clear attacks and permits retreat. |
| Rogue | Seeks flank and precision opportunities and permits Acrobatics. |
| Ranged | Favors ranged profiles and a 30 ft distance. |
| Skirmisher | Favors distance, lower exposure, Acrobatics and repositioning. |

Intelligence at most 2 selects Mindless. Otherwise recognized Sneak Attack selects Rogue, ranged-only selects Ranged and other NPCs default to Standard Melee. Nearest priority bypasses statistical ranking. Other templates weight raw damage, HP-capped damage and defeat probability, add the weapon preference, and subtract proximity cost per five feet, cover AC cost, distance deviation and movement risk. Safe routes win equivalent ties. Extra movement when already in range incurs a repositioning cost. Positioning follows attack opportunities. Allowed attack types, movement modes, exposure and minimum check probability constrain candidates. Full routines and precision benefit through damage distributions.

## Estimation and execution

- `actor.lua` and `weapons.lua` preserve native alternatives, counts, iterative bonuses and component-specific bands. The catalogue uses the Pathfinder RPG Core Rulebook equipment table, Ultimate Equipment weapon tables and Ultimate Combat firearm tables. It covers projectile, thrown, dual-mode, reach and special weapons. Name normalization removes enhancements, common materials and descriptive prefixes. Native mode and numeric metadata take priority. An unknown melee weapon uses ordinary reach. An unknown ranged weapon requires an increment. Without a known category only the first explicit increment is used. Put range information after damage, for example `Javelin +6 ranged (1d6+3) range increment 30 ft.`.
- `stats.lua` convolves discrete dice and attack distributions. Natural 1 and 20, threat and confirmation, native critical multipliers, misses, concealment, unconditional DR, simple typed resistance, temporary HP and the entire routine contribute to the estimate. Hypothetical flat-footed, touch, flanking and ordinary defenses remain separate. Unknown inputs are flagged. Dice and outcome caches expire with the plan.
- For clear Sneak Attack dice, a qualifying melee flank or supported flat-footed state allows one added precision clause per hit, limited to 30 ft for ranged attacks. Precision does not multiply on a critical. The clause is attached only to a freshly parsed step delivered to Auto Damage. Concealment, supported immunities, ambiguous native extra dice, existing precision or attacker DMG effects prevent automatic additions. No global effect, independent roll or HP write is used.
- `templates.lua`, `objectives.lua` and `plan.lua` order plausible scenarios, ask Geometry for legal results and price the returned component distances, penalties, cover and flanks again. A five-foot step can precede a native full routine or single. Ordinary movement permits a single. A double move only positions. Approach uses a bounded future attack position. Away considers all opponents.
- `acrobatics.lua` estimates checks from listed Acrobatics and CMD. Half speed is budgeted before searching. Full speed adds 10 to the DC and each additional opponent adds 2 in departure order. Only selected conditional routes roll. A failed verdict leaves that opponent's AoOs live on the same route. Success applies narrowly scoped, temporary Geometry leases.
- `executor.lua` serializes checks, validates the locked route again, executes movement, rechecks each attack and waits for Auto Damage context and reaction completion before advancing once. `turn.lua` and `ui.lua` own host events and dialogs. Use `/mcm debug on` for detailed console diagnostics and `/mcm debug off` to disable them.

## Known limitations

* No live FGU verification yet. Host-only PFRPG. Use a fresh turn with no prior manual actions. The providers cannot account for unrelated manual actions, ammunition, reloads, head switching, every special weapon rule or all movement already spent.
* Charge is manual. **Charge preview only** estimates the hypothetical +2 attack against ordinary defenses for a single melee routine. It does not certify the route or apply the continuing AC penalty. No spellcasting, multi-target allocation, advanced special abilities or statistical AoO damage.
* Estimates model supported native numbers. Conditional effects, hidden modifiers, defense substitutions, unusual damage types, precision already folded into unlabelled base dice, immunity exceptions and changes during roll reactions can alter outcomes. Verify ambiguous NPCs manually. Flanks use Geometry partner reach and supported ability checks. Geometric flank, range and cover adjustments are applied to fresh steps. Avoid stacking equivalent manual modifiers or third-party adjustments.
* Land movement assumes ordinary terrain when Geometry has no terrain data. Acrobatics excludes known difficult or unavailable terrain, observed movement restrictions and enemy-occupied spaces. Explicitly check armor, load, special terrain and conditions that the stat block omits. A missing skill, CMD, provider or verifiable AoO registration excludes that conditional option.
* Bounded Geometry searches can be inconclusive. Stale routes, failed checks at the API level, interrupted actions, removed targets or NPC death return control to the GM. No partial attack retry. Missing door updates require a manual Geometry refresh.
* Technical watchdogs need an asynchronous `Timer.start`. Movement allows 60 ticks without progress, other technical waits 120. Pauses and recognized prompts suspend accounting. Without timers, use `/mcm stop` for missing callbacks. Elapsed time never acknowledges an action.
