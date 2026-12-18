-- Knit Wits: a line on item tooltips with the guild members who can make it.
local _, ns = ...
local L = ns.L

local MAX_NAMES = 5

local function AddLines(tooltip, itemID)
    if not ns.db or not ns.db.opts.tooltip or not itemID or ns.IsSecret(itemID) then
        return
    end
    local crafters = ns.Directory.CraftersOfItem(itemID)
    if not crafters or #crafters == 0 then
        return
    end
    local shown = {}
    for i = 1, math.min(MAX_NAMES, #crafters) do
        local full = crafters[i]
        local text = ns.ClassColor(ns.classOf[full]) .. ns.ShortName(full) .. "|r"
        if ns.online[full] then
            text = text .. " |cff20ff20(" .. L.ONLINE .. ")|r"
        end
        shown[i] = text
    end
    local line = table.concat(shown, ", ")
    if #crafters > MAX_NAMES then
        line = line .. " " .. L.MORE:format(#crafters - MAX_NAMES)
    end
    tooltip:AddLine(" ")
    tooltip:AddLine("|cffd39ef0" .. L.TT_CRAFTERS .. "|r")
    tooltip:AddLine(line, 1, 1, 1, true)
    ns.Directory.AddReagentLines(tooltip, ns.Directory.RecipeOfItem(itemID), L)
end

if TooltipDataProcessor and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
        if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then
            return
        end
        if data and not ns.IsSecret(data.id) then
            AddLines(tooltip, data.id)
        end
    end)
end
