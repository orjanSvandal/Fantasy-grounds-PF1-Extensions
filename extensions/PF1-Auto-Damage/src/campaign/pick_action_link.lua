-- Filter the same actor-local choices used to validate a saved link. Rows
-- keep their record references even when display labels are identical.
local fAccept, sQuery, sKind, nLevel
local tKinds = { Weapons = "weapon", ["Spells & abilities"] = "spell" }

function loadLinks(options, callback)
    local levels, known, labels = {}, {}, {}
    for _, item in ipairs(options) do
        if item.level and not known[item.level] then
            known[item.level] = true
            levels[#levels + 1] = item.level
        end
        if item.value ~= "roll" then
            local label, index = item.label, 2
            while labels[label] do
                label, index = item.label .. " (" .. index .. ")", index + 1
            end
            labels[label] = true
            local row = matches.createWindow()
            if row then row.loadLink(item, label) end
        end
    end
    table.sort(levels)
    local levelLabels = { "Any level" }
    for _, value in ipairs(levels) do levelLabels[#levelLabels + 1] = "Level " .. value end
    kind_filter.addItems({ "All actions", "Weapons", "Spells & abilities" })
    kind_filter.setValue("All actions")
    level_filter.addItems(levelLabels)
    level_filter.setValue("Any level")
    fAccept = callback
    filterLinks()
    search.setFocus()
end

function filterLinks()
    if not fAccept then return end
    sQuery = search.getValue():lower():match("^%s*(.-)%s*$")
    sKind = tKinds[kind_filter.getValue()]
    nLevel = sKind ~= "weapon" and tonumber(level_filter.getValue():match("^Level (%d+)$")) or nil
    level_filter.setVisible(sKind ~= "weapon")
    matches.applyFilter(true)
    status.setValue(#matches.getWindows(true) == 0 and "No matching actions" or "")
end

function matchLink(item)
    if not item or not sQuery then return true end
    if not item.label:lower():find(sQuery, 1, true) then return false end
    if not item.kind then return true end
    return (not sKind or sKind == item.kind) and (not nLevel or nLevel == item.level)
end

function selectLink(item)
    if not item or not fAccept then return end
    local callback = fAccept
    close()
    callback(item)
end
