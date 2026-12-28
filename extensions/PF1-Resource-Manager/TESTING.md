# Verification

From `extensions/PF1-Resource-Manager` with Lua 5.1:

```sh
for ruleset in PFRPG 3.5E; do
  lua5.1 tests/run.lua "$ruleset"
  PF1_NATIVE=/tmp/fg-native-rulesets/current lua5.1 tests/run.lua "$ruleset"
done
```

Omit the second command without the private reference tree. The optional run loads selected CoreRPG and 3.5E scripts, including the actual action dispatcher, cast flow, native ability functions, AoO handler and turn-end reset. Both modes simulate the FG database, JSON round trips, timers, clients, modifiers and dice. PFRPG uses the inherited 3.5E paths with the ruleset flag set. The tests do not start Unity. Use the root build and verify commands in README.md for packaging.

## Manual Unity checklist

Use disposable campaigns in **both** PFRPG and 3.5E. Record Unity build, ruleset versions, extensions, host and client roles, expected and observed balances and console errors. Start with only Resource Manager. Repeat with the repository extensions enabled together. Do not use production campaigns for rewind or disconnect tests.

- [ ] Open Actions on a PC and an NPC. Verify the PC button and absence of NPC tracking UI. Check narrow sheet sizing, editor overlap, list scrolling, checkboxes, themes and close/reopen.
- [ ] As GM and owner create, edit, rename and delete resources. Try one and two Combat Focus boxes. Spend to zero, try overspending, reset, increase, decrease and set current. Test a negative minimum.
- [ ] With Intelligence 18 use 3 + intmod. Expect 7. Lower to 14 and see 5. Raise before spending and see 7. Lower, spend one and raise again. Expect 4. Check class, CL, skill specialty and another resource by ID. Invalid expressions and deleted references block execution.
- [ ] Use Require >= 1 on an attack. Confirm zero blocks dice and one stays one. Check each comparison. Try a Cast that restores focus for a Swift, off-turn and on-turn.
- [ ] Combine Focus, Immediate, AoO and two Spell Points. Make each insufficient in turn. Expect a reason, no rolls and unchanged balances. Make all available and verify one charge apiece.
- [ ] Use Immediate off-turn. Advance to that PC, verify Swift is blocked, finish its turn and check the flag clears. Verify native Combat Reflexes allowance, last-use warning and Shift attack with and without an AoO link. Test the separate native tracking request once with no attached debit.
- [ ] Cast on three targets including saves and multiple sub-rolls. Expect one default debit. Cancel drag and targeting previews. Confirm no charge. Execute a hotkey made after linking. Check damage, heal and effect independently.
- [ ] Duplicate configured spells and weapons, rename resources and test the copies. Copy to a different PC. Verify missing references fail until rebound.
- [ ] Execute three iterative attacks on two targets. Check once, per full attack, three per attack, two per target and six per result. Check single-only and full-only filters, weapon damage and hit/miss rewards. Verify no repeated rewards on critical confirmation.
- [ ] Reserve the last point while an offer is pending. Try another request from the GM and owner. Decline, accept twice, expire and change native state before acceptance. Verify release, no duplicate charges and revalidation.
- [ ] Configure multiple recovery rules with reset and 1d4. Test manual, long and any available short rest, start/end of owner turn, round start, first turn after reset and combat reset. Repeat callbacks and rearrange initiative. An unconfigured resource stays unchanged.
- [ ] Connect a second player. Verify a non-owner cannot control the PC. Check the owner receives approvals, combined messages and failed requirements. Transfer ownership, disconnect during a request and compare host balances after reconnect.
- [ ] Use API examples to create a shared HD budget and individual allocations. Race two reservations, remove a pool, save, reload and check only persistent pools survive. Check definitions, balances, action links and recovery stamps.
- [ ] Take an API snapshot, modify resources, advance the tracker and restore using the documented rewind sequence. Verify silent restoration including temporary pools and no recovery, event or stale callback.
- [ ] Enable Power Words, Trigger & Reaction Manager, Auto Damage, Spell Targeting, Combat Rewind, Geometry and Skill Checks. Recheck editor placement, previews, delayed attacks and hidden rolls. Confirm no duplicate costs from follow-ups. External integrations in API.md require callers and are not automatically attached.
