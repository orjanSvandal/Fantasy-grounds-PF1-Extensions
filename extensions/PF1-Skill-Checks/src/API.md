# Skill Checks execution API v1

Skill Checks 1.5.0 exposes `PF1SkillChecks.execute(request, callback)` on the Fantasy Grounds host. Call it with a dot after tabletop initialization. Both actors must be live Combat Tracker actors. The call uses the supplied target and opens no configuration window. Native dice preferences and reaction prompts still apply.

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

## Request

| Field | Contract |
| --- | --- |
| `source`, `target` | Fantasy Grounds actor tables for the performer and opponent. |
| `skill`, `ability`, `node` | Choose one. Supply a skill name, an ability name such as `"Dexterity"`, or a database node for a saved weapon or Cast Attack Check belonging to the source. Explicit execution reads the saved settings independently of the current selector. |
| `defense`, `formula` | Choose one for a named skill or ability. Use `"AC"`, Pathfinder-only `"CMD"`, or a formula string such as `"AC | Skill(Ride) + 1d20"` in the formula field. Omit both to keep a saved defense. |
| `modifier`, `defenseModifier` | Optional finite numbers added to the roll and defense respectively. Both default to zero. |
| `opposed` | Optional boolean. New defenses default to static. Opposed checks must beat the defense. Static checks may equal it. Explicit formula dice resolve within their alternatives in either mode. |

Saved checks retain reverse actor settings, formulas and success effects. Stored Roll needs an active Auto Damage context. This API reports the comparison and leaves subsequent actions to the caller.

## Completion and cancellation

Pass a function as the second argument. A missing callback returns `nil, reason` without starting a check. Otherwise the return value is an idempotent cancellation function. The callback receives one table exactly once, possibly before `execute` returns. Keep the cancellation function until completion and call it if abandoning a pending request.

- `status = "resolved"` includes boolean `success` and numeric `total`, `dc` and `margin` (total minus DC). Use `success` for the verdict because reactions, ties and natural dice rules can change the outcome.
- `status = "cancelled"` covers caller cancellation, manual dice cancellation, combatant removal, tabletop shutdown and reaction cancellation. Late dice are ignored. Cancellation does not undo already dispatched rolls or reactions.
- `status = "error"` includes a diagnostic `message` for invalid requests, unsupported checks or execution errors.

With Trigger & Reaction Manager v1, native skill and ability reactions finish before comparison. On first use the API registers `pf1skillcheck` / `preliminary` for public comparisons. Its event includes source and target paths, total, defense, result and the skill name when applicable. Reactions may select `success`, `failure` or `cancel`. A verdict change preserves the numerical margin. The final summary and successful effect dispatch precede callback delivery. Independent actions launched by effects have their own lifetimes.
