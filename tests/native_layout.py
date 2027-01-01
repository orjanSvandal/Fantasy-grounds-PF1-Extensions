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
                    if key in ("pf1rw_available", "pf1at_target_setup", "pf1rw_cast_label", "pf1rw_cast", "pf1rw_setup", "mg_distance"):
                        continue  # Horizontal chains checked for each provider order.
                    if key in ("pf1_attackcheck_open", "pf1ad_damage_link_open"):
                        continue
                    if name in ("char_weapon_editor_main", "power_action_editor_cast", "power_action_editor_damage") and key == "pf1rm_link":
                        continue  # Checked with the other attacks buttons below.
                    if key == "mg_nearest_label":
                        continue
                    check_edge(anchor, "top", "columnanchor", "bottom")
    if ruleset == "PFRPG":
        for name, keys in (("ct_attack", {"value"}), ("npc_combat_creature", {"atk", "fullatk"})):
            hooks = providers[name]["PF1-Minion-Combat-Manager"]
            assert {c.get("name") for c in hooks} == keys
            for hook in hooks:
                key = hook.get("name")
                native = [w.find(f"sheetdata/{hook.tag}[@name='{key}']/script") for w in windows[name]]
                assert any(s is not None and s.get("file") == "common/scripts/string_attackline.lua" for s in native)
                assert hook.get("merge") == "join" and "MCMManual.entry" in hook.findtext("script")
    if ruleset != "5E":
        assert {"type", "main"} <= names("power_action_editor")
        assert {"label", "apply"} <= names("power_action_editor_effect")
        check_routines(templates, windows["char_weapon"][0])
        assert templates["frame_char"].find("frame").get("name") == "groupbox"
        assert RESOURCE_UI.find("template[@name='pf1rm_sheet_panel']/frame_char") is not None
        for name in ("pf1rm_list", "pf1rm_editor", "pf1rm_links", "pf1rm_gm"):
            dialog = RESOURCE_UI.find(f"windowclass[@name='{name}']")
            assert dialog.findtext("frame") == "charsheethelper"
            assert dialog.find("sheetdata")[0].tag == "pf1rm_sheet_panel"
        assert not RESOURCE_UI.findall(".//color") and not RESOURCE_UI.findall(".//backcolor")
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
                            assert key in ("weaponlist", "pf1_cast_tools", "pf1ad_weapon_row", "pf1ad_right", "pf1_damage_tools"), (name, key, order)
                            assert ET.tostring(control).strip() == ET.tostring(seen[key]).strip()
                        seen[key] = control
                if name == "power_action_editor_damage" and "pf1_damage_tools" in seen:
                    point = seen["pf1_damage_tools"].find("anchored")
                    assert point.get("width") == "0" and point.find("right") is not None
                    native = [c.get("name") for c in windows[name][0].findall("sheetdata/*")]
                    last, used = -1, 8
                    for key in ("pf1rm_link", "pf1ad_damage_link_open"):
                        if key in seen:
                            button = seen[key]
                            index = native.index(button.get("insertbefore"))
                            assert index > last and button.tag == "button_text_sm"
                            last = index
                            a = button.find("anchored")
                            check_edge(a, "right", "pf1_damage_tools", "left")
                            used += int(a.get("width")) - int(a.find("right").get("postoffset"))
                    assert used <= 350
                if name in ("power_action_editor_cast", "char_weapon_editor_main"):
                    check_compact(name, windows[name][0], seen)
    print(count, "per-window provider orders checked")


def check_edge(anchor, side, parent, edge, relation="relative"):
    node = anchor.find(side)
    assert node is not None and node.get("relation") == relation
    assert node.get("parent", anchor.get("to")) == parent
    assert node.get("anchor", side) == edge


RESOURCE_UI = ET.parse("extensions/PF1-Resource-Manager/src/campaign/windows.xml")
RESOURCE_WIDTH = int(RESOURCE_UI.find("windowclass[@name='char_weapon_editor']/sizelimits/minimum").get("width"))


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

    buttons = ("pf1_attackcheck_open", "pf1ad_damage_link_open", "pf1rm_link")
    if not cast and "pf1rm_link" in seen:
        # Native helper side margins (10) plus the framed subwindow (15).
        minimum = RESOURCE_WIDTH - 2 * (10 + 15)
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
        origin = seen[row].find("anchored")
        assert origin.get("width") == "0" and origin.find("right") is None
        x = stack(tools, int(origin.find("left").get("offset")), row, "right")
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
    origin = fields["pf1at_map_fields"]
    assert origin.get("width") == "0" and origin.find("right") is None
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
    assert controls["pf1ad_weapon_row"].get("insertbefore") == "weaponlist"
    check_edge(anchors["pf1ad_weapon_row"], "top", "header_weapon", "bottom")
    # Link the resize callback doubles in native_resize.lua to actual template sizes.
    for key, width in {"pf1ad_pa": 66, "pf1ad_da": 66, "pf1ad_sneak": 158,
                       "pf1ad_add": 90, "pf1ad_settings": 65, "pf1rm_open": 84}.items():
        assert controls[key].tag == "button_text_sm"
        assert anchors[key].get("height") == "20" and int(anchors[key].get("width")) == width
    check_edge(anchors["weaponlist"], "top", "header_weapon", "bottom", "current")
    check_edge(anchors["pf1ad_routines"], "top", "weaponlist", "bottom")
    check_edge(anchors["spellclasslist"], "top", "weaponlist", "bottom", "current")
    for count in (1, 2):
        for order in permutations(("pf1ad_weapon_row", "extra"), count):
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
    for side, position, keys in (("left", "insidetopleft", ("pf1ad_pa", "pf1ad_da", "pf1ad_sneak")),
                                 ("right", "insidebottomright", ("pf1rm_open", "pf1ad_add"))):
        point = anchors["pf1ad_" + side]
        assert point.get("to") == "pf1ad_weapon_row" and point.get("position") == position
        assert int(point.get("width")) == 0
        for key in keys:
            check_edge(anchors[key], side, "pf1ad_" + side, "right" if side == "left" else "left")
    assert controls["pf1rm_open"].get("insertbefore") == "weaponlist"
    assert not controls["pf1ad_add"].get("insertbefore")
    assert anchors["pf1ad_settings"].get("to") == "pf1ad_add"
    assert anchors["pf1ad_settings"].find("right").get("anchor") == "left"


def check_routines(templates, weapon):
    """Resolve native template widths and current cursors around the wrapping list."""
    xml = ET.parse("extensions/PF1-Auto-Damage/src/campaign/actions.xml")
    entry = xml.find("windowclass[@name='pf1ad_entry']/sheetdata")
    assert [c.get("name") for c in entry if c.get("name")] == [
        "idelete", "activatedetail", "name", "button_attack", "bonuses"]
    for key in ("activatedetail", "button_attack"):
        icon = weapon.find(f"sheetdata/*[@name='{key}']/icon")
        assert entry.find(f"*[@name='{key}']/icon").attrib == icon.attrib
    grid = entry.find("windowlist")
    cell = int(grid.find("columns").get("width"))
    assert grid.find("columns").get("dynamic") == "true" and grid.find("noscroll") is not None
    size = xml.find("windowclass[@name='pf1ad_bonus']/sizelimits/minimum")
    assert int(size.get("width")) == cell
    bonus = xml.find("windowclass[@name='pf1ad_bonus']/sheetdata/simplenumberc")
    assert bonus.find("displaysign") is not None and bonus.find("readonly") is not None
    native = weapon.find("sheetdata/*[@name='attackview']/frame")
    assert bonus.find("frame").get("name") == native.get("name")
    assert xml.find("windowclass[@name='pf1ad_effect_editor']") is None
    settings = xml.find("windowclass[@name='pf1ad_character']/sheetdata")
    for key, feat in (("pa", "Power Attack"), ("da", "Deadly Aim")):
        switch = settings.find(f"buttonc_checkbox[@name='{key}custom']")
        assert switch.find("anchored").get("to") == key + "_name"
        assert switch.find("tooltip").get("text") and "toggleFormula" in switch.findtext("script")
        for kind in ("attack", "damage"):
            field = settings.find(f"stringcontrol[@name='{key}{kind}']")
            assert field.find("readonly") is not None and field.find("disabled") is None
            assert f"standard Pathfinder {feat} formula" in field.find("tooltip").get("text")
    for width, scale, locked in product((300, 460, 720), (.75, 1, 1.25, 1.5, 2), (False, True)):
        cursor = {"left": 0, "right": width}
        for c in entry:
            if not c.get("name") or c == grid or locked and c.get("name") == "idelete":
                continue
            base = templates[c.tag]
            a = base.find("anchored")
            side = a.get("to").removesuffix("anchor")
            edge = a.find(side)
            assert edge.get("relation") == "relative"
            field_width = c.find("anchored")
            while field_width is None or field_width.get("width") is None:
                base = templates[base.tag]
                field_width = base.find("anchored")
            sign = 1 if side == "left" else -1
            start = cursor[side] + int(edge.get("offset"))
            end = start + sign * int(field_width.get("width"))
            assert 0 <= min(start, end) < max(start, end) <= width
            cursor[side] = end + int(edge.get("postoffset"))
        for side in cursor:
            check_edge(grid.find("anchored"), side, side + "anchor", side, "current")
            cursor[side] += int(grid.find("anchored/" + side).get("offset"))
        columns = (cursor["right"] - cursor["left"]) // cell
        assert columns >= 1
        if width == 460 and not locked:
            assert cursor == {"left": 193, "right": 431}
        for count in (1, 4, 12, 40):
            rows = (count + columns - 1) // columns
            for i in range(count):
                y, x = divmod(i, columns)
                assert round((cursor["left"] + (x + 1) * cell) * scale) <= round(cursor["right"] * scale)
                assert y < rows
            if count == 12 and not locked:
                assert rows == {300: 6, 460: 2, 720: 1}[width]
            if count == 40:
                assert rows > 1
    builder = xml.find("windowclass[@name='pf1ad_compact']/sheetdata")
    components = builder.find("windowlist")
    left, _, width, _ = map(int, components.findtext("bounds").split(","))
    cells = xml.find("windowclass[@name='pf1ad_compact_row']/sheetdata")
    assert cells[0].tag == "stringcontrol" and cells[0].find("readonly") is not None
    assert cells[1].get("name") == "weapon"
    end = 0
    for index, c in enumerate(cells):
        if c.get("name") == "extra_options":
            # Auto Damage 1.9 attaches the link editor to the Extra Damage button.
            anchor = c.find("anchored")
            assert anchor.get("to") == cells[index - 1].get("name") == "extra"
            assert anchor.get("position") == "righthigh"
            dx, dy = map(int, anchor.get("offset").split(","))
            assert dy == 0 and int(anchor.get("height")) == 25
            x, w = end + dx, int(anchor.get("width"))
        else:
            x, _, w, _ = map(int, c.findtext("bounds").split(","))
        assert end <= x and x + w <= width
        end = x + w
    assert int(builder.find("*[@name='number_heading']/bounds").text.split(",")[0]) == left + 2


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
