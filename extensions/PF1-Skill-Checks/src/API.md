# Skill Checks execution API v1

Skill Checks 1.6.0 exposes `PF1SkillChecks.execute(request, callback)` on the Fantasy Grounds host. Call it with a dot after tabletop initialization. The source and any supplied target must be live Combat Tracker actors. The call uses the supplied target and opens no configuration window. Native dice preferences and reaction prompts still apply.

## Acrobatics versus CMD in Pathfinder

```lua
local function checkAcrobatics(source, target, onComplete)
    local api = PF1SkillChecks
    if not api or api.apiVersion ~= 1 or type(api.execute) ~= "function" then
        onComplete({ status = "error", message = "Skill Checks API v1 unavailable" })
        return
    end
    return api.execute({
        source = source,
        target = target,
        skill = "Acrobatics",
        defense = "CMD",
        modifier = 2,
        defenseModifier = 0,
    }, onComplete)
end
```

The example adds a situational +2 to the native Acrobatics roll. A final total of 21 against CMD 19 returns `{ status = "resolved", success = true, total = 21, dc = 19, margin = 2 }`.

## Direct checks and standalone rolls

The extended fields below require Skill Checks 1.6.0. The existing `apiVersion == 1` contract and Acrobatics request remain valid. Neither Auto Damage nor Trigger & Reaction Manager is required.

```lua
-- No opponent or comparison. The callback receives the final Dexterity total.
PF1SkillChecks.execute({ source = actor, ability = "Dexterity" }, onComplete)

-- An ordinary skill check meets a fixed DC on equality.
PF1SkillChecks.execute({ source = actor, skill = "Ride", dc = 17 }, onComplete)

-- Compare against a previous attack without rolling the attack again.
PF1SkillChecks.execute({
    source = rider, target = attacker, skill = "Ride",
    defenseValue = attackTotal, strict = true,
}, onComplete)

-- Only the opponent rolls. The supplied total must beat Sense Motive.
PF1SkillChecks.execute({
    source = actor, target = opponent, rollValue = bluffTotal,
    defenseSkill = "Sense Motive", opposed = true,
}, onComplete)
```

## Request

| Field | Contract |
| --- | --- |
| `source`, `target` | Fantasy Grounds actor tables. Supply a target for native defenses, formulas, saved checks and reversed roles. It is optional for standalone rolls and numeric defenses. Supplying one preserves target context for native modifiers and reactions. Omitting it leaves the roll untargeted. |
| `skill`, `ability`, `rollValue`, `node` | Choose one. Use a skill name, ability name, finite resolved number, or database node for a saved weapon or Cast Attack Check belonging to the source. Explicit execution reads the saved settings independently of the current selector. |
| `defense`, `defenseSkill`, `defenseAbility`, `formula` | Choose at most one defense input, including the numeric options below. Use `defense = "AC"` or Pathfinder-only `"CMD"`, a named skill or ability in its respective field, or a formula such as `"AC | Skill(Ride) + 1d20"`. |
| `dc`, `defenseValue` | Supply a finite fixed DC or a previously resolved defense total. Both are used directly, even in opposed mode. |
| `modifier`, `defenseModifier` | Finite additions to the roll and defense, including supplied values. Both default to zero. |
| `static` | Set true to use the primary base modifier without a normal die roll. Named skills and abilities roll by default. |
| `opposed` | Set true to roll the defense and require a strict win. New defenses otherwise use static values. Explicit formula dice still resolve within their alternatives. |
| `strict` | Set true to require a strictly higher total without changing which dice roll. Opposed ties always favor the defender. |
| `reverseActors` | Set true for the target to roll against the source. A saved weapon attack cannot be reversed. |

Omitting the defense executes a standalone roll, except that a saved node keeps its configured defense. Saved checks retain their original settings and effects unless overridden for this invocation. Supplied numbers never trigger a reroll or a Stored Roll lookup. Saved Stored Roll modes still require an active Auto Damage context. Native rolls use the normal ruleset modifiers and effects.

## Completion and cancellation

Pass a function as the second argument. A missing callback returns `nil, reason` without starting a check. Otherwise the return value is an idempotent cancellation function. The callback receives one table exactly once, possibly before `execute` returns. Keep the cancellation function until completion and call it if abandoning a pending request.

- A standalone roll returns `{ status = "resolved", total = number }` after native roll processing and applicable reactions. It skips the comparison event.
- A resolved comparison includes `status = "resolved"`, boolean `success` and numeric `total`, `dc` and `margin` (total minus DC). Use `success` for the verdict because reactions, ties and natural dice rules can change the outcome.
- `status = "cancelled"` covers caller cancellation, manual dice cancellation, combatant removal, tabletop shutdown and reaction cancellation. Late dice are ignored. Cancellation does not undo already dispatched rolls or reactions.
- `status = "error"` includes a diagnostic `message` for invalid requests, unsupported checks or execution errors.

With Trigger & Reaction Manager v1, native skill and ability reactions finish before comparison. On first use the API registers `pf1skillcheck` / `preliminary` for public comparisons. Its event includes source and target paths, total, defense, result and the skill name when applicable. Reactions may select `success`, `failure` or `cancel`. A verdict change preserves the numerical margin. The final summary and successful effect dispatch precede callback delivery. Independent actions launched by effects have their own lifetimes.

## Roll correlation in 1.6.3

Feature-test `PF1SkillChecks.rollScopeVersion == 1` alongside API v1. Optional `request.rollScope` accepts a caller-selected string of 1–64 letters, digits, underscores, dots or hyphens. Invalid values finish with status error. Native comparison rolls launched by the public check carry the same `roll.sPF1SkillScope` through modifier handling, including timer-delayed dispatch. Static values have no native roll. Multiple rolls of a comparison can share a scope. Separate child effects and reactions do not inherit it.

Use a unique value per call and verify the actor and roll type. Discard the association after callback or cancellation. The field is correlation data only. It confers no permissions, reserves no resource and changes no modifier behavior. Never include secrets.
