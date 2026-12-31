PF1 Map & Geometry Manager 0.12.5
Single images and tiled maps use transformed bounds. After layer edits
use /mgrefresh and /mgstatus. A zero-origin estimate may clip shifted maps.
Gaps between image tiles can be inside the combined rectangle.
Selected reach requires FGU 5.1.20. Use /mgoverlay selected as GM.
Square-grid tabletop test build for PFRPG and 3.5E.
Experimental CoreRPG and 5E modes use CT-linked tokens on bounded square images.

CoreRPG and 5E
GM commands include /mghelp, /mgrefresh, /mgreach 10, /mgreach reset,
 /mgcover, /mgroute X Y 30, /mgvalidate and /mgmove. Use map units.
Refresh Map Geometry after door, wall or image layer edits. Teleport is host-only here.
CoreRPG shows geometric samples. 5E offers optional Automatic Cover and
Automatic Flanking, both off by default. Native 5E handles range and effects.
Registered reach exits do not spend reactions. Check visibility and eligibility.

PFRPG and 3.5E features

Optional Trigger & Reaction Manager State v1
Use State / Before / Any position for guided steps. After observations include
position, elevation, mounted roles and reach. Power Words State supports FIELD.
Keep ordinary AoOs on their existing movement rules.

Mounted combat
Open Mount on the PC Combat tab or individual NPC sheet from the tracker.
Select one map token, click Select Mount, overlap both tokens and toggle on.
The GM selects mounts outside player ownership. Toggle off to dismount.
Optional Initiative Nanny supports SHARETURN. Otherwise initiative matches
and turns remain separate. The rider shares the native CT space and centre.
Dismount before disabling Geo to restore independent space.

GM campaign options under Map & Geometry Manager
Automatic Cover, Automatic Flanking, Automatic Range Penalties and Automatic
Firearm Touch Attacks default to All. Filter by attacker faction.
PF1 range costs 2 per extra increment or 1 with Far Shot. Early firearms use
Touch AC for one increment and advanced firearms for five. Check range warnings.
Leave range penalties off for controllers that already include them.
In PFRPG the same option enables Point-Blank Shot within 30 feet for ranged
weapon attacks and direct targeted damage. Auto Damage 1.9.0 passes
the opening roll and eligible weapon clauses for linked damage. Melee, flanks and AoOs use occupied layers.
Shots can clear other creatures vertically. Walls remain infinitely tall.
Ranged attacks estimate exposed area across the whole target. Reach uses corner rays.
Both use native partial and regular cover. Total cover warns the GM.
Flanke +2 applies to eligible melee rolls. Avoid duplicate numeric bonuses from other controllers.
On timerless clients /mgattackresume releases one unanswered attack without automation.

Load on a disposable campaign. Open a square-grid combat map with linked CT tokens.
GM teleport test: select CT tokens, then /mgteleport list.
Preview /mgteleport check 1 xy 12 8 or /mgteleport calc 1 dir 30 90.
Teleport bearings changed in 0.5.0. North 0, east 90, south 180, west 270.
For two selected tokens try /mgteleport check 1 each 12 8 4 15 in list order.
Replace check or calc with go to execute. Valid requests move immediately.
Conflicts require GM review. Only Force ignores walls and occupied squares.
Host commands start with /mghelp, /mgstatus and /mgoverlay hover.
On a PC's Combat tab click Reach to edit profiles. Click Profile to switch.
Enable Clear shot per ranged weapon (default off). Max. (ft) starts at 30.
Double-click to clear the distance cap. Zero remains a distinct limit.
Target one creature and hover Actions for nearest uncovered firing positions.
GM sees tied destinations within one normal move. Routes may provoke.
Players hover their own PC for private reach colors on a map open on the GM.
PFRPG and 3.5E owners see green Clear shot positions and purple route cells.
Hidden obstacles can affect both previews. Leave and re-hover after changes.
Actions previews stop at 110 feet. Saved increment overrides still apply.
Use Refresh Map Geometry on the GM map toolbar for one map.
Use /mgcoverdebug on, 1-16 or off for adjacent melee rays.
Run /mgrefresh after door, wall or grid changes. Replan routes after edits.
Movement AoO uses the same threatened cells up to max reach above and below.
Use /mgmovementdebug on for general reactions and Movement AoO separately.
The reaction consumer must subscribe before each step to pause a move.
Select an attacker and target one CT token. Try /mgcover and /mgcover ranged.
Hover a token for mint uncovered, sky blue partial and blue-violet regular cover. Total cover is blank.
Only uncovered cells count as threats. /mgoverlay off restores native hover.
Long reach updates one second after manual movement on hosts with timers.
Timerless hosts and short reach on a single square update immediately.
Enable Ignore soft cover from allies only for characters with that exception.
For 10 to 20 feet choose Static, Value 20, Minimum 10. Default ignores Value.
Mint reach uses a current export. Cyan uses saved walls. Gold is raw reach.
Select a hostile CT token and try /mgcombat 50 5 5 40 5, then /mgshow 1 1.
Saved walls may be stale and only support estimated, odd-numbered options.
GM previews: /mgprofiles, /mgstep, /mgcharge, /mgpositions, /mgflank.
Try /mgroute 12 8 and /mgvalidate. Only /mgmove or a host API call starts a move.
Request 100 ms between steps with /mgmove speed 100. Use /mgmove speed 0 for instant moves.
FGU has no verified native step timer in the inspected rulesets. Without Timer.start,
steps run immediately with normal checks and reactions. Check /mgmovestatus.
Select a nearby token. Run /mgrefresh then /mgbarriers after changing a door.
If walls are unavailable, record the layer ID and field shown by /mgbarriers.
Use /mgmove pause then /mgmovestatus and /mgresume or /mgcancelmove.
Movement changes real token positions. Test on a disposable map.
See extensions/PF1-Map-Geometry-Manager in the repository for the API and test plan.
