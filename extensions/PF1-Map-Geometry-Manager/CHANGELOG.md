# Map & Geometry Manager changelog

## 0.1.4

- Cache wall exports across focus, token moves, generic image updates and elapsed time. Use /mgrefresh after edits. Optional /mgwatch on follows generic image updates during editing.
- Evaluate PF1 melee and ranged cover from eligible corners. Show only uncovered threats, preserve ordinary attacks with cover, and report cover in /mgcombat, /mgcover and the host API.
- Separate hard cover from allied and other soft cover. Add an opt-in character setting for feats that ignore allies and update nearby screens when creatures move.

## 0.1.3

- Export a private temporary copy of module image records on the host. Guard the temporary name and check cleanup after success or failure.
- Show cyan geometric reach and estimate sight, effect, spread and normal combat options from matching saved walls if current geometry cannot be read.
- Keep estimates separate from live queries, safe routes and reaction checks. Invalidate previews when the saved walls change.

## 0.1.2

- Give the Reach editor its own high-contrast palette, make unused values explicit and warn when minimum exceeds maximum.
- Try CoreRPG path and node export forms with per-stage diagnostics. Keep unverified movement previews separate from live queries, reactions and safe routes.
- Recalculate on movement when timers are missing. Show raw reach when live walls are unavailable.
- Resolve native target links in either direction, accept two-token measurements and preview adjacent routes with /mgpath shortest.

## 0.1.1

- Show **PF1 Map & Geometry Manager** in the Fantasy Grounds extension picker.
- Defer math lookups until the grid functions run so MGGrid can initialize before Lua libraries are available.

## 0.1.0

- Initial standalone PFRPG and 3.5E candidate for tabletop validation.
- Add host registry, square-grid geometry, sheet profiles, debounced reach, movement subscriptions and reaction lookup.
- Add movement and combat searches, private host previews, diagnostics and test commands.
