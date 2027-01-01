"""Offline source spot checks and invariants for both automatic and manual rows."""
import csv
from collections import Counter
from pathlib import Path
import re
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import catalog as c

with c.DATA.open(encoding="utf-8") as file:
    records = list(csv.DictReader(file, delimiter="\t"))
rows = {r["key"]: r for r in records}
assert len(rows) == len(records) == 649
assert c.LUA.read_text(encoding="utf-8") == c.generate()
assert len({(r["kind"], r["name"].lower()) for r in records}) == 615
totals = Counter()
references = Counter()
for key, row in rows.items():
    spec, reason = c.compile_row(row)
    totals[row["kind"], bool(reason)] += 1
    assert all(row[k] for k in ("kind", "name", "method", "save", "effect", "source")), key
    assert re.fullmatch(r"[A-Za-z0-9 ,()'-]+", row["name"]), key
    for ref in re.split(r" \| |(?<=\d), ", row["source"]):
        assert re.fullmatch(r".+ p\.[1-9]\d*(?: \(table: 2 saves\))?", ref) or ref == "PRPG Core Rulebook / Glossary / Poisons", ref
        assert not re.match(r"Pathfinder #([1-9]|1\d|2[0-4]):", ref)
        references[ref.split(" p.")[0].split(" / ")[0]] += 1
    for alias in row["aliases"].split("|"):
        if "=" in alias:
            assert re.fullmatch(r"[^=]+=[1-9]\d*", alias), key
    for field in ("effect", "secondary", "special", "onset", "frequency"):
        for roll in re.findall(r"\b\d+d[\w+-]*", row[field]):
            assert re.fullmatch(c.AMOUNT, roll), (key, roll)
            n, sides = roll.split("+")[0].split("d")
            assert 1 <= int(n) <= 100 and 1 <= int(sides) <= 1000
    if not reason:
        assert "save" in spec and spec["baseDC"] > 0 and spec["effects"]
        assert bool(spec.get("onset")) == bool(row["onset"])
        assert (" for " in row["frequency"]) == ("checks" in spec)
        assert spec["cure"]["consecutive"] == ("consecutive" in row["cure"])
        assert bool(row["secondary"]) == ("secondary" in spec["effects"])
    else:
        assert "special rule" in reason or any(k in reason for k in ("save", "delivery", "onset", "schedule", "cure", "effect"))
assert totals == {("poison", False):293, ("poison", True):234, ("disease", False):39, ("disease", True):83}
assert sum("PRPG Core Rulebook" in r["source"] for r in records) == 47
assert sum("Ultimate Equipment p.111" in r["source"] for r in records) == 37
assert len(references) == 169
assert "15. COPYRIGHT NOTICE" in (c.ROOT / "src/OGL.txt").read_text(encoding="utf-8")


def profile(key):
    spec, reason = c.compile_row(rows["pf1:"+key])
    assert not reason, reason
    return spec


# Core Glossary, Ultimate Equipment p.111 and Bestiary pp.230, 232, 282.
assert profile("poison-wyvern-poison")["checks"] == 6
assert profile("poison-purple-worm-poison")["baseDC"] == 24
assert profile("poison-purple-worm-poison-bestiary")["baseDC"] == 25
assert profile("poison-purple-worm-poison-bestiary")["cure"]["successes"] == 3
assert profile("poison-bloodroot")["onset"] == dict(amount=1, unit="round")
assert len(profile("poison-bloodroot")["effects"]["failure"]) == 2
assert profile("poison-bloodroot-ue")["effects"]["failure"][2]["name"] == "Confused"
assert profile("poison-indigo-dreams")["cure"] == dict(successes=2, consecutive=False)
assert profile("poison-shadow-essence")["effects"]["initial"][0]["kind"] == "abilityDrain"
assert profile("poison-shadow-essence")["effects"]["secondary"][0]["amount"] == "1d2"
assert profile("poison-sassone-leaf-residue")["effects"]["initial"][0]["kind"] == "damage"
assert "Dire Rat Disease=11" in rows["pf1:disease-filth-fever"]["aliases"]
assert profile("disease-filth-fever")["onset"] == dict(amount="1d3", unit="day")
assert profile("disease-filth-fever")["effects"]["failure"][1]["ability"] == "CON"
assert profile("disease-filth-fever-huecuva-disease")["effects"]["failure"][1]["ability"] == "STR"
assert "distinct outcomes only" in rows["pf1:poison-liquid-leprosy"]["special"]
assert "both poison and curse immunity" in rows["pf1:poison-dream-crystal-toxin"]["special"]
assert c.schedule("1/10 minutes for 1 hour") == dict(frequency=dict(amount=10,unit="minute"), checks=6)
assert c.schedule("1/minute for 6 rounds") is None
assert c.schedule("1/round for 1d6 rounds") is None
assert c.components("1d3 Str, Dex, and Con damage") == [
    dict(kind="abilityDamage", amount="1d3", ability=stat) for stat in ("STR","DEX","CON")]
assert c.components("1d3 Str, Dex, or Con damage") is None
assert c.components("1d3 Str damage and stunned until cured") is None
assert c.components("1d0 Con damage") is None
print("Catalog sources, variants, compound effects, timing and cure checks passed")
