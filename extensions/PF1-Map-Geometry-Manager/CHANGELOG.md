# Map & Geometry Manager changelog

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
