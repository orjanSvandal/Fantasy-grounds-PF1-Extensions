PF1 Spell Targeting 1.34.0

Open Area Targets on a PFRPG or 3.5E Cast. Creatures selects eligible
targets. Saving throws independently selects Normal, Enemies only,
Allies only or None. Neutral and unknown factions match neither selective
mode. The caster counts as their own ally. Spell resistance still applies.

Teleport needs Geo teleport API v2 and a square grid. First target self
selects the caster automatically. Otherwise click any eligible creature.
Targeting range measures live creature distance. Blank follows Placement
range. Placement always uses the original caster and each landing footprint.

Group Teleport translates the selection together. Individual Teleport
alternates a creature and a destination. Blue cells are completed choices.
Undo reopens a destination, then removes the pending target. Cast between
pairs to finish early. Creature Swap pairs the two selections by order.
A resisted partner cancels that pair. Invalid swaps stop before submission.

Direction & Distance starts from the current individual or group caster.
North is 0 degrees, east 90, south 180 and west 270. Cancel returns to
the map. Cancelling the preview does not cast. After Cast, the host waits
for native checks before sending one request to Geo.

Power Words currently needs an update to resolve ONCAST on exempt targets.
See the extension README and API.md in the repository for integration limits.

Map targeting follows the local UI scale. For alignment troubleshooting
use /pf1atscale on, click the caster centre away from the map centre and
compare clickUI with sourceUI in /console. Use /pf1atscale off to stop.

With Wall Draw 1.9.0, players can preview walls from owned PFRPG and 3.5E Cast actions. Reset or cancel locally. Confirm sends the route to the host. Native Cast waits for creation and optional GM approval.
