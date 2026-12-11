local name, addon = ...
local arrowPath = "Interface\\AddOns\\" .. name .. "\\Arrow.tga"
local coinPath = "Interface\\AddOns\\" .. name .. "\\Coin.tga"
local rewardBadgeSize, rewardBadgeOutset = 20, 1
local settings, ready, refreshQueued
local tracked = setmetatable({}, { __mode = "k" })
local hooked = setmetatable({}, { __mode = "k" })
local arrows = setmetatable({}, { __mode = "k" })
local coins = setmetatable({}, { __mode = "k" })
local quests = setmetatable({}, { __mode = "k" })
local itemTooltips = setmetatable({}, { __mode = "k" })
local widgetHosts = setmetatable({}, { __mode = "k" })
local bagAPIs = {}
local questHooked
local restoreTooltipRegistration = ForeverLevelingBiS_API and addon.FilterFLBTooltipRegistration()

local function active()
    local api = ForeverLevelingBiS_API
    return ready and settings.arrows and api and (api.version or 0) >= 5
end

local function newArrow(button, anchor, corner, outset)
    local frame = CreateFrame("Frame", nil, button)
    local size = outset and rewardBadgeSize or 22
    frame:SetSize(size, size)
    frame:SetFrameLevel(button:GetFrameLevel() + 5)
    if corner then
        local offset = outset or 0
        frame:SetPoint(corner, anchor, corner, -offset, offset)
    end
    local icon = frame:CreateTexture(nil, "OVERLAY")
    icon:SetAllPoints()
    icon:SetTexture(arrowPath)
    frame.icon = icon
    return frame
end

local function paint(button, link, quest)
    local arrow = arrows[button]
    if not active() then
        if arrow then arrow:Hide() end
        return
    end
    if not quest then addon.MuteBagMarkers(button) end
    local red, green, blue = addon.UpgradeColor(addon.Compare(link, not quest))
    if not red then
        if arrow then arrow:Hide() end
        return
    end
    if not arrow then
        arrow = newArrow(button, quest and button.Icon or button, "TOPLEFT", quest and rewardBadgeOutset)
        arrows[button] = arrow
    end
    arrow.icon:SetVertexColor(red, green, blue)
    arrow:Show()
end

local function container(button)
    local bag = button.GetBagID and button:GetBagID() or button:GetParent():GetID()
    local slot = button:GetID()
    local link = bag and slot and C_Container.GetContainerItemLink(bag, slot)
    paint(button, link)
end

local function containerItems(frame)
    if not frame:IsVisible() then return end
    if frame.EnumerateValidItems then
        for _, button in frame:EnumerateValidItems() do container(button) end
    else
        for _, button in ipairs(frame.Items or {}) do
            if button:IsShown() then container(button) end
        end
    end
end

local function showCoin(button, show)
    local coin = coins[button]
    if show and not coin then
        coin = CreateFrame("Frame", nil, button)
        coin:SetSize(rewardBadgeSize, rewardBadgeSize)
        coin:SetPoint("TOPRIGHT", button.Icon or button, "TOPRIGHT", rewardBadgeOutset, rewardBadgeOutset)
        coin:SetFrameLevel(button:GetFrameLevel() + 5)
        local icon = coin:CreateTexture(nil, "OVERLAY")
        icon:SetPoint("TOPLEFT", coin, "TOPLEFT", 1, -1)
        icon:SetPoint("BOTTOMRIGHT", coin, "BOTTOMRIGHT", -1, 1)
        icon:SetTexture(coinPath)
        coins[button] = coin
    end
    if coin then coin:SetShown(show) end
end

local function choiceSellValue(fromLog, index, link)
    local name, _, count, itemID
    if fromLog and GetQuestLogChoiceInfo then
        name, _, count, _, _, itemID = GetQuestLogChoiceInfo(index)
    elseif not fromLog then
        name, _, count, _, _, itemID = GetQuestItemInfo("choice", index)
    end
    if not name or not (link or itemID) then return end
    local price = select(11, C_Item.GetItemInfo(link or itemID))
    if type(price) == "number" then return price * math.max(count or 1, 1) end
end

local function questItems(frame, fromLog)
    if not frame:IsVisible() then return end
    local getLink = fromLog and GetQuestLogItemLink or GetQuestItemLink
    local choices, highest, complete = {}, 0, true
    for _, button in pairs(frame.RewardButtons or {}) do
        showCoin(button, false)
        if button:IsShown() and (button.type == "choice" or button.type == "reward")
            and (button.objectType == nil or button.objectType == "item") then
            local link = getLink and getLink(button.type, button:GetID())
            addon.HideFLBQuestOverlay(button)
            addon.HidePolestarQuestOverlay(button)
            paint(button, link, true)
            if button.type == "choice" then
                local value = choiceSellValue(fromLog, button:GetID(), link)
                choices[#choices + 1] = {button = button, value = value}
                if value then highest = math.max(highest, value) else complete = false end
            end
        elseif arrows[button] then
            arrows[button]:Hide()
        end
    end
    if complete and #choices > 1 and highest > 0 then
        for _, choice in ipairs(choices) do
            if choice.value == highest then showCoin(choice.button, true) end
        end
    end
end

local function questDisplay(_, _, _, _, mapView)
    local frame = QuestInfoFrame and QuestInfoFrame.rewardsFrame
        or (mapView and MapQuestInfoRewardsFrame or QuestInfoRewardsFrame)
    if not frame then return end
    local fromLog = QuestInfoFrame and QuestInfoFrame.questLog and true or false
    quests[frame] = fromLog
    questItems(frame, fromLog)
end

local scan, scanQuests
local lateQueued

-- FLB can draw its marks after ours, some on a 0.1 s delay. Look once more
-- shortly after a repaint instead of polling all the time.
local function scanLater()
    if lateQueued then return end
    lateQueued = true
    C_Timer.After(0.2, function()
        lateQueued = false
        if active() then scan() else scanQuests() end
    end)
end

local function hookContainer(frame)
    if not frame or hooked[frame] or not frame.UpdateItems then return end
    hooked[frame] = true
    local function repaint(self)
        containerItems(self)
        scanLater()
    end
    hooksecurefunc(frame, "UpdateItems", repaint)
    frame:HookScript("OnShow", repaint)
end

local function eachContainer(callback)
    local frames = ContainerFrameContainer and ContainerFrameContainer.ContainerFrames
    local seen = {}
    for _, frame in pairs(frames or {}) do
        seen[frame] = true
        callback(frame)
    end
    for index = 1, NUM_CONTAINER_FRAMES or 13 do
        local frame = _G["ContainerFrame" .. index]
        if frame and not seen[frame] then callback(frame) end
    end
    if ContainerFrameCombinedBags and not seen[ContainerFrameCombinedBags] then
        callback(ContainerFrameCombinedBags)
    end
end

local function bagnon(button, bags)
    local owner = button.GetOwner and button:GetOwner()
    local ours = not owner or owner == bags.player or owner == bags.guild
    paint(button, ours and button.info and button.info.hyperlink)
end

local function attachBagnon(bags)
    local class = bags and bags.Item
    if not class or hooked[class] or type(class.Bind) ~= "function" then return end
    hooked[class] = true
    local function attach(button)
        if type(button) ~= "table" or hooked[button] or type(button.Update) ~= "function" then return end
        hooked[button] = true
        tracked[button] = function() bagnon(button, bags) end
        hooksecurefunc(button, "Update", function()
            tracked[button]()
            scanLater()
        end)
        if button:IsVisible() then tracked[button]() end
    end
    hooksecurefunc(class, "Bind", function(_, button) attach(button) end)
    for _, subclass in pairs({class, bags.ContainerItem, bags.VaultItem, bags.GuildItem}) do
        for key, value in pairs(rawget(subclass, "__frames") or {}) do
            attach(type(key) == "table" and key or value)
        end
    end
end

local function hookCornerWidgets(bags, listRows)
    local api = bags and bags.API
    if not api or not api.RegisterCornerWidget or hooked[api] then return end
    hooked[api] = true
    bagAPIs[api] = bags.Constants and bags.Constants.RefreshReason
    if not bagAPIs[api] then bagAPIs[api] = false end
    api.RegisterCornerWidget("Simple Gear Compare", "simple_gear_compare", function(widget, details)
        if not widget or not active() then return false end
        local host = widget:GetParent()
        widgetHosts[host] = api
        scanLater()
        addon.MuteBagMarkers(host)
        local red, green, blue = addon.UpgradeColor(addon.Compare(details and details.itemLink, true))
        if not red then return false end
        widget.icon:SetVertexColor(red, green, blue)
        return true
    end, function(button)
        return newArrow(button)
    end, {corner = "top_left", priority = 1}, nil, listRows and {listRows = true} or nil)
end

local function installHooks()
    addon.HookPolestarBags(active)
    addon.HookPolestarRewards()
    eachContainer(hookContainer)
    attachBagnon(Bagnon)
    attachBagnon(Bagnonium)
    hookCornerWidgets(Baganator)
    hookCornerWidgets(BagSmith, true)
    if EUI_Bags and EUI_Bags.RegisterItemOverlayIcon and not hooked[EUI_Bags] then
        hooked[EUI_Bags] = true
        EUI_Bags.RegisterItemOverlayIcon(name, function(button, data)
            local link = data and data.itemLink
            if not link and data and data.bag and data.slot and data.slot > 0 then
                link = C_Container.GetContainerItemLink(data.bag, data.slot)
            end
            tracked[button] = function() paint(button, link, false) end
            tracked[button]()
            scanLater()
        end)
    end
    if not questHooked and type(QuestInfo_Display) == "function" then
        questHooked = true
        hooksecurefunc("QuestInfo_Display", function(...)
            questDisplay(...)
            scanLater()
        end)
        if type(QuestInfoItem_OnClick) == "function" then
            hooksecurefunc("QuestInfoItem_OnClick", scanLater)
        end
    end
end

function scanQuests()
    for frame, fromLog in pairs(quests) do questItems(frame, fromLog) end
    local current = QuestInfoFrame and QuestInfoFrame.rewardsFrame or QuestInfoRewardsFrame
    if current and quests[current] == nil then
        questItems(current, QuestInfoFrame and QuestInfoFrame.questLog)
    end
end

function scan()
    eachContainer(containerItems)
    for button, update in pairs(tracked) do
        if button:IsVisible() then update() end
    end
    scanQuests()
    if active() then
        for host, api in pairs(widgetHosts) do
            if host:IsVisible() and (not api.IsCornerWidgetActive
                or api.IsCornerWidgetActive("simple_gear_compare")) then
                addon.MuteBagMarkers(host)
            end
        end
    end
end

local function refresh()
    if settings then addon.DisableFLBBagArrows(settings) end
    addon.ResetScores()
    if refreshQueued then return end
    refreshQueued = true
    C_Timer.After(0, function()
        refreshQueued = false
        scan()
        scanLater()
        for api, reasons in pairs(bagAPIs) do
            if api.RequestItemButtonsRefresh then
                if reasons and reasons.ItemWidgets then
                    api.RequestItemButtonsRefresh({reasons.ItemWidgets})
                else
                    api.RequestItemButtonsRefresh()
                end
            end
        end
    end)
end

local function weightLine(label, total, delta, equipped)
    if equipped then return ("%s %+.1f"):format(label, total) end
    local rounded = delta and tonumber(("%.1f"):format(delta))
    local color = rounded and (rounded > 0 and GREEN_FONT_COLOR or rounded < 0 and RED_FONT_COLOR)
        or HIGHLIGHT_FONT_COLOR
    local change = rounded and (rounded == 0 and "0.0" or ("%+.1f"):format(rounded)) or "—"
    return ("%s %+.1f %s"):format(label, total, color:WrapTextInColorCode("(" .. change .. ")"))
end

local function readable(value, kind)
    return type(value) == kind and not (issecretvalue and issecretvalue(value))
end

local function tooltipItemLink(tip, data, info)
    local link = data and data.hyperlink
    if readable(link, "string") then return link end
    local guid = data and data.guid
    if not readable(guid, "string") then guid = data and data.itemGUID end
    if readable(guid, "string") and C_Item.GetItemLinkByGUID then
        local ok, itemLink = pcall(C_Item.GetItemLinkByGUID, guid)
        if ok and readable(itemLink, "string") then return itemLink end
    end
    if info and info.getterName == "GetInventoryItem" then
        local args = info.getterArgs
        local unit, slot = args and args[1], args and args[2]
        if readable(unit, "string") and readable(slot, "number") then
            link = GetInventoryItemLink(unit, slot)
            if readable(link, "string") then return link end
        end
    end
    if tip.GetItem then
        local _, displayed = tip:GetItem()
        if readable(displayed, "string") then return displayed end
    end
    if data and readable(data.id, "number") then return select(2, C_Item.GetItemInfo(data.id)) end
end

local function drawItemTooltip(tip, data, link, equipped, comparison, carried)
    local result = addon.DescribeItem(link, equipped, carried)
    if not result then return end
    if itemTooltips[tip] == link then return end
    local rank, cannotWear, fromFLB
    if result.showRank or result.weapon then
        rank, cannotWear, fromFLB = addon.ReadFLBStanding(tip, data, addon.GetComparisonLevel(), comparison and link)
    end
    if result.weapon and (cannotWear or not fromFLB and not addon.HasWeaponComparison(link)) then return end
    local spec = result.spec:gsub("|T.-|t", ""):gsub("|A.-|a", ""):match("^%s*(.-)%s*$")
    if result.icon then spec = ("|T%s:14:14:0:0|t %s"):format(result.icon, spec) end
    local korean = GetLocale() == "koKR"
    if result.showRank and rank then spec = spec .. "   " .. rank end
    itemTooltips[tip] = link
    tip:AddLine(" ")
    tip:AddLine(spec, 1, 1, 1)
    tip:AddLine(weightLine(korean and "가중치" or "Weight",
        result.raid, result.raidDelta, equipped), NORMAL_FONT_COLOR:GetRGB())
    return true
end

local function tooltip(tip, data)
    if not settings.tooltip or (tip.IsForbidden and tip:IsForbidden()) then return end
    addon.HideComparisonHints(tip)
    local shopping = tip.isShopping == true or tip == ShoppingTooltip1 or tip == ShoppingTooltip2
        or tip == ItemRefShoppingTooltip1 or tip == ItemRefShoppingTooltip2
    if shopping then
        local manager = TooltipComparisonManager
        local methods = Enum.TooltipComparisonMethod
        local method = manager and manager.compareInfo and manager.compareInfo.method
        local owner = manager and manager.tooltip
        if owner and owner.shoppingTooltips and tip == owner.shoppingTooltips[2] and method and methods
            and (method == methods.WithBagMainHandItem or method == methods.WithBagOffHandItem) then return end
    elseif tip ~= GameTooltip and tip ~= ItemRefTooltip then
        return
    end
    local info = tip.GetProcessingTooltipInfo and tip:GetProcessingTooltipInfo()
        or tip.GetPrimaryTooltipInfo and tip:GetPrimaryTooltipInfo()
    local unit = info and info.getterName == "GetInventoryItem" and info.getterArgs and info.getterArgs[1]
    local equipped = shopping or readable(unit, "string")
        and (unit == "player" or UnitIsUnit and UnitIsUnit(unit, "player"))
    local carried = info and info.getterName == "GetBagItem"
    drawItemTooltip(tip, data, tooltipItemLink(tip, data, info), equipped, shopping, carried)
end

local events = CreateFrame("Frame")
for _, event in ipairs({"PLAYER_LOGIN", "ADDON_LOADED", "PLAYER_EQUIPMENT_CHANGED",
    "PLAYER_LEVEL_UP", "GET_ITEM_INFO_RECEIVED", "BAG_UPDATE_DELAYED",
    "QUEST_COMPLETE", "QUEST_FINISHED", "QUEST_LOG_UPDATE"}) do
    events:RegisterEvent(event)
end
events:SetScript("OnEvent", function(_, event, loadedAddon)
    if (event == "ADDON_LOADED" and loadedAddon == name) or event == "PLAYER_LOGIN" then
        if type(SimpleGearCompareSettings) ~= "table" then SimpleGearCompareSettings = {} end
        settings = SimpleGearCompareSettings
        if settings.tooltip == nil then settings.tooltip = true end
        if settings.arrows == nil then settings.arrows = true end
        addon.ApplyFLBCharacterPanelDefault(settings)
        addon.DisableFLBBagArrows(settings)
    end
    if event == "PLAYER_LOGIN" then
        local api = ForeverLevelingBiS_API
        if not api then
            print(GetLocale() == "koKR"
                and "Simple Gear Compare: 이 애드온을 사용하려면 Forever Leveling BiS(FLB)를 설치하고 활성화해야 합니다."
                or "Simple Gear Compare: Install and enable Forever Leveling BiS (FLB) to use this addon.")
            return
        end
        ready = true
        addon.InitMinimap(settings, function()
            refresh()
            for _, tip in pairs({GameTooltip, ItemRefTooltip, ShoppingTooltip1, ShoppingTooltip2,
                ItemRefShoppingTooltip1, ItemRefShoppingTooltip2}) do
                if tip:IsShown() and type(tip.RefreshData) == "function" then
                    tip:RefreshData()
                end
            end
        end)
        if api.OnChanged then api.OnChanged(refresh) end
        -- FLB registers its tooltip callback on its deferred login pass.
        C_Timer.After(0, function()
            TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, tooltip)
            for _, tip in pairs({GameTooltip, ItemRefTooltip, ShoppingTooltip1, ShoppingTooltip2,
                ItemRefShoppingTooltip1, ItemRefShoppingTooltip2}) do
                tip:HookScript("OnTooltipCleared", function(self)
                    itemTooltips[self] = nil
                end)
                hooksecurefunc(tip, "Show", function(self)
                    if settings.tooltip then
                        addon.HideComparisonHints(self)
                    end
                end)
            end
            if type(GameTooltip_ShowCompareItem) == "function" then
                hooksecurefunc("GameTooltip_ShowCompareItem", function(tip)
                    if not settings.tooltip then return end
                    for _, shopping in pairs((tip or GameTooltip).shoppingTooltips or {}) do
                        addon.HideComparisonHints(shopping)
                    end
                end)
            end
            local manager = TooltipComparisonManager
            if manager and type(manager.SetItemTooltip) == "function" then
                hooksecurefunc(manager, "SetItemTooltip", function(self, primary)
                    if not settings.tooltip then return end
                    local shopping = self.tooltip and self.tooltip.shoppingTooltips
                    local comparison = shopping and shopping[primary and 1 or 2]
                    if comparison then addon.HideComparisonHints(comparison) end
                end)
                if type(manager.AnchorShoppingTooltips) == "function" then
                    hooksecurefunc(manager, "AnchorShoppingTooltips", function(self)
                        if not settings.tooltip then return end
                        for _, shopping in pairs(self.tooltip and self.tooltip.shoppingTooltips or {}) do
                            addon.HideComparisonHints(shopping)
                        end
                    end)
                end
            end
        end)
        if restoreTooltipRegistration then C_Timer.After(2, restoreTooltipRegistration) end
    end
    if not ready then return end
    if event == "PLAYER_LOGIN" or event == "ADDON_LOADED" then installHooks() end
    if event == "PLAYER_LOGIN" then addon.RedrawPolestarBags() end
    -- Quest log changes are frequent and do not change any score.
    if event == "QUEST_LOG_UPDATE" then scanLater() else refresh() end
end)

SLASH_SIMPLEGEARCOMPARE1 = "/gc"
SlashCmdList.SIMPLEGEARCOMPARE = function(message)
    local command, argument = message:match("^%s*(%S+)%s*(.-)%s*$")
    if command == "tooltip" or command == "arrows" then
        settings[command] = not settings[command]
        if command == "tooltip" and not settings.tooltip then
            for _, tip in pairs({GameTooltip, ItemRefTooltip, ShoppingTooltip1, ShoppingTooltip2}) do
                addon.RestoreComparisonHints(tip)
                itemTooltips[tip] = nil
                if tip:IsShown() and type(tip.RefreshData) == "function" then
                    tip:RefreshData()
                end
            end
        end
        if command == "arrows" and not settings.arrows then
            for _, arrow in pairs(arrows) do arrow:Hide() end
            addon.RestoreMarkers()
        end
        if command == "arrows" then addon.RedrawPolestarBags() end
        refresh()
        print("Simple Gear Compare", command, settings[command] and "on" or "off")
    elseif command == "check" and argument ~= "" then
        local result = addon.Compare(argument)
        if result then
            local native = result.native and ("%+.2f"):format(result.native) or "—"
            local mode = "Current"
            print(("SGC %s | %s %d: %+.2f | FLB native %s"):format(
                result.spec, mode, addon.GetComparisonLevel(), result.raid, native))
        else
            print("Simple Gear Compare: no comparison available for that item.")
        end
    else
        print("Simple Gear Compare: /gc tooltip | /gc arrows | /gc check [item link]")
    end
end
