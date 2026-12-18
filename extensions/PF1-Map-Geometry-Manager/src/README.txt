PF1 Map & Geometry Manager 0.2.6
PFRPG and 3.5E tabletop test build

Load on a disposable campaign. Open a square-grid combat map with linked CT tokens.
Host commands start with /mghelp, /mgstatus and /mgoverlay hover.
On a PC's Combat tab click Reach to edit profiles. Click Profile to switch.
Hover a friendly ranged weapon on Actions. Dark teal, turquoise and pale mint
mean no cover, partial cover and cover. Total cover stays blank.
GM sees the viewport. Owners see visible CT token squares only. Live walls required.
GM computes cover automatically. Actions previews stop at 110 feet for everyone.
Map range increments in the weapon editor defaults to 0 for automatic range.
/mgwatch doors checks when the GM moves the pointer off a known switch.
If a door looks stale, hover again after two seconds or run /mgrefresh.
Use /mgrefresh after wall or grid edits. /mgwatch off disables door checks.
For diagnostics use /mgwatch probe, toggle one door, then /mgwatch check.
These commands read the test map twice in total. /mgwatch off cancels the test.
Movement AoO uses the same threatened cells up to max reach above and below.
Use /mgmovementdebug on for general reactions and Movement AoO separately.
The reaction consumer must subscribe before each step to pause a move.
Select an attacker and target one CT token. Try /mgcover and /mgcover ranged.
Hover a token for mint uncovered and blue-violet covered attacks. Total cover is blank.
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
