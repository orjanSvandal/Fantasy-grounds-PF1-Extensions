# Power Words expression API v1

Power Words 2.1.0 exposes `PF1StatEffects.API_VERSION == 1` on the host and clients in PFRPG and 3.5E. Check the version after extension scripts have loaded, for example in a tabletop callback. Call functions with a dot. No registration or active cast is required.

| Lua signature | Success |
| --- | --- |
| `PF1StatEffects.resolveStat(actor, stat)` | A number. Pass a statistic string such as `"HD"` or `"CL:Wizard"` without brackets or actor prefix. |
| `PF1StatEffects.evaluateNumber(text, context)` | A number, including zero, fractions or negative values. |
| `PF1StatEffects.evaluateCondition(text, context)` | A boolean. Both `true` and `false` are successful results. |

On success the second return value is nil. On failure all three return `nil, message`. Check `result == nil`. Messages describe missing actors or values, invalid input, dice, arithmetic errors or parser limits. Message text can change.

Queries read local records synchronously and cache values only during the call. They never roll dice, change records, manage effects, cast spells, spend resources, dispatch actions or contact the host. Clients can only read shared data. Missing or inaccessible values can produce different results on a client. Run authoritative checks on the host.

## Integration

```lua
local function checkActors(ownerActor, sourceActor, targetActor)
    local pw = PF1StatEffects
    if not pw or pw.API_VERSION ~= 1 then
        return nil, "Power Words API v1 unavailable"
    end
    local context = {
        OWNER = ownerActor, SOURCE = sourceActor, TARGET = targetActor,
        WITNESS = ownerActor
    }
    local eligible, err = pw.evaluateCondition("[SOURCE.HD] > [OWNER.HD] - 5", context)
    if eligible == nil then return nil, err end
    if not eligible then return false end
    return pw.evaluateCondition("[SOURCE.BAB] >= [TARGET.BAB]", context)
end

local function getThreshold(targetActor)
    local pw = PF1StatEffects
    if not pw or pw.API_VERSION ~= 1 then return nil, "Power Words API v1 unavailable" end
    return pw.evaluateNumber("[TARGET.HD] * 2 + 5", { TARGET = targetActor })
end
```

With v1 available, these calls also work independently.

```lua
local pw = PF1StatEffects
local passed, err = pw.evaluateCondition("3 * 4 < 10")  -- false, nil

local function checkWizard(actor)
    local level, problem = pw.resolveStat(actor, "CL:Wizard")
    if level == nil then return nil, problem end
    return pw.evaluateCondition(
        "[MAGE.RANKS:Knowledge (Arcana)] >= [MAGE.CL:Wizard] // 2",
        { MAGE = actor })
end
```

## Actor references

Supply a native actor table, database node, database path string or token instance accepted by `ActorManager.resolveActor`. Typical paths include `charsheet.id-00001`, `npc.id-00001` and `combattracker.list.id-00001`. Use a tracker reference to identify a specific combatant. A readable creature or tracker node is required.

The optional context maps names to actor references. Omit it for constants. Names start with a letter or underscore and continue with letters, digits or underscores. Names and tags ignore case. Duplicate names differing only in case are errors. Only referenced actors are resolved. Any role works, including `[ALLY_2.HD]`. Legacy `S` and `T` default to `SOURCE` and `TARGET` respectively. Explicit short names take precedence. No actor is inferred from the current selection.

## Statistics

| Scoped statistic | Meaning |
| --- | --- |
| `HD` | PC total level or NPC Hit Dice count. For example, NPC record text `5d8+4d10+59` means 9 HD and requires no roll. |
| `LVL` | PC total level. Unavailable for NPCs. |
| `BAB` | Native base attack bonus from the PC base attack field or NPC BAB/grapple entry. |
| `STR`, `DEX`, `CON`, `INT`, `WIS`, `CHA` | Recorded ability scores. Zero and a recorded nonability dash count as zero. |
| `HP`, `HPMAX` | Remaining HP before temporary HP, possibly negative, and positive maximum HP. PC sheets take priority, otherwise the tracker supplies health. |
| `TEMPHP`, `HPEFFECTIVE` | Temporary HP and remaining HP plus temporary HP. Missing wounds or temporary HP makes dependent values unavailable. |
| `LIVING` | Native creature type check returns 0 for constructs and undead, 1 otherwise. Requires a readable type. |
| `RANKS:skill` | Recorded ranks from a skill list row, including fractional ranks. Use `[S.RANKS:Stealth]` or `[S.RANKS:Knowledge (Arcana)]` for a subskill. NPC skill totals alone cannot establish ranks. |
| `CL:class` | Recorded caster level on a spell class row, e.g. `[T.CL:Sorcerer]`. No spell action is built. |

Parameters match a unique row label case-insensitively. Include the sublabel in parentheses when present. Missing, ambiguous or nonnumeric data returns an error. The API never assumes an unlisted skill has zero ranks.

## Expression syntax

- Use decimal numbers (`12`, `2.5`, `.5`), parentheses, unary `+` and `-`, then `*`, `/` and floor division `//`, then `+` and `-`. Equal precedence groups evaluate left to right. Whitespace between tokens is optional.
- Scoped names work as `[T.HD]` or `T.HD`. Use brackets for parameters, names beginning with a dice token and signed tags such as `[-S.STR]` or `[+S.HD]`. Unscoped `[LVL]` reads source PC level. Unscoped `[STR]`, `[DEX]`, `[CON]`, `[INT]`, `[WIS]` and `[CHA]` read native source **modifiers** and require numeric scores on the creature record.
- Compare two numbers with one of `<`, `<=`, `>`, `>=`, `=`, `==`, `!=` or `~=`. The optional `{_ ... _}` wrapper works around a number expression, an entire comparison or its separate operands.
- Each numeric operand is limited to 256 bytes after unwrapping. Intermediate and final magnitudes must be at most 1,000,000,000. Division by zero fails.
- Supply the expression alone. Effect directives and cast-local ROLLVAR bindings belong to effect processing. Dice such as `d6` and `2D8` are errors in public queries. APPLYIF and STATDUR use the same parser and statistics with their existing effect-specific behavior.
