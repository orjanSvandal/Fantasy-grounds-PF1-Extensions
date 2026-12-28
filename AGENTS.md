# Fantasy Grounds Unity development

- Treat Pathfinder 1st Edition (`PFRPG`) and D&D 3.5E (`3.5E`) as the primary rulesets. Preserve existing functionality, saved campaigns, and backward compatibility in both.
- Use the files in each package's `src/` directory as the source of truth. Keep extensions independently installable, buildable, and versioned. Preserve independent operation wherever practical and guard optional integrations when their provider is absent.
- Use documented public APIs for cross-extension communication. Keep APIs backward compatible and document their inputs, outputs, lifetime, and host/client behavior. Reuse shared functionality where practical without creating unnecessary runtime dependencies.
- Inspect native ruleset implementations before modifying or overriding native Fantasy Grounds functionality. Check callback signatures, load order, saved fields, and ownership. Use CoreRPG functionality wherever practical to improve cross-ruleset compatibility.
- Use 5E as an additional compatibility reference, particularly for Spell Targeting and Wall Draw. Distinguish verified ruleset compatibility from experimental compatibility. Record the ruleset and Fantasy Grounds versions tested, limitations, and unverified assumptions.
- Preserve Fantasy Grounds UI conventions and native action flows wherever practical. Prioritize performance in large encounters and frequent roll, targeting, token, and database callbacks.
- Increment only the affected extension's version for a release. Keep the manifest, current-version documentation, packaged readme where applicable, latest changelog entry, and startup chat announcement consistent. Maintain a changelog per package.
- Validate Lua and XML after changes and run relevant automated regression tests. When touching native hooks, test both primary rulesets, affected extension combinations, and host/client paths in Fantasy Grounds Unity where available. Distinguish simulated checks, package validation, and actual Fantasy Grounds runtime tests in reports.
- Build and verify ready-to-install packages for affected components after completed development tasks. Keep generated packages in `dist/` and out of Git. Preserve asset notices and review redistribution terms.
- See [development](docs/development.md), [integration](docs/integration.md), and [licensing](docs/licensing.md) for repository-specific guidance.

## Native ruleset references in Codex Cloud

The cloud environment's startup instructions prepare read-only copies of CoreRPG, 3.5E, PFRPG, and 5E under `/tmp/fg-native-rulesets/current/`, one subdirectory per ruleset. Start with each ruleset's `base.xml` to locate its scripts and includes. The references are regenerated from the separately selected private checkout at `/workspace/Fantasy-Grounds-Reference` when needed. On other machines, use an equivalent private directory outside this repository.

Never commit native ruleset files, extracted copies, or authentication credentials to the public repository. Keep native reference files out of extension builds and public releases. The references are for inspection during development, and any runtime compatibility claim still requires appropriate testing.

## UI Layout and Extension Compatibility

- Prefer native Fantasy Grounds UI templates, relative anchoring, anchor chains and dynamic layouts over absolute coordinates.
- When adding controls to existing native windows, reuse the native layout and stacking mechanisms wherever possible, including `relation="relative"` and `relation="current"` where appropriate.
- Avoid independent controls competing for the same fixed position, particularly in shared headers, toolbars, character sheets, Combat Tracker entries and action editors.
- Inspect the native ruleset and other repository extensions that modify the same window before introducing new controls.
- Ensure controls accommodate resizing, UI scaling, visibility changes, variable content and additional controls introduced by other extensions.
- Fixed coordinates are acceptable in self-contained custom dialogs where dynamic layout provides no meaningful benefit.
- Avoid unnecessary replacement of native window classes, controls and anchoring definitions.
- Test affected extension combinations and different window sizes and UI scaling settings. Document remaining layout compatibility limitations.
- Apply these principles to new UI development and when modifying existing UI. Do not perform unrelated large-scale UI refactoring solely to replace fixed coordinates.
