-- Use the same ordering as the builder, independent of repetitions or Haste.
local orderPath
function renumber()
    if not orderPath then return end
    local positions = {}
    local rows = PF1AutoDamageBuilder.rows(window.getDatabaseNode(), "components")
    for i, node in PF1AutoDamageRecords.ordered(rows) do
        positions[DB.getPath(node)] = i
    end
    for _, row in pairs(getWindows()) do
        local node = row.getDatabaseNode()
        local index = node and positions[DB.getPath(node)]
        if index and row.attack_number.getValue() ~= tostring(index) then
            row.attack_number.setValue(tostring(index))
        end
    end
end

function onListChanged()
    renumber()
end

function onInit()
    orderPath = DB.getPath(window.getDatabaseNode(), "components.*.order")
    DB.addHandler(orderPath, "onUpdate", renumber)
    renumber()
end

function onClose()
    DB.removeHandler(orderPath, "onUpdate", renumber)
    orderPath = nil
end
