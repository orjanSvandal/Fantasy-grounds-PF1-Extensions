# Map & Geometry Manager

Current version: 0.12.5

[Native layout and compatibility checks](../../docs/native-layout.md)

A standalone square-grid extension for Fantasy Grounds Unity. **PFRPG and 3.5E** remain the primary systems. **CoreRPG and 5E** are experimental pending tabletop testing. It provides a host geometry service, PC reach settings, local map highlights and movement previews. The GM can explicitly execute a previewed route. Host extensions can also supply a route. The controller handles actions, attack rolls and reaction eligibility.

[Public API](API.md) · [Teleportation](TELEPORT.md) · [Design and measurements](DESIGN.md) · [Tabletop test plan](TESTING.md) · [Changes](CHANGELOG.md)

Use `/mgoverlay selected` as GM to follow the selection on each map. Selecting, deselecting and changing groups do not require a timer or a geometry refresh. Hover, targets and selection are independent.

### Map edges and shifted images

Geo locates single images and maps assembled from multiple image tiles automatically. No layer naming is required. Moving the artwork changes the playable edges while the native grid origin stays fixed. Negative coordinates are valid. Check `/mgstatus` for **layer asset** or **combined images**. An empty lighting layer does not extend the map.

For tiles, Geo uses complete cells inside the combined rectangle when its dimensions match the native image size within one pixel. Gaps between tiles may be playable. A decorative bitmap can also enlarge this rectangle. If a single ground image actually defines the whole map, you can still name it **Geo Base** to override other images. Paint-only maps have no verified layer rectangle.

After moving, scaling, rotating or renaming layers, use **Refresh Map Geometry** or `/mgrefresh`. Check `/mgstatus` for the grid limits and their source. A **zero-origin estimate** warning means Geo can only use the traditional rectangle starting at pixel (0,0). On a shifted map this may exclude valid squares or include empty canvas. Verify edges before guided movement or placement. See [bounds and limitations](DESIGN.md#playable-image-bounds).

### Testing 0.12.5 on CoreRPG and 5E

[Migration report and capability matrix](Geo-CoreRPG-5E-Migration-Report.md) · [Integration examples](API.md#ruleset-support)

Open a bounded square map with CT-linked tokens as GM. Select a token and use `/mgreach 10` to set its Geo radius in map units, `/mgreach reset` to restore the native input and `/mgoverlay hover` to inspect reach. Use `/mgstatus` and **Refresh Map Geometry** after editing walls or doors. Target a second actor and try `/mgdistance`, `/mgloe`, `/mglos` and `/mgcover`. A geometric sight check cannot establish what a particular player can see.

Preview with `/mgreachable 30`. Use `/mgroute 12 8 30` for a path to cell (12,8) with budget 30, then `/mgvalidate` and `/mgmove`. Route preview alone never moves a token. A safe route avoids registered exits only. Teleportation and map diagnostics are GM-only in these modes. Generic CoreRPG displays obstruction counts and installs no attack modifier.

5E offers two independent GM options, **Automatic Cover** and **Automatic Flanking**. Both default to None. All, Enemy Only and Ally Only refer to the attacker. Cover uses native half and superior cover. Total cover warns the GM. Flanking grants native advantage for the optional geometric convention. Check special senses, incapacitation, feat exceptions and visibility at the table. Native 5E handles normal and long range, nearby enemies and effects on recognized rolls. Geo does not issue opportunity attacks.

### PFRPG and 3.5E

A Medium creature at 10 feet occupies 10–15 feet. A Huge creature at the same elevation occupies 10–25 feet. Melee, flanking and movement reactions now use the nearest occupied layers. Shots can clear intervening creatures above or below the line. Walls retain their full height. See the [combat geometry contract](API.md#combat-elevation-and-point-blank-shot) and [test plan](TESTING.md).

In PFRPG, **Automatic Range Penalties** also enables **Point-Blank Shot**. A qualifying ranged weapon roll within 30 feet shows **[Point-Blank Shot +1]**. Direct targeted damage uses the current distance. Automatic delayed damage requires the originating roll. Auto Damage 1.9.0 passes the original target-specific roll for each eligible weapon application. Combined weapon clauses share one aggregate annotation. Existing campaign options and the Clear shot editor are unchanged.

## Spatial State reactions

With Trigger & Reaction Manager State v1, guided movement can pause before or after each physical step. Manual drags, elevation changes, mounting and geometric reach crossings publish committed observations. Existing AoO rules remain independent. See [six setup examples](API.md#six-editor-examples) for the editor and optional Power Words 2.2 expressions.

## Mounted combat

1. Open the GM map. Use individual Combat Tracker entries for both creatures. Open **Mount** on the rider’s PC Combat tab or at the bottom of the NPC sheet opened from the tracker.
2. Select exactly one mount token on the map and click **Select Mount**. Players can select their own PCs. For any other mount the GM selects it once on the rider’s sheet, authorizing that pairing. Players can then toggle their own rider.
3. Overlap the actual tokens on the same map and click **Mounted Off** to switch it on. Drag either token. The rider centres on the mount and uses its native Combat Tracker space. Each keeps its own reach and elevation. Click **Mounted On** to dismount. Selection persists. Selecting a different mount dismounts first.
4. The GM can cycle **Mode** or **Reset Move** on the rider’s panel. One shared allowance defaults to the selected speed and resets when the rider activates. A manual drag uses endpoint distance and can exceed the allowance. Geo routes enforce known remaining distance. Use GM judgement for difficult terrain on manual drags and extra actions.

**Optional dependency** — [Initiative Nanny](https://github.com/Farratto/InitiativeNanny) provides one coordinated turn through SHARETURN. Without it, both CT entries retain separate turns at the same initiative. Geo leaves existing initiative effects alone. CoreRPG updates the rider’s token grid size. Geo preserves visual scale where supported. Dismount before disabling Geo so it can restore the rider’s space. Verify arrow labels and area previews in your client, especially after changing effects. See the [mounted API](API.md#mounted-combat) for targeting, permissions, reaction events and teleportation.

## Automatic attack modifiers

In campaign options under **Map & Geometry Manager**, the GM can independently set **Automatic Cover**, **Automatic Flanking**, **Automatic Range Penalties** and **Automatic Firearm Touch Attacks** to **None**, **All** (default), **Enemy Only** (foe) or **Ally Only** (friend). The attacker's Combat Tracker faction selects the rule, regardless of PC or NPC. Neutral attackers qualify only under All.

Use a linked attacker and a visible target on the same open GM map. Refresh Map Geometry after wall or door edits. Partial cover uses the native partial button. Ordinary cover uses the native Cover button. Creature screens use the same two grades as walls. A different manual cover choice takes priority. Total cover warns the GM and leaves the attack running. Eligible melee attacks show **[Flanke +2]**. Neither ruleset has a native flanking preset. Avoid adding another numerical +2 manually.

For PFRPG, **Automatic Range Penalties** applies −2 per increment after the first, or −1 with Far Shot in the attacker's feat names. An attack at exactly one increment has no penalty. A known out-of-range shot shows **[Beyond maximum range]** and continues for GM adjudication without an automatic penalty. **Automatic Firearm Touch Attacks** uses the native **[TOUCH]** tag through the first increment for early guns or the first five for advanced guns. A manual touch attack stays a touch attack.

Live ranged attacks use Fantasy Grounds token distance, including elevation. Riders use the mount footprint and their own elevation. Projected shots and unavailable native distances use a 3D grid estimate. Compare the native value in `/mgdistance` with the target arrow.

Geo reads the matching ranged Actions weapon's range increment. The [weapon catalogue and API](API.md#ranged-weapons-and-attacks) cover standard PF1 names and explicit custom records. Unknown increments leave the attack unchanged. 3.5E uses explicit increments only, skips Far Shot and has no automatic firearm touch. The 110-foot preview cap does not limit attacks.

Player rolls wait for one private host response. On a timerless client with a lost reply, use `/mgattackresume` to continue the oldest waiting attack without automation. Leave the relevant faction off for controllers already baking bonuses into their rolls, including current Minion plans. See [attack integration](API.md#attack-eligibility-and-automatic-modifiers) and [live tests](TESTING.md).

## Teleport a group

Select linked tokens on one map and run `/mgteleport list`. Try `/mgteleport check 1 xy 12 8` before `/mgteleport go 1 xy 12 8`. Anchor numbers follow CT path order. For 30 feet east use `/mgteleport go 1 dir 30 90`. Bearings now start at north and increase clockwise. With two selected tokens, try `/mgteleport check 1 each 12 8 4 15` for separate destinations in list order. A valid group moves immediately without movement reactions. If blocked, the GM can accept a complete nearest placement, explicitly force the requested squares within map bounds or cancel. Use Refresh Map Geometry after edits. The [integration guide](TELEPORT.md) covers privacy, search limits, placement and callbacks.

## First session

1. Download the Map & Geometry Manager artifact from the **Validate and build** run for this revision. Extract the outer ZIP. Put **PF1-Map-Geometry-Manager-v0.10.0.ext** in the Fantasy Grounds data folder under **extensions**. Leave the extension itself compressed. Remove duplicate versions.
2. In a disposable PFRPG or 3.5E campaign, enable **PF1 Map & Geometry Manager**. No other extension is required. Check the startup version in chat.
3. Open a square-grid map as GM. Place a friendly PC and an enemy from the Combat Tracker (CT). Run `/mgstatus`. Verify scale, counts and wall source. Use `/mgrefresh` after changing doors, walls or LoS.
4. On the host, hover over an enabled CT token. **Mint** marks uncovered reach. **Sky blue** marks partial cover and **blue-violet** marks regular cover. Total cover stays blank. Cyan replaces mint for estimates from saved walls. Gold is raw distance only. In group views light blue indicates overlap. Use `/mgoverlay hover` to return to the default view and `/mgoverlay off` to restore native hover.
   On a five-foot grid, a one-square creature with five feet of reach updates immediately. For larger footprints or longer reach, hosts with timers show gold until one second after the last manual move. Without timers the host calculates immediately. Hostile reach is calculated on hover. Try `/mgoverlay selected` and `/mgreach` to inspect the selected ally.
5. Run `/mgactive on`, then `/mgoverlay active` for purple test threats. Select the enemy, enable `/mgmovementdebug on` and walk through the area one square at a time. Compare `/mgreachable 30` and `/mgreachable 30 safe`.

## Ranged weapons on Actions

In a ranged weapon editor enable **Clear shot** (off by default). **Max. (ft)** starts at 30 for a new weapon. Enter a nonnegative distance from the target, or double-click the field to clear the additional limit. Zero and blank are distinct. Both settings persist on the weapon row. Target exactly one creature on the same open square-grid map. Hover the row on Actions. The attack buttons and rolls retain their native behavior.

The GM sees the current footprint if the shot is clear. Otherwise the display marks every tied lowest-cost firing position reachable in one normal move. Movement costs include the map distance rule and any supplied terrain. The preview reads the PC sheet speed and needs live geometry. A shorter optional distance can bring positions closer. A legal shot must be in range and have line of effect with no cover. **The route may provoke reactions.** No token moves.

Players can hover their own PC tokens to see the same Geo reach colors as the GM. Move off the token to clear. The host must have the same map open. Native hover underlays can remain visible underneath.

In PFRPG and 3.5E, hover an enabled **Clear shot** weapon on your own friendly PC with one visible target. Green marks the current clear footprint or all tied nearest firing positions. Purple marks intermediate cells on their routes. Routes can overlap and may provoke. The preview never moves a token. Leave the row to clear it or hover again after a map change.

The host sends only the resulting highlights to the character owner. Hidden obstacles and creatures affect the result, so colors and routes can indirectly reveal their presence, including in unexplored areas.

**Actions previews stop at 110 feet** on both GM and player machines. A composite longbow therefore shows one full range increment. The GM computer calculates cover automatically for both views. No manual sharing is needed. Weapon ranges used by combat queries and attack rolls are unchanged.

The preview uses the shorter of 110 feet and the weapon maximum. Automatic range uses ten increments for projectiles or five for thrown weapons. Automatic thrown detection uses the Thrown property or a linked item's melee or thrown subtype. Existing positive Increments overrides still limit the preview. The editor no longer shows that legacy setting.

## Reach on a character

The **Combat** tab has a **Reach** button beside base attack and a quick profile switch. Click the active profile label to alternate between 1 and 2. Each PC stores both profiles and the active choice. The GM and owner use native sheet editing permissions. **Enable Reach** starts checked. Clearing it removes automatic reach and highlights while keeping occupancy and general queries.

Click a mode to cycle through **Default**, **Base + value** and **Static**. Default uses current CT reach, with native size-based reach for an unplaced character's sheet summary. Enter a signed modifier or a fixed maximum in map distance units. Minimum is inclusive. A minimum above the maximum yields empty reach. A 5-foot default plus 5 with minimum 10 threatens the 10-foot band and excludes adjacent cells. The Value field is hidden in Default mode. Its stored value reappears when switching modes. For a 10–20 foot band, choose **Static**, Value **20**, Minimum **10**. Default with a 5-foot base and Minimum 10 yields no cells. The Max column and active summary show the actual result. A profile change takes effect immediately. The CT's native reach field is untouched.

## Threats and cover

Select the attacker, target one CT token and run `/mgcover`. Only uncovered squares in the active band count as threatened for attacks of opportunity. The sky blue and blue-violet squares allow ordinary attacks with cover. Active mode excludes them. Use `/mgloe` for line of effect or `/mgcover ranged` to inspect a shot. The cover command checks geometry independently of weapon range.

- Ranged attacks estimate how much of the **whole target** one firing corner can see. Clear corners and clear samples give no cover. With obstruction, more than half exposed gives partial cover (+2 AC), and half or less gives regular cover (+4 AC). Only hard geometry can deny line of effect. A narrow opening may still permit an attack. The GM can check `/mgcover ranged` for the final sample count. A small obstacle between samples may go undetected.
- For reach attacks, a single eligible source corner must see all four target corners for no hard cover. Three clear corners suggest partial cover (+2 AC, +1 Reflex) at the GM's discretion. One or two suggest cover (+4 AC, +2 Reflex). An opening exposing only part of an edge allows a covered attack. Total cover prevents the attack.
- Adjacent melee checks every eligible corner line for walls. With large creatures, the attacker can use a better occupied square on either end. Lines through the attacker's own footprint are excluded.
- For reach, intervening CT creatures give partial soft cover (+2 AC) when three of four rays are clear, or regular soft cover (+4 AC) when two or fewer are clear. A ray blocked by both a creature and a wall counts once. Only walls affect Reflex and can block line of effect. **Ignore soft cover from allies** in the Reach window applies to both profiles and defaults off. Enable it for a relevant feat. It leaves enemies, neutral creatures and walls in place. Feats are not detected automatically.
- A ray can cross an ally, an enemy and a wall. Ignoring the ally leaves both other obstructions in place. The GM can compare wall-clear, creature-clear and combined counts with `/mgcover ranged`. The count is for the selected firing corner. A full screen of creatures still allows a normal attack.
- Cover changes attack rolls only when Automatic Cover applies. Reflex bonuses are informational.

### Movement and elevation

Test the departed cell against the vertical and horizontal reach band together. A Huge guard at 10 feet with 5-foot reach can reach an adjacent target at 25 feet. A Medium guard at 10 feet cannot. A height change alone invalidates old routes without generating a departure. Routes assume level movement.

Use `/mgmovementdebug on` to compare general departure reactions and the separate **Movement AoO** candidates. A 5-foot step or teleport has no ordinary movement AoO. The map highlights, sight, cover and attack exposure stay planar. Eligibility belongs to the reaction consumer.

Geo can move a token one grid transition at a time. The pre-step callback lets a reaction consumer pause a move before departure. Declining an attack allows movement to continue. If the attack incapacitates the mover the consumer should stop it. Trigger & Reaction Manager 0.1.3 uses this callback and the height-filtered list for eligible movement AoOs. A manual drag only supplies observed changes.

### Check a barrier

Select a nearby token, run `/mgrefresh` and then `/mgbarriers`. If the export fails, save the layer ID and field reported by `/mgbarriers`. Gold indicates raw reach. Wait for a valid snapshot before testing door behavior. Compare the nearest coordinates, flags, reach and sight after opening the door and repeating both commands. Geo keeps its last snapshot until refreshed. A copied module or saved map may omit live changes.

Walls block reach. Doors, toggleable walls and windows block it while closed. A closed window allows sight. Illusions allow reach. A pit only blocks reach if exported as triggered, trapped or sprung. A corner beyond a wall cannot start an attack. If the outer edge of a preplaced token grazes a wall, try moving away. A wall through the interior still prevents a valid start.

### Door changes during play

After opening or closing a door, click **Refresh Map Geometry** in the GM image toolbar for that map or run `/mgrefresh` for all open maps before checking cover, planning or moving. Repeat any preview that used the old geometry. The GM can drag the command to a hotkey. Automatic door detection is on hold pending a supported FGU event.

### Adjacent melee diagnostics

Select the attacker and target one adjacent Medium creature. Run `/mgcoverdebug on` to draw the actual melee test. Green indicates a clear ray, red a blocked or excluded one. Amber marks a rejected source corner. The GM chat shows numbered reasons and counts. Use `/mgcoverdebug 7` to isolate one of 16 overlapping rays. Run `/mgcover melee` to repeat or `/mgcoverdebug off` to clear and disable. The default is off. See [the ray investigation](DESIGN.md#adjacent-melee-investigation).

## GM commands

Select exactly one CT token across open maps. For a measurement, select two CT tokens on the same map or select one endpoint of a target arrow. Outgoing links take priority. A single incoming link is accepted when there are no outgoing links. Coordinates are grid indices from the grid offset, increasing right and down. For larger tokens use the top-left occupied square. Use `/mgreach` on any token to see its current coordinates.

| Command | Result |
| --- | --- |
| `/mghelp`, `/mgstatus`, `/mgrefresh` | Examples, registry health and forced reread of open maps and CT links. |
| `/mgbarriers` | Show the export failure detail or up to six nearby groups of cached barrier flags, including open doors. |
| `/mgwatch probe`, `/mgwatch check` | Start and finish a one-map event test. |
| `/mgwatch on` or `off` | Generic image editing diagnostics. Leave off during play (default). |
| `/mgcover [melee or ranged] [ignoreallies]` | Reports cover, wall-clear lines, available ranged area samples and suggested bonuses. Use `/mgcover melee ignoreallies` to preview the feat for one check. |
| `/mgdebug on` or `off` | Extra actor, position and map details. Default off. |
| `/mgreach` | Size, coordinates, active profile, limits, cell counts, status and reaction count. |
| `/mgoverlay hover`, `off`, `selected`, `all` | Follow the hovered token, clear, follow selected allies or follow every enabled ally. |
| `/mgoverlay raw`, `geometric`, `active` | Inspect one representation for all allies. Pending geometry shows a temporary raw preview. Active requires current threats. |
| `/mgactive on` or `off` | Add or remove just the temporary mg.test registration. |
| `/mgdistance`, `/mglos`, `/mgloe`, `/mgspread` | Grid distance and native comparison when available, geometric visibility, direct effect, or spread around obstacles. |
| `/mgmovementdebug on` or `off` | Log observed transitions and potential reactions locally. Default off. |
| `/mgpath shortest`, `/mgpath safe` | Select the mover and link one target. Preview the cheapest adjacent stop. No coordinates needed. |
| `/mgpath shortest 9 4 30`, `/mgpath safe 9 4 30` | Preview the route to X 9, Y 4 for up to 30 units. Budget defaults to 300. Blue route and yellow destination. |
| `/mgreachable 30 [safe]` | Mark legal destination anchors in blue. |
| `/mgcombat 30 0 5 80 10` | Speed, minimum melee, maximum melee, ranged increment, increment count. Select the hostile mover. Prints twelve numbered results per ally with current walls or six odd-numbered estimates with saved walls. Zero maximum or zero ranged input skips that attack type. |
| `/mgshow 1 2` | Preview option 2 for target 1 in the last report. Rerun combat after map or token changes. |
| `/mgstats`, `/mgstats reset` | Session counters and cumulative CPU milliseconds, or reset. |

## Test a movement on a disposable map

Select one mover. Use one target arrow for a specific target or leave the mover unlinked to consider friendly targets. The test profiles use fixed values so results are repeatable across campaigns. They describe melee at up to 5 and exactly 10 feet, ranged at 30 × 5 and 100 × 10, and speed 30. They do not read the character's equipment.

| GM command | Result |
| --- | --- |
| `/mgprofiles` | Current position, valid profile IDs by target and evaluation time. |
| `/mgstep`, `/mgcharge`, `/mgpositions` | All legal steps, direct charges with failure reasons, or up to six attack stops per search mode. |
| `/mgflank`, `/mgflank 12 8` | Check flanking partners now or at a proposed anchor against one linked target. |
| `/mgstep 1`, `/mgcharge 2`, `/mgpositions 3` | Recalculate and preview one numbered route. Check the destination before moving. |
| `/mgroute 12 8` | Preview a normal route up to 60 units. |
| `/mgvalidate` | Recheck the preview, including cost and terrain confidence. |
| `/mgmove speed 100` | Request 100 ms between steps for subsequent GM test moves this session. Accepts whole milliseconds from 0 to 60000. Default 100. |
| `/mgmove speed 0` | Run every transition immediately, including its checks and reaction hooks. |
| `/mgmove pause`, `/mgmovestatus` | Begin a real test move, pause before the first step and inspect its state. |
| `/mgresume`, `/mgcancelmove` | Continue a GM pause, advance one pending clock step or cancel the active test. Reactions require their own reply. Completed steps remain in place. |
| `/mgmove` | **Move the selected token** along the staged route. The first transition can occur immediately. Later steps continue automatically unless a reaction or test pause intervenes. |

Run `/mgmove speed 100`, preview a route with `/mgroute X Y`, then run `/mgmove` and `/mgmovestatus`. The interval is a request. The inspected FGU rulesets provide no verified millisecond scheduler. Expect `instant (Timer.start unavailable)` on a standard host without this optional function. The token may appear to jump to the end, while each grid transition is still checked and committed separately. No manual resume is required for timing. Reactions can pause at any speed.

Only a numbered route preview or `/mgroute` prepares a test move. Replacing or clearing it, changing the map state or selecting a different mover prevents execution of the old preview. `/mgshow` is inspection only. Use `/mgmovementdebug on` for transition messages and `/mgstats reset` before comparing timings. Turn logging off afterwards. A paused move can be interrupted if its next square becomes occupied. Refresh after editing a door before resuming.

## If the map shows no reach

1. Run `/mgdebug on` and `/mgrefresh` and check the **Image export** line. On module maps, look for `module copy ok` and a plausible live segment count. A recognized grid and CT token count can coexist with unavailable walls. On a module map, compare a campaign-owned square-grid map. Send the status and export lines if the issue persists. No campaign files are needed.
2. Try a friendly PC with **Enable Reach**, **Default** and minimum **0**. Run `/mgreach` and `/mgoverlay selected`. Raw-only gold cells ignore walls. Cyan uses saved walls for geometric reach. Active mode needs current walls. A test registration alone cannot create reach.
3. Enable `/mgmovementdebug on` and move the token one square. Try `/mgreachable 30` or `/mgpath shortest` with a target arrow. Movement can go around a corner where direct reach fails. Amber previews use saved walls when present or just grid and occupants. Chat labels those estimates. These commands never execute movement.
4. Select a hostile CT token and run `/mgcombat 50 5 5 40 5`. Preview a listed option with `/mgshow 1 1` for melee or `/mgshow 1 3` for ranged. With saved walls only, the GM gets normal options 1, 3, 5, 7, 9 and 11. Safe options and reactions require live geometry. Without any readable walls, combat stays unavailable.
5. Without timer support, manual drag reach updates are immediate. Reach uses token-relative 2D widgets for zoom and pan. Selected reach requires FGU 5.1.20 and updates on selection events. Image-only previews can require another draw after camera changes. Force a reread with `/mgrefresh` after changing doors.

## Scope before deployment

GM controls and execution remain host-only. Owners receive private reach and Clear shot previews. Players can edit their owned PC settings. Movement uses complete square cells inside the resolved map boundary. Irregular maps, masks, lighting, invisibility, vertical combat, terrain inferred from artwork, squeezing, special movement, cover and reaction eligibility need GM judgement. The host uses a temporary private campaign record to export module images and removes it immediately. When only saved walls are available, door state may be stale. Save the campaign and run `/mgrefresh` to reread it. Check a known closed door with `/mgloe` and compare after opening it. Verify it against native movement on each map. Exact intermediate positions cannot be inferred from a single drag jump. See [known limitations](DESIGN.md) before use.

Run `lua5.1 tests/smoke.lua`, `lua5.1 tests/map_geometry_perf.lua`, `python3 tools/build.py build PF1-Map-Geometry-Manager` and `python3 tools/build.py verify PF1-Map-Geometry-Manager` from the repository root with Lua 5.1 on PATH.
