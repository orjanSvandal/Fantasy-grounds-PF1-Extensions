# Native window layout review

The ten extensions were checked against the private CoreRPG release 8, 3.5E release 19, PFRPG release 1.1 and 5E release 11 references. PFRPG imports the 3.5E sheet and editor classes. The 5E review covers the shared image surfaces and Cast hit area only. No launcher restrictions, dependencies or load orders changed. No live Fantasy Grounds Unity build was available.

## Corrections after live feedback

The reported off-window groups shared a geometry error. A relative horizontal chain used a control spanning the whole row as its starting point. That allowed the first item to start at the far side. The previous arithmetic checks incorrectly assumed that the cursor began at the near boundary regardless of the anchor width. CoreRPG list anchors have zero width, so the two edges of each starting point coincide.

- **Cast** uses one zero-width `pf1_cast_tools` point below Name. Area Targets advances right first. Rewind follows or starts at that same left origin alone. A separate control measures the available span. Below 402 logical units with both providers present, Rewind starts a second line and the column reservation grows from 23 to 50. The Rewind group itself needs 259 units.
- **Weapons** retains its full-width vertical reservation. Separate zero-width points at the left and right feed PA then DA to the right, and Full Attack then Settings to the left. Visibility and size changes recalculate whether the right group needs a second line. With all controls visible the single line needs 277 units. The right group needs 159 units. Resources uses the same vertical chain independently.
- **Map targeting** had the same full-width starting point for relative height and spacing fields. Its origin now has zero width at the left of the status panel. The attack buttons, Clear shot, tracker and toolbar either follow the intended preceding field or use native edge anchors. Their working layouts are unchanged.

### Full Attack display

The old routine row already declared native delete, edit and sword icons. Its name and grid used fixed insets independent of those controls. The sword followed the edit control at the far right. The row now uses the weapon list margins, native underlined name and left-side sword after the name. Edit stays at the right edge. The bonus grid reads both current cursors, including the space normally used for damage. Each signed value uses an unbound read-only number and the grid wraps in 36-unit columns.

For a simulated unlocked row 460 units wide, the native template dimensions put Delete at 2–22, Name at 29–159, the sword at 166–186, bonuses at 193–431 and Edit at 438–458. Twelve bonuses use two rows at that width, six rows at 300 and one at 720. These are modelled bounds. Rendered text, icon appearance and automatic list height still need live confirmation.

The compact builder adds a 64-unit column before Linked Weapon. Read-only **Attack #** labels are derived from the builder's ordered components on list and order changes. Repeated rolls and Haste do not create numbers or saved properties. The legacy advanced editor is unchanged.

## Findings by window

| Native window | Conflict or constraint | Placement after review |
|---|---|---|
| Actions detail, `char_actions_details` | Resources and PA occupied the same left edge. Adding DA or a longer heading also left little space for right-side commands. | Auto Damage and Resource Manager each insert a row before `weaponlist` on the relative bottom of `header_weapon`. Both apply the same current top anchor to the list. PA and DA flow from the left, Full Attack and Settings from the right. Routines advance the weapon list bottom and spell classes consume its current position. |
| Weapon editor, `char_weapon_editor_main` | Separate editor commands and three Geo rows displaced the native attack fields. | Attack Check and Action Links stack to the right of `attacks`. The native Stat, Bonus, Per Atk Bonus and Crit row stays intact. Clear shot and Max. (ft) share one row before Attack. Resources joins the same chain last. The multiplier follows the list. |
| Cast editor, `power_action_editor_cast` | Separate setup rows consumed space. Fixed offsets had previously put the modifier at risk. | Attack Check and Action Links stack after `atkmod`. Area Targets and Activate Rewind share one row before Attack. Resources retains its own native column row. |
| Damage editor, `power_action_editor_damage` | Action Links claimed a fixed corner that could cover a wider native field. | Action Links and Resources both stack before the damage header. |
| Heal and Effect editors, `power_action_editor_heal`, `power_action_editor_effect` | Resource links can disappear for non-PC records. | Keep the native relative column before the Heal and Label headers. |
| Combat tab, `charsheet_combat` | Three attack-frame offsets assumed a fixed base bonus field and extended past the estimated minimum frame width. Reactions assumed a fixed save frame origin. | Reach, Profile and Mount follow the right edge of Base Attack Bonus in sequence. Reach and Mount are each six units narrower. Reactions follows the top of the Fortitude label. |
| NPC record, `npc` | A right-corner Mount button shared the centered type selector's footer. | Mount consumes its own relative row on the tabbed record's bottom anchor, aligned with the controls area. |
| Host tracker, `combattracker_host` and `sub_ct_controls_host` | The old fallback used parent coordinates. Next Actor is in the child window. | Rewind uses the child’s left stack between Next Actor and Menu, ahead of the center area. No parent overlay or runtime button-name lookup remains. |
| Host tracker entry, `ct_entry` | Extra right-side tools reduce name space. | Keep Minion Configure on the existing relative right stack before initiative. |
| Image toolbar, `imagewindow_toolbar` | Refresh, Area Targets, Draw Wall and Manage Walls share toolbar space with native tools. | Keep CoreRPG's right-stacking action template, including the GM visibility rules. |
| Map and panel, `imagewindow`, `imagepanelwindow` | Independent footer offsets and scripted label positions assumed which height fields were visible. | Reset and previous targets stack after Cancel. Status, field row and height summary follow vertically. Visible height and spacing controls advance the same horizontal anchor. Wall Draw and Spell Targeting input surfaces continue to match the image edges. |
| Cast, `power_action_cast` | The manual input layer must match the native click target. | Keep all four edges bound to the Cast button, including in 5E. |
| `char_weapon`, `manualroll_entry`, `power_action_mini` | Script-only hooks from Geo, Skill Checks and Spell Targeting. | No added controls to position. |
| Options, `options`, `options_button`, `options_group` and option entries | Auto Damage, Combat Rewind, Geo, Minion and Skill Checks register settings or a launcher. | CoreRPG owns list placement. No extension-specific positioning. |

## Compact editor rows

Skill Checks and Auto Damage each own a native `button_text_sm` on the same right-edge chain. Different native insertion points determine the order. Skill Checks inserts before `header_clc` or `attackstat`, Auto Damage before `header_save` or `header_damage`. Resource Manager inserts its weapon button before the native list_iedit, following header_damage. The combined row ends at 424 logical pixels. The 480-pixel editor minimum leaves 430 for content after native insets. No button references an optional provider.

Spell Targeting and Combat Rewind declare the same disabled `pf1_cast_tools` anchor with a named join. It reserves one line by default and grows when needed. Area Targets joins its left edge before the Attack header in XML order. Activate Rewind joins that edge after the header in XML order, with its own checkbox and setup button attached. Without Area Targets, the label starts at the row origin. Install both updated packages together if using both features.

Geo's Increments control is retired. `MGRanged.limit` still reads positive `mg_range_steps` values to cap existing weapon previews. Automatic selection and the 110-foot ceiling still apply as before. The distance field measures from the proposed firing position to the target. It uses a native numeric control over the original string field. Double-click clears the additional limit. Existing blanks and zero remain distinct.

## Releases

| Extension | Version | Layout changes |
|---|---|---|
| Auto Damage | 1.8.6 | Weapons anchors, saved routines and builder numbering |
| Resource Manager | 1.0.1 | Weapons resource row and list anchor |
| Skill Checks | 1.6.4 | Framed Attack Check on both native attack rows |
| Combat Rewind | 1.6.3 | Cast origin and narrow layout |
| Map & Geometry Manager | 0.10.5 | Single Clear shot row with numeric distance and legacy preview support |
| Trigger & Reaction Manager | 0.1.17 | Reactions button |
| Spell Targeting | 1.31.4 | Cast and map field origins |

Minion Combat Manager and Wall Draw already use native stacks or image-bound overlays. Power Words has no native window controls. All three remain unchanged. Install only one copy of each extension. Update both Weapons providers together when using both.

## Fixed geometry and limits

- Spell Targeting keeps camera-relative confirmation coordinates to follow a map point, stay in the viewport and avoid the volume preview. The automatic target command follows confirmation. Preview graphics, token markers and range indicators use map or token coordinates because they must line up with world positions.
- The hidden keyboard input keeps a one-unit footprint at the capture origin for focus. Cancel keeps a small inset from the image bottom left as the footer origin. Fixed button sizes, gaps and local alignment insets preserve hit areas and native row spacing. No independent fixed window slots remain for shared commands.
- Native horizontal stacks do not guarantee wrapping. The attack and save frames have bounded space. Extra tools can crowd them, tracker names or the toolbar. The full map command row uses 408 logical units before outer margins. Very narrow maps, long translations and multiline status text can still clip. A third party that replaces list anchors, uses absolute overlays or intercepts the same input can bypass these arrangements.

## Evidence and live checklist

Run `python3 tests/native_layout.py /path/to/private/rulesets` with a directory containing the four extracted rulesets. The test checks named anchor targets and insertion points, duplicate controls across per-window provider subsets and orders (433 PFRPG, 432 3.5E, 13 applicable 5E), and selected layout arithmetic. It exercises a synthetic Weapons row, visibility combinations, widths and scaling. These are XML and geometry checks, not an engine merge or rendering test.

Run `lua5.1 tests/native_resize.lua` for actual resize callbacks with simulated controls and `lua5.1 extensions/PF1-Auto-Damage/tests/builder_ui.lua` for component numbering and bonus refresh.

The release check passed 52 Lua regression invocations including both Resource Manager rulesets, native-script simulations and map projection at 75–200% scale. XML and Lua validation, builds and archive verification passed for all targets. The only changed custom classes are the saved routine entry, its bonus cell and the compact builder and component row.

1. Record the FGU build, ruleset revisions, theme, scale and extension versions. In PFRPG and 3.5E test each changed extension alone, then together on GM and owning client. Use the supported providers for optional integrations. Reopen windows at minimum, default and expanded widths and repeat at 75%, 100%, 125%, 150% and 200%.
2. Test each Weapons provider alone and both together. Toggle PA and DA, switch characters, and add or remove weapons, routines and spells. Verify the heading, list order, scrolling, drag targets and focus. Try 1, 4, 12 and 40 bonuses, check the first spell below the last routine, toggle the lock and test edit, delete, sword click and drop. Move, add and delete rows past Attack #10 and reopen with Haste enabled. Try an extra relative control before the weapon list and each shared editor header.
3. Check the two framed attack commands alone and together. Confirm Area Targets precedes Activate Rewind and the checkbox and setup stay aligned with either provider absent. Check the Geo defaults, change the distance, clear it and reopen a previously configured weapon. Exercise all five editors with PC and NPC records, long labels, changing weapon types and multiple damage clauses. Check hidden rows, scroll reachability and clicks. Check Reach, Profile, both Mount buttons and Reactions, including NPC identification changes.
4. Check tracker controls, icon fit, active turns, long names, Minion entries on PFRPG and host-only visibility. Confirm the GM can open Rewind without activating adjacent buttons.
5. On windowed and panel maps, toggle toolbars, zoom and pan. Switch between wall elevation, target spacing and teleport stages, including hidden start or end fields. Check confirmation, automatic targeting, keyboard focus and cancellation. Repeat applicable map and Cast checks on 5E before claiming live compatibility.
