# Pathfinder First Edition affliction library

Open **Catalog** in the GM's `/pf1rm` panel. Start with `injury poison`, `standard disease`, `variant bloodroot` or `manual`. Click a row to inspect its save, schedule, effects, cure and references. Check the DC against the actual attacker. See the [GM guide](GUIDE.md#gm-panel) and [host API](API.md#host-catalog-api).

## Inventory for 2.2.0

| Standard entries | Automated | GM adjudication | Total |
| --- | ---: | ---: | ---: |
| Poison | 293 | 234 | 527 |
| Disease | 39 | 83 | 122 |
| Total | 332 | 317 | 649 |

The 615 distinct names within classifications include 22 families with multiple mechanical profiles, accounting for 34 additional variants. An alternate delivery, onset, effect, cure or schedule can make a variant. The 33 numeric source overrides are separate from this count. The original five `rm:` examples and GM profiles are also excluded.

A named poison remains distinct from an unrelated poison that happens to roll the same dice. Otherwise unrelated exposures could stack together. The compiler shares identical profile data across references. Of the 332 automated names and variants, 305 have distinct mechanical signatures including save DC, kind and delivery. Related creature aliases share a key when only the DC changes. For example, standard Filth Fever uses DC 12, a dire rat uses 11 and an otyugh uses 14. The Huecuva variant substitutes Strength for Constitution and has its own key.

## Source coverage

The [curated data](data/afflictions.tsv) lists the source book and page or PRD section on each row, including alternate sources. There are 169 distinct citation titles. Multiple references can describe the same record. These counts describe coverage of available records, not a census of every Paizo publication.

| Reference set | Check |
| --- | --- |
| [Core Rulebook Glossary](https://legacy.aonprd.com/coreRulebook/glossary.html) | All 35 poison and 11 disease profiles from the structured Core files, plus the curse entry for Mummy Rot as a manual variant of the combined disease. |
| [Ultimate Equipment poison table](https://legacy.aonprd.com/ultimateEquipment/gear/poisons.html) | 37 table entries checked, including Indigo Dreams. Identical reprints carry both citations. |
| [Poison index](https://www.aonprd.com/Poisons.aspx) and [disease index](https://www.aonprd.com/Diseases.aspx?ItemName=All) | Examined 152 poison detail records and 41 disease records before edition exclusions, alternate capitalizations and merging. Eight additional poison index links differ in capitalization. |
| [Creatures](https://www.aonprd.com/Monsters.aspx) and templates | Searched the PF1 archive for recurring affliction stat blocks. The six numbered Bestiaries contribute 51, 48, 49, 51, 35 and 37 cited entries respectively. Also includes mythic, template and adventure variants. |
| Other PF1 sources | 127 entries cite an Adventure Path volume. Additional records include equipment, alchemical and infused poisons, necrotoxins, class and racial abilities, spells, a haunt and artifacts. |

The primary working copy was the [PF1 Archives of Nethys snapshot](https://github.com/SirRodericMurgatroyd/aonprd-archive/releases/tag/1e-2026-07-15) with archive SHA-256 `75d8685a69421203878bf6d4a1d78ba0ad614d45ec53ee0225f4da52eac24ddb`. Core cross-checks used [PSRD-Data](https://github.com/devonjones/PSRD-Data/tree/76ea4784604145ba3dea40eb56f83bb904759467) and [archived PRD pages](https://github.com/patenteapoil/legacy-aonprd-reupload). The release runs offline. No source-site HTML, archive, artwork, recipes or descriptive entries are packaged.

The scan favored PF1 records with explicit statistics. Exclusions include material found only in pre-PF1 sources such as Dark Markets and the early Adventure Paths, standalone curses, ordinary infestations, addictions and radiation tracks. PF1 reprints can qualify independently. Prose-only abilities, unindexed scenarios, complex optional tracks and source-dependent class or spell options may be absent. Some setting-specific names have descriptive substitutes. Use the publication and page to locate the original. Site transcription errors and conflicting printings remain possible. For unusual table results, secondary DCs and source-creature abilities, consult the cited publication.

## Reading the mechanics

* **Auto** means the recorded affliction can run through the shipped save and consequence engine after verified delivery. The GM or provider determines exposure, target eligibility, situational bonuses and attacker DC. The engine handles its existing tagged saves, immediate effects, onset, checks, dose stacking and cure. Native STACK modifiers retain the existing simplifications for ability damage and drain. Curing does not heal these effects.
* **Manual** means the scheduler will not run any part of the entry. Reasons can include a variable or missing DC, multiple delivery methods, an unusual interval, nonlethal damage, a missing cure, a conditional secondary save, immunity exceptions, an alternate track, special removal or a condition without a supported native duration. Partial fields are for inspection. Use the reference to adjudicate the entire entry, including any referenced tables. No fallback one-round duration or guessed save is applied.
* A detailed Core cure takes precedence over abbreviated table wording for the same profile. Other entries stating only a number of saves use cumulative successes unless consecutive saves are specified. The printed cure remains visible. A missing or ambiguous cure stays manual. Bloodroot in Ultimate Equipment adds one round of confusion. The Bestiary Purple Worm is DC 25 with 1d4 Strength damage and three consecutive saves, versus Core DC 24 with 1d3 and two. The two sources remain selectable.
* Shared amounts in a conjunction apply to each named ability. Choices, mixed outcomes and exception text require review. Liquid Leprosy can stack different results but cannot repeat a result. Red Tears respects bleed immunity. Both are manual. The library does not alter the general poison policy.

## Updating the library

Edit the TSV, keeping published keys stable. Each line is a single profile. Use an empty field for absent information. Use the special field for instructions that require a GM. Aliases are separated by a vertical bar. A trailing equals sign and number specify an alternate DC. Add a source reference, check the license and review test expectations. Run `python3 tools/catalog.py` from this package, followed by [the tests](TESTING.md). Commit the TSV and the generated script together. The compiler only recognizes whole supported clauses and retains the original mechanical fields for review.

The bundled [OGL 1.0a and Section 15 notices](src/OGL.txt) include the notice sets from the [Archives](https://www.aonprd.com/Licenses.aspx) and [legacy PRD](https://legacy.aonprd.com/openGameLicense.html). The PRD designates mechanics as Open Game Content except Product Identity. The catalog designates its mechanics as Open Game Content. Original software remains separately licensed. Book titles are bibliographic references. The Archives' commercial permission does not transfer. References outside the PRD use mechanical facts and compact rules summaries. The combined notices are broader than the entries here and do not establish individual clearance of every source book or proper name. Review against the print notices before a public Forge release.
