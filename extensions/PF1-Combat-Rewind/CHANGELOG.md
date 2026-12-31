# Combat Rewind changelog

## 1.7.0

Adds optional host snapshot participants with checkpoint validation, busy checks and recovery on failed application.

## 1.6.3

- Start Activate Rewind at the left edge without Area Targets and wrap it below Area Targets when the two groups do not fit.

## 1.6.2

- Rename the Cast toggle to Activate Rewind and share one row with Area Targets when available. Keep the checkbox and Rewind Setup together.

## 1.6.1

- Place Rewind in the host tracker control row between Next Actor and Menu so neighboring controls move with it.

## 1.6.0

- Add [host lifecycle v1](API.md#host-lifecycle-v1) for opening, cancellation, commit, completion and failure. Include offer and checkpoint identities. Preserve snapshot contents and existing safety checks.
- Treat closing the approval window as declining that request. Reopen Rewind to review remaining requests.
- Test terminal events, listener failures and restored turn identity with Lua 5.1. Live UI and consumer integration verification remain pending.

## 1.5.0

- Check pending reactions, movement, action contexts, decisions and native work again at approval. Require GM review where operations can be invisible to the host.
- Restore Trigger Manager usage, AoO capacity, CT space and reach, active profiles and supported mounted movement. Guard changed wall proxies and unsafe mounted states.
- Rebase deleted health values using State v1. Retain the synchronous restoration flag and native replay boundaries.
- Support restricted Lua array iteration. Add [integration tests](tests/rewind.lua), [API notes](API.md) and a [compatibility and tabletop checklist](COMPATIBILITY.md). Live Unity testing remains pending.

## 1.4.2

Expose the existing restoration flag to optional host observers through PF1CombatRewind.isRestoring().

## 1.4.1

Imported the existing package into the source repository with its original version and contents.
