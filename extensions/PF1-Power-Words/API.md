# Power Words expression API v1

Power Words 2.3.0 exposes `PF1StatEffects.API_VERSION == 1` on the host and clients in PFRPG and 3.5E. Check the version after extension scripts have loaded, for example in a tabletop callback. Call functions with a dot. No registration or active cast is required.

| Lua signature | Success |
| --- | --- |
| `PF1StatEffects.resolveStat(actor, stat)` | A number. Pass a statistic string such as `"HD"` or `"CL:Wizard"` without brackets or actor prefix. |
| `PF1StatEffects.evaluateNumber(text, context [, eventId [, reactionId]])` | A number, including zero, fractions or negative values. |
| `PF1StatEffects.evaluateCondition(text, context [, eventId [, reactionId]])` | A boolean. Both `true` and `false` are successful results. |

On success the second return value is nil. On failure all three return `nil, message`. Check `result == nil`. Messages describe missing actors or values, invalid input, dice, arithmetic errors or parser limits. Message text can change.

Live queries read local records synchronously and cache values only during the call. They never roll dice, change records, manage effects, cast spells, spend resources, dispatch actions or contact the host. Clients can only read shared data. Missing or inaccessible values can produce different results on a client. Run authoritative checks on the host.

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

## State Change queries

Power Words 2.3.0 keeps `PF1StatEffects.API_VERSION == 1` for existing callers. Check **`PF1StatEffects.STATE_API_VERSION == 1`** before passing the new arguments. Older Lua functions can silently ignore extra arguments. Historical reads require the host [Trigger & Reaction Manager State v1](../PF1-Trigger-Reaction-Manager/STATE.md) API. No Auto Damage installation is required to read a published event.

```lua
-- Inside a host tr.registerCondition test(c, r, e)
local function test(c, r, e)
    local pw = PF1StatEffects
    if not pw or pw.STATE_API_VERSION ~= 1 then return nil, "Power Words State v1 unavailable" end
    local live = { OWNER=r.owner, SELF=r.owner, SOURCE=e.source, TARGET=e.target }
    return pw.evaluateCondition(c.value, live, e.id, r.id)
end
```

- `PF1StatEffects.evaluateNumber(text, liveActors, eventId, reactionId)` returns a number or `nil, message`. `PF1StatEffects.evaluateCondition(text, liveActors, eventId, reactionId)` returns a boolean or `nil, message`. Pass nil for liveActors if unused. `resolveStat(actor, stat)` stays live.
- Use TRM's **event ID** (`e.id`, a string), distinct from an action, roll or Auto Damage context ID. Use the candidate reaction ID (`r.id`, a string) for SELF and OWNER. It may be omitted for unbound reads. Use the same IDs for every comparison, including revalidation. Each call binds independently, including inside nested jobs. No current-event global is consulted.
- Actor values use `PF1TR.api.state.read(eventId, reactionId, role, endpoint, property)`. ACTION uses `state.history(eventId, reactionId)` once per expression on first use. History is available during eligible event processing through the continuation. Historical reads after release, on a cold event, for an unknown candidate or without a captured value return an error. Ordinary live calls omit both IDs and never access TRM.
- Treat only `true` as a pass. Propagate nil before negation. Absent, ambiguous in meaning, or unsupported facts must be omitted by producers. Missing data cannot establish absence. A recorded false is 0, a recorded true is 1, and a numeric zero stays zero. A missing property fails even with `!=`.
- In event mode BEFORE, PROPOSED, AFTER and ACTION are reserved prefixes. Other tokens still use the supplied live actor table. Changing that table cannot redirect a historical read. In an ordinary call the original custom actor names still work.

### Roles and endpoints

Use `ENDPOINT.ROLE.STAT` or `[ENDPOINT.ROLE.STAT]`. BEFORE reads the captured baseline in either phase. PROPOSED is available only on a Before publication. AFTER requires the separate committed After publication. A proposal never supplies AFTER, even when its predicted result proves accurate. Native CT observations currently publish After only.

| Role | Binding from State v1 |
| --- | --- |
| SUBJECT | Primary endpoint map, including a non-actor subject such as a shared pool |
| TARGET or T | Affected actor, if provided |
| SOURCE or S | Attributed source only, never inferred from the owner, parent or last action |
| OWNER or SELF | Candidate owner's identity frozen by TRM |

Roles matching the target read the primary maps. Other actors need their own captured endpoints in the producer's `actors[ctPath]`. Set `captureOwnerHealth=true` for native health setter observations when a different owner's health is needed. Manual edits may lack those samples. Additional live actor names do not create historical roles.

| Historical suffix | Required endpoint fact |
| --- | --- |
| HP, HPMAX, WOUNDS, TEMPHP, NONLETHAL | Numeric `hp`, `max`, `wounds`, `temp`, `nonlethal` respectively. HP excludes temporary HP. |
| HPEFFECTIVE | Captured HP plus nonnegative temporary HP. Both fields required. |
| STATUS:Dying | Case-insensitive exact match against captured `status` text. Use the native status spelling for the campaign. |
| CONSCIOUS | Explicit boolean `conscious` from a producer. Native health maps provide status only. No HP cutoff implies consciousness. |
| PRESENT, ACTIVE, LABEL:Prone | Boolean `present`, raw numeric `active` (including 0), or case-insensitive whole `label` match for the affected effect instance. Absent rows may lack active and label. |
| CONDITION:Prone | Captured boolean under the exact watched property `Prone`. Native condition events use TRM's non-expiring EffectManager query. |
| FIELD:property | Exact case-sensitive numeric or boolean endpoint key, e.g. `[BEFORE.SELF.FIELD:HD]` if the producer captured `HD`. No lookup of a live score, skill or class. |

Use brackets around parameterized tags. Property keys preserve case and trim outer whitespace. Use simple names without brackets, semicolons or comparison delimiters. A label check describes one row. It cannot establish effective membership across duplicates. A health event does not automatically contain a condition or effect history. To combine categories the producer must capture the needed facts on the same event.

### Host condition registration

Power Words registers `powerwords_state` using `tr.registerCondition` with `events={state=true}`. Power Words loads first, so it attempts one deferred registration via Timer when TRM is present but still starting. On timerless hosts call `PF1StatHistory.register()` after TRM initializes (load order 1220). It returns true on registration, false if unavailable. Existing `powerwords` rows remain live. No editor or client-side provider is required for host session definitions.

```lua
local function watchDrop(ownerPath)
    local tr = PF1TR and PF1TR.version == 1 and PF1TR.api
    if not tr or not PF1StatHistory or not PF1StatHistory.register() then
        return nil, "Power Words State integration unavailable"
    end
    return tr.register({
        id="example.hpdrop", owner=ownerPath, enabled=true, auto=false,
        event="state", phase="after", category="health", property="hp",
        conditions={
            {kind="powerwords_state", value="BEFORE.TARGET.HP >= 0"},
            {kind="powerwords_state", value="AFTER.TARGET.HP < 0"}
        }
    })
end
```

Each row remains one comparison. TRM requires all rows to pass. Substitute `BEFORE.TARGET.HP > -10` and `AFTER.TARGET.HP <= -10` for another boundary. A separate row such as `TARGET.HP = BEFORE.TARGET.HP` tests current recovery. After a 5 to −3 hit followed by healing to 5, the original event still reads 5 and −3 while live HP reads 5.

For `category="condition", property="Prone"`, require `[BEFORE.TARGET.CONDITION:Prone] = 0` and `[AFTER.TARGET.CONDITION:Prone] = 1`. Reverse them for loss. For `category="effect"`, compare `AFTER.TARGET.PRESENT > BEFORE.TARGET.PRESENT` for addition or `<` for removal. To test deactivation of an existing instance require `BEFORE.TARGET.ACTIVE = 1` and `AFTER.TARGET.ACTIVE = 0`. A removed row has no implied activation value.

## Damage percentages

Use the same number and comparison functions. The following expressions require the relevant event data. They do not initiate damage processing.

| Expression | Meaning |
| --- | --- |
| `ACTION.DAMAGEAPPLIED / BEFORE.T.HPMAX * 100` | Percentage of pre-hit maximum HP |
| `ACTION.DAMAGEAPPLIED / BEFORE.T.HP * 100` | Percentage of ordinary pre-hit HP |
| `ACTION.DAMAGEAPPLIED / 25 * 100` | Percentage of a user-selected reference, also replaceable with a formula |
| `ACTION.DAMAGEAPPLIED >= 10` | Fixed threshold |
| `ACTION.DAMAGEAPPLIED > BEFORE.SELF.HP` | Compare with the reaction owner's captured HP |
| `BEFORE.T.HP - AFTER.T.HP` | Signed net HP reduction |
| `BEFORE.T.TEMPHP - AFTER.T.TEMPHP` | Signed net temporary HP loss |
| `AFTER.T.NONLETHAL - BEFORE.T.NONLETHAL` | Signed change to nonlethal damage |

Division by zero returns `nil, message`. Negative HP stays signed, so 12 divided by −3 times 100 gives −400. Require a separate positive-denominator condition for a positive reference. Power Words never substitutes another denominator. Net changes alone do not prove damage, absorption or attribution.

### Action inputs and producer handover

- `ACTION.TOTAL` and `ACTION.MODIFIER` read the frozen envelope's numeric `total` and `modifier` in either phase. The total represents rolled damage only when the producer identifies a damage roll. It can also describe a different action.
- On After events `[ACTION.VALUE:key]` reads an exact numeric or boolean scalar in the existing State v1 `context`. Native health may supply `adjusted`, `nonlethal` and `absorbed`. The ruleset can adjust damage further for temporary HP and can use absorption for other mechanics. These fields are not guaranteed to represent a complete post-mitigation total, temporary HP absorption or actual applied damage.
- `ACTION.DAMAGEAPPLIED`, `ACTION.HPBEFORE` and `ACTION.HPAFTER` require the corresponding numeric uppercase keys in the committed event's `context`. **Auto Damage 1.5.1 does not yet publish these State projections.** Its [action data API](../PF1-Auto-Damage/src/PF1-Auto-Damage-Action-Data-API.md) already exposes `PF1AutoDamageData.getValue(id, actor, field, target)` returning the target outcome or nil. The producer must freeze the verified application outcome at resolution, before LAST can change. For a source-less outcome the recipient may own the record. Leave source absent.
- Auto Damage must correlate one target/application with its roll, capture actual before and after maps around the write, carry only verified attribution, and preserve TRM suppression and continuation rules. Supply independent scalar context keys for a verified resolved amount after mitigation, HP-only reduction, temporary HP absorbed and nonlethal applied when known. Read each with `[ACTION.VALUE:key]` using the agreed spelling. Omit unknowns. No lookup by active context or latest roll occurs during evaluation.
- Trigger Manager can use the registered condition now. Future configuration should request the appropriate category, property and actor captures, retain reaction and event IDs through revalidation, and preserve the existing link, usage and cancellation semantics. No event store, producer hook or saved-record migration is installed by Power Words.

### Existing After Damage links

Auto Damage 1.5.1 checks **positive applied damage** even with percentage disabled. For a saved positive percentage P, use these three required rows, replacing 50 with the saved integer (clamped to 0–100 by Auto Damage).

```text
ACTION.DAMAGEAPPLIED > 0
ACTION.HPBEFORE > 0
ACTION.DAMAGEAPPLIED * 100 >= ACTION.HPBEFORE * 50
```

At 0% use only the first row. The legacy Headshot picker uses 50%. Keep the inclusive multiplication comparison to avoid division rounding. HPBEFORE and HPAFTER are Auto Damage's effective readings (maximum minus nonnegative wounds plus nonnegative temporary HP). Do not replace HPBEFORE with ordinary HP or maximum HP. For example, 4 applied against 5 HP plus 3 temporary HP meets exactly 50%. Actual damage can include temporary HP and nonlethal damage and excludes nested applications on the measured path. It cannot be reconstructed reliably from one HP difference.

Keep existing Auto Damage routes active until verified outcomes, Trigger Manager link execution, and saved configuration migration are available. Avoid running both routes for the same application. Preserve original deduplication, nesting, limits and missing-reading skips. Verify values fit Power Words' arithmetic bounds before migrating.

## Selective saving throws

Power Words 2.3.0 consumes [Spell Targeting save API v1](../PF1-Spell-Targeting/API.md). The expression and State APIs are unchanged. No caller needs to supply an exemption or a replacement save result.

For a Cast with a configured save, the host calls `PF1SpellSaves.requiresSave(actionPath, source, target)` when `PF1SpellSaves.API_VERSION == 1`. Arguments are the Cast action DB path and native caster and recipient actors. Only an explicit boolean `false` exempts a target. If the provider is absent, unsupported, fails or gives no decision, the native save requirement remains in force. No Geometry dependency is needed.

The host binds each decision to the existing cast ID, source and target. For GM dispatch this happens at post-targeting before native roll copies resolve. For player dispatch it happens when the first phase report opens that target's host context. Changing faction or filter afterward does not alter an open context. Power Words preserves the original phase markers and never uses a client-supplied `sPF1ATSave` flag or missing phase as authorization.

Spell Targeting controls native save dispatch. Power Words waits for the Cast and applicable attack and resistance phases, then uses the following rules for a valid target.

| Save result | RESOLVE | PASSSAVE | FAILSAVE |
| --- | --- | --- | --- |
| None required (absent verdict) | Yes | No | No |
| Failure | Yes | No | Yes |
| Success | No | Yes | No |

A miss, immunity or failed resistance check still blocks triggered rows. Each applicable row retains its own APPLYIF, STATDUR and DEATHEFFECT handling. Matching ROLLVAR definitions share one result across rows for the same target and Cast. Different recipients retain separate values.

`PF1StatCast.observePreview(path, dispatch)` returns the dispatch result and detected Cast ID. On the host, `PF1StatCast.afterPreviewCast(id, sourcePath, targetPaths, placeMarker)` waits for the supplied target paths, including any applicable non-save checks, and invokes the callback immediately if all have finished. Spell Targeting 1.31.0 can omit exempt targets from that list. Power Words neither places tokens nor dispatches teleports. Completion releases phase data and keeps a bounded marker for duplicate callbacks and late preview requests.
