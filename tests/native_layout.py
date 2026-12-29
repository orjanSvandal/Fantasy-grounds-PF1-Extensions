"""Check native UI contracts with a private ruleset tree. No FGU renderer required."""
from collections import defaultdict
from itertools import permutations, product
from pathlib import Path
import sys
import xml.etree.ElementTree as ET


def definitions(folder, tag):
    for file in folder.rglob("*.xml"):
        yield from ET.parse(file).findall(tag)


def check_targets(root, ruleset):
    """Check targets against the imported classes, including copied and templated names."""
    windows = defaultdict(list)
    templates = {}

    def load(name):
        folder = root / name
        for base in ET.parse(folder / "base.xml").findall("importruleset"):
            load(base.get("source"))
        for template in definitions(folder, "template"):
            templates[template.get("name")] = template[0]
        for window in definitions(folder, "windowclass"):
            windows[window.get("name")].append(window)

    def names(name):
        assert name in windows, name
        result = set()
        for window in windows[name]:
            if window.get("copy"):
                result.update(names(window.get("copy")))
            for control in window.findall("sheetdata/*"):
                while not control.get("name") and control.tag in templates:
                    control = templates[control.tag]
                result.add(control.get("name"))
        return result

    load(ruleset)
    shared = defaultdict(dict)
    providers = defaultdict(lambda: defaultdict(list))
    map_fields = {}
    for src in sorted(Path("extensions").glob("*/src")):
        supported = [r.text for r in ET.parse(src / "extension.xml").findall("properties/ruleset/name")]
        if supported and ruleset not in supported:
            continue
        local = {t.get("name"): t[0] for t in definitions(src, "template")}
        for window in definitions(src, "windowclass"):
            if not window.get("merge") or ruleset not in window.get("ruleset", ruleset).split("|"):
                continue
            name = window.get("name")
            native = names(name)
            controls = window.findall("sheetdata/*")
            providers[name][src.parent.name].extend(controls)
            available = native | {c.get("name") for c in controls}
            for c in controls:
                key = c.get("name")
                if c.get("insertbefore"):
                    assert c.get("insertbefore") in native, (name, key)
                shared[name][key] = c
                assert c.find("bounds") is None, (name, key)
                anchor = local.get(c.tag, c).find("anchored")
                if anchor is None:
                    continue
                for target in [anchor.get("to"), *(edge.get("parent") for edge in anchor)]:
                    assert not target or target in available, (ruleset, name, key, target)
                if name in ("imagewindow", "imagepanelwindow") and key.startswith("pf1at_map_"):
                    if key in map_fields:
                        assert ET.tostring(map_fields[key]) == ET.tostring(anchor)
                    map_fields[key] = anchor
                if name.endswith("_editor_main") or name.startswith("power_action_editor_"):
                    if key in ("pf1at_target_setup", "pf1rw_cast_label", "pf1rw_cast", "pf1rw_setup", "mg_distance"):
                        continue  # Horizontal chains checked for each provider order.
                    if key == "pf1_attackcheck_open" or (key == "pf1ad_damage_link_open" and name != "power_action_editor_damage"):
                        continue
                    if key == "mg_nearest_label":
                        continue
                    check_edge(anchor, "top", "columnanchor", "bottom")
    check_map(map_fields)
    check_orders(providers, windows)
    print(ruleset, "native targets checked")
    return shared


def check_orders(providers, windows):
    """Check each window independently. An order here is a stress case, not a manifest change."""
    count = 0
    for name, packages in providers.items():
        for size in range(1, len(packages) + 1):
            for order in permutations(packages, size):
                count += 1
                seen = {}
                for package in order:
                    for control in packages[package]:
                        key = control.get("name")
                        if key in seen:
                            assert key in ("weaponlist", "pf1_cast_tools"), (name, key, order)
                            assert ET.tostring(control).strip() == ET.tostring(seen[key]).strip()
                        seen[key] = control
                if name in ("power_action_editor_cast", "char_weapon_editor_main"):
                    check_compact(name, windows[name][0], seen)
    print(count, "per-window provider orders checked")


def check_edge(anchor, side, parent, edge, relation="relative"):
    node = anchor.find(side)
    assert node is not None and node.get("relation") == relation
    assert node.get("parent", anchor.get("to")) == parent
    assert node.get("anchor", side) == edge


def check_compact(name, native, seen):
    """Model insertbefore and native left stacks, including missing providers."""
    cast = name == "power_action_editor_cast"
    parent, start, minimum = ("atkmod", 120, 450) if cast else ("attacks", 137, 350)
    order = [c.get("name") for c in native.findall("sheetdata/*")]
    for key, control in seen.items():
        if key not in order:
            before = control.get("insertbefore")
            order.insert(order.index(before) if before else len(order), key)

    def stack(keys, x, anchor, edge):
        expected = [k for k in keys if k in seen]
        assert [k for k in order if k in keys] == expected
        for k in expected:
            a = seen[k].find("anchored")
            check_edge(a, "left", anchor, edge)
            assert a.find("top") is not None
            x += int(a.find("left").get("offset", 0)) + int(a.get("width"))
            x += int(a.find("left").get("postoffset", 0))
        return x

    buttons = ("pf1_attackcheck_open", "pf1ad_damage_link_open")
    for key in buttons:
        if key in seen:
            assert seen[key].tag == "button_text_sm"
            assert order.index(parent) < order.index(key)
    right = stack(buttons, start, parent, "right")
    tools = ("pf1at_target_setup", "pf1rw_cast_label")
    row = "pf1_cast_tools"
    assert (row in seen) == any(k in seen for k in tools)
    if row in seen:
        assert seen[row].get("merge") == "join"
        assert order.index(row) < order.index("header_attack")
        x = stack(tools, 5, row, "left")
        if tools[1] in seen:
            previous = tools[1]
            for key in ("pf1rw_cast", "pf1rw_setup"):
                a = seen[key].find("anchored")
                assert a.get("to") == previous and a.get("position") == "righthigh"
                x += int(a.get("offset").split(",")[0]) + int(a.get("width"))
                previous = key
        right = max(right, x)
    if "mg_nearest" in seen:
        assert not {"mg_range_steps", "mg_steps_label", "mg_distance_label"} & seen.keys()
        checkbox = seen["mg_nearest"]
        assert checkbox.tag == "button_checkbox"
        left = checkbox.find("anchored/left")
        assert left.get("parent") == "mg_nearest_label" and left.get("anchor") == "right"
        assert seen["mg_nearest_label"].tag == "label_column"
        field = seen["mg_distance"]
        assert field.tag == "basicnumberc" and field.find("anchored").get("to") == "mg_nearest"
        assert int(field.find("anchored").get("width")) >= 40
        assert field.find("anchored").get("position") == "righthigh"
        geo = sum(int(seen[key].find("anchored").get("width"))
                  for key in ("mg_nearest_label", "mg_nearest", "mg_distance"))
        right = max(right, geo + int(left.get("offset")) + int(field.find("anchored").get("offset").split(",")[0]))
    for width, scale in product((minimum, minimum + 100, 800), (.75, 1, 1.25, 1.5, 2)):
        assert round(right * scale) <= round((width - 5) * scale)


def check_map(fields):
    for name in ("reset", "marked"):
        check_edge(fields["pf1at_map_" + name], "left", "pf1at_map_cancel", "right")
    for start, second in product((False, True), ("end", "spacing", None)):
        x = 12
        for group in ("start" if start else None, second):
            if group is None:
                continue
            for suffix in ("_label", "" if group == "spacing" else "_height"):
                a = fields["pf1at_map_" + group + suffix]
                check_edge(a, "left", "pf1at_map_fields", "left")
                edge = a.find("left")
                x += int(edge.get("offset", 0)) + int(a.get("width"))
                assert x <= 420 - 12
                x += int(edge.get("postoffset", 0))


def check_weapons(controls):
    """Model the shared vertical cursor, a third provider and independent button visibility."""
    anchors = {key: c.find("anchored") for key, c in controls.items()}
    for key in ("pf1ad_weapon_row", "pf1rm_open"):
        assert controls[key].get("insertbefore") == "weaponlist"
        check_edge(anchors[key], "top", "header_weapon", "bottom")
    check_edge(anchors["weaponlist"], "top", "header_weapon", "bottom", "current")
    check_edge(anchors["pf1ad_routines"], "top", "weaponlist", "bottom")
    check_edge(anchors["spellclasslist"], "top", "weaponlist", "bottom", "current")
    for count in (1, 2, 3):
        for order in permutations(("pf1ad_weapon_row", "pf1rm_open", "extra"), count):
            bottom = 30
            for key in order:
                if key == "extra":
                    bottom += 37
                    continue
                row = anchors[key]
                top = bottom + int(row.find("top").get("offset"))
                assert top >= bottom
                bottom = top + int(row.get("height"))
            assert bottom + int(anchors["weaponlist"].find("top").get("offset")) >= bottom
    visibility = list(product((False, True), repeat=3))
    for width, scale, (pa, da, settings) in product((360, 440, 720), (.75, 1, 1.5, 2), visibility):
        cursors = {"left": 0, "right": width}
        for key, visible, side in (("pa", pa, "left"), ("da", da, "left"),
                                   ("add", True, "right"), ("settings", settings, "right")):
            if visible:
                a = anchors["pf1ad_" + key]
                check_edge(a, side, "pf1ad_weapon_row", side)
                sign = 1 if side == "left" else -1
                cursors[side] += sign * int(a.get("width")) + int(a.find(side).get("postoffset"))
        assert round(cursors["left"] * scale) < round(cursors["right"] * scale)


if __name__ == "__main__":
    for game in ("3.5E", "PFRPG", "5E"):
        ui = check_targets(Path(sys.argv[1]), game)
        if game != "5E":
            check_weapons(ui["char_actions_details"])
            rewind = ui["sub_ct_controls_host"]["pf1rw_rewind_round"]
            assert rewind.get("insertbefore") == "button_menu"
            check_edge(rewind.find("anchored"), "left", "leftanchor", "left")
            attack_right = 177  # 3.5E base attack field at minimum sheet width
            for key in ("mg_settings", "mg_profile", "mg_mount_panel"):
                a = ui["charsheet_combat"][key].find("anchored")
                check_edge(a, "left", "baseattackbonus", "right")
                attack_right += int(a.get("width")) + int(a.find("left").get("offset"))
            assert attack_right <= 515 - 35 - 130
            check_edge(ui["npc"]["mg_mount_panel"].find("anchored"), "bottom", "bottomanchor", "bottom")
            check_edge(ui["charsheet_combat"]["pf1tr_manage"].find("anchored"), "bottom", "fortitude_label", "top")
        assert all(c.tag == "toolbar_action_right" for c in ui["imagewindow_toolbar"].values())
