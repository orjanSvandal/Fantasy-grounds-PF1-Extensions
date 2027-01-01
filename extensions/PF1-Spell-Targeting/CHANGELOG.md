# Spell Targeting changelog

## 1.34.0

- Provide a detached square-grid query for cone and line targets using the same shape tests as native area placement.

## 1.33.0

Active native area previews can carry a shared execution identifier and release an optional hold on cancellation. Preview dispatch resumes at most once.

## 1.32.0

- Support player wall previews, host validation and deferred native Cast after Wall Draw confirms creation.

## 1.31.4

- Start Area Targets from a zero-width left anchor in the Cast editor. Apply the same correction to the map height and spacing fields.

## 1.31.3

- Share a single Cast editor row with optional Combat Rewind controls. Area Targets always starts the row.

## 1.31.2

- Stack map status and targeting fields above the action buttons. Flow visible height and spacing fields together on both map surfaces.

## 1.31.1

- Convert image zoom to local UI units once for mouse picking, area cells, caster corners, target and range rings, and teleport previews. Keep native zoom unchanged when panning.
- Add opt-in local click diagnostics with `/pf1atscale on` and `/pf1atscale off`. Document the live alignment checks.
- Exercise the map controller and renderer across five simulated UI scales, different zooms and viewport centres, including live changes to the simulated scale.

## 1.31.0

- Alternate Individual Teleport creature and destination clicks with early Cast, Undo, progress, destination summaries and persistent footprints.
- Retain First target self and retire the conflicting teleport caster exclusion. Separate targeting range from caster-relative placement across map, compass, group and swap.
- Add per-action saving throw filters and public eligibility API v1. Skip only exempt save rolls and keep independent attack and SR checks.
- Validate surviving swap pairs together, check mounted footprint risks and bound Geo alternatives. Track automatic failure and attack follow-ups and invalidate stale previews.
- Add native-script and simulated regression coverage, integration limits and a prioritized tabletop checklist.

## 1.30.0

- Renamed Map Location to Group Teleport and Swap to Creature Swap while retaining saved configurations.
- Added Individual Teleport with ordered placement, named progress, persistent footprints, Back and per-creature compass input.
- Required Geo teleport API v2 and aligned the compass with clockwise bearings from north.
- Enabled Creature Swap execution. All three modes submit one host-side batch of explicit cells after native resolution. Resistance removes only the affected creature or its original swap pair.
- Added player-initiated mixed-group casts and private outcomes. Expanded tests and manual host/client verification steps.

## 1.29.0

- Added optional Geo Teleport to native PFRPG and 3.5E Cast settings. Self and ordered Targets share Map Location placement and a Direction & Distance window.
- Projected complete footprints and retained each destination through native save and spell resistance results. Submit one surviving group to Geo and handle delayed GM review.
- Added ordered Swap pair selection and review. Swap execution is blocked because Geo 0.4.0 lacks individual destinations.
- Added Lua simulations and a manual Fantasy Grounds checklist in the README.

## 1.28.0

Imported the existing package into the source repository with its original version and contents.
