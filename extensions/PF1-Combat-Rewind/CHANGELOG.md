# Combat Rewind changelog

## 1.5.0

- Check pending reactions, movement, action contexts, decisions and native work again at approval. Require GM review where operations can be invisible to the host.
- Restore Trigger Manager usage, AoO capacity, CT space and reach, active profiles and supported mounted movement. Guard changed wall proxies and unsafe mounted states.
- Rebase deleted health values using State v1. Retain the synchronous restoration flag and native replay boundaries.
- Support restricted Lua array iteration. Add [integration tests](tests/rewind.lua), [API notes](API.md) and a [compatibility and tabletop checklist](COMPATIBILITY.md). Live Unity testing remains pending.

## 1.4.2

Expose the existing restoration flag to optional host observers through PF1CombatRewind.isRestoring().

## 1.4.1

Imported the existing package into the source repository with its original version and contents.
