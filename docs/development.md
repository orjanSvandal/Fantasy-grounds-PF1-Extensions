# Development and releases

Use Python 3.10 or newer and a Lua 5.1 compiler. On Debian, Ubuntu and Codex Cloud, install the `lua5.1` package or point `PF1_LUAC` at an extracted `luac5.1`. On Windows, install Python and a Lua 5.1 distribution with `luac.exe`. Open PowerShell in the checkout and run `py -3 tools/build.py build all --luac 'C:\path\to\luac.exe'`. A compiler on PATH can be named `luac5.1` or `luac`. The script checks its Lua version. There are no Python package dependencies. This cloud workspace has Lua 5.1 under `/workspace/.pf1-tools/bin`. Add that path to PATH in the cloud shell or pass the compiler path with `--luac`.

From the repository root:

```sh
lua5.1 tests/smoke.lua
lua5.1 tests/map_geometry_perf.lua
python3 tools/build.py validate all
python3 tools/build.py build extensions
python3 tools/build.py build PF1-Skill-Checks
python3 tools/build.py build PF1-Wall-Art
python3 tools/build.py verify all
```

Use `build all` to build every target, or `--out` to select another output directory. `verify` expects packages built for the selected targets in that directory. Only package `src/` members enter each ZIP, with `extension.xml` or `definition.xml` at the root. The build checks XML well-formedness, local includes and script paths, external and embedded Lua syntax, manifest and documentation versions, startup announcements, ZIP integrity, and exact member names and contents. The smoke suite also loads named extension scripts before exposing runtime globals and checks that PF1 launcher titles match startup announcements. The historical Power Words README exception applies only to the 2.0.5 import.

To reproduce verification of the initial migration, run this from the import revision with commit `788df570417bee808b190589bf8fcd05480ea896` in the checkout's Git history:

```sh
python3 tools/build.py build all --compare-ref 788df570417bee808b190589bf8fcd05480ea896
```

The seven original archives are available at that revision. Their archive compression and timestamps can differ from rebuilt files. Member paths and uncompressed bytes must match.

## Native ruleset references

Keep supplied CoreRPG, 3.5E and PFRPG reference material in a sibling directory outside the checkout, for example `../fg-rulesets/{CoreRPG,3.5E,PFRPG}/`. Record the applicable Fantasy Grounds build and ruleset revisions locally. The build requires none of these files. The ignored root `.fg-references/` is also available for temporary local copies. Never commit or bundle ruleset references unless redistribution is explicitly permitted.

## Releases

CI validates and builds every package on pull requests and pushes to `main`, and retains a downloadable artifact. Release preparation is a separate, manually dispatched workflow:

1. Update the selected package's manifest, README, startup announcement and changelog as applicable. Leave unrelated package versions alone.
2. From the **Release package** workflow on `main`, choose one package and run it. The workflow builds, verifies, and attaches one ready-to-install file to a draft GitHub Release. Extension tags take the form `PF1-Skill-Checks-v1.4.10`. Wall Art retains its unversioned module filename and uses a commit-qualified release tag.
3. Review the draft and release notes, confirm redistribution terms, then publish it in GitHub. Existing tags and releases are rejected so assets cannot silently replace an earlier release.

Runtime behavior requires a Fantasy Grounds Unity session. Record the selected ruleset versions, enabled extensions, whether the test used a host or client, and what the check actually exercised. See the [integration overview](integration.md) for a smoke-test checklist.
