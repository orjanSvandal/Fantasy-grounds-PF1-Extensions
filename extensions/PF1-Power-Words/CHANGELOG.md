# Power Words changelog

## 2.3.0

- Integrated optional [Spell Targeting 1.31.0 save filters](API.md#selective-saving-throws) with host-side ONCAST resolution. Exempt targets wait for applicable attacks and spell resistance and receive no save verdict.
- Preserved native phase markers, per-target ROLLVAR sharing and preview completion. Completed targets retain only a bounded duplicate check.
- Added mixed-target Lua simulations covering GM and player dispatch, asynchronous checks, linked actions and reaction pauses.

## 2.2.1

- **HOTFIX:** Defer lookup of the ordered iterator fallback until use, avoiding nil PF1StatCompat during Fantasy Grounds script initialization. No intended effect or Cast behavior changes. Live Unity verification pending.

## 2.2.0

- Added optional State v1 event and reaction IDs to both expression evaluators and the host `powerwords_state` condition. Live API v1 calls remain compatible.
- Added historical health, status, effect row, named condition and action inputs. Proposed and committed values stay separate. Uncaptured inputs fail evaluation.
- Documented [damage percentages and the Auto Damage transition](API.md#damage-percentages) using existing arithmetic. Saved links are unchanged.
- Added restricted Lua startup and nested reaction tests, with an ordered iterator fallback when Fantasy Grounds omits `ipairs`.

## 2.1.0

- Added [PF1StatEffects API v1](API.md) for read-only statistic, number and condition queries on hosts and clients. Calls accept custom actor names, reject dice and distinguish false comparisons from errors.
- Added BAB, RANKS:skill and CL:class to the shared resolver for queries, APPLYIF, STATDUR and effect formulas.
- Added Lua 5.1 regression tests for PC and NPC queries and host effect application.

## 2.0.5

Imported the existing package into the source repository with its original version and contents.
