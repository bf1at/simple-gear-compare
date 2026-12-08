local _, addon = ...

local comparisonHints = setmetatable({}, { __mode = "k" })
local comparisonTooltips = setmetatable({}, { __mode = "k" })
local flbCaptureCleanup = setmetatable({}, { __mode = "k" })
local flbTooltipCallback

function addon.CallFLBAtLevel(level, callback, ...)
    local getUnitLevel = UnitLevel
    local simulate = level and getUnitLevel and getUnitLevel("player") ~= level
    local db = ForeverLevelingBiSDB
    local key = ForeverLevelingBiSChar and ForeverLevelingBiSChar.key
    local profile = db and db.chars and key and db.chars[key]
    local simulation = profile and profile.sim
    local savedLevel = simulation and simulation.level
    local maxLevel = db and db.tooltipMaxLevel
    if simulate then
        UnitLevel = function(unit, ...)
            if unit == "player" then
                local caller = debugstack(2, 1, 0):lower():gsub("\\", "/")
                if caller:find("/foreverlevelingbis/player.lua", 1, true) then return level end
            end
            return getUnitLevel(unit, ...)
        end
    end
    -- FLB applies these overrides after reading the player's level.
    if savedLevel then simulation.level = nil end
    if maxLevel == true then db.tooltipMaxLevel = nil end
    local ok, first, second = pcall(callback, ...)
    if maxLevel == true then db.tooltipMaxLevel = maxLevel end
    if savedLevel then simulation.level = savedLevel end
    if simulate then UnitLevel = getUnitLevel end
    return ok, first, second
end

function addon.ApplyFLBCharacterPanelDefault(settings)
    local flb = ForeverLevelingBiSDB
    if settings.flbCharacterPanelDefaultApplied or type(flb) ~= "table" then return end
    if flb.characterPanel == nil then flb.characterPanel = false end
    -- FLB represents switching the panel back on as nil. Remember the
    -- one-time default separately so nil is never reset on later logins.
    settings.flbCharacterPanelDefaultApplied = true
end

function addon.SelectFLBSpec(spec)
    local api = ForeverLevelingBiS_API
    local current, _, class
    if api then current, _, class = api.GetSpec() end
    if not class then return false end
    if spec == current then return true end
    local valid
    for _, option in ipairs(api.GetSpecs(class) or {}) do
        if option == spec then
            valid = true
            break
        end
    end
    if not valid then return false end

    -- FLB v5 exposes the tracked spec read-only. Keep its character profile
    -- as the single persisted selection and let FLB resolve the weapon setup.
    local saved = ForeverLevelingBiSDB
    local key = ForeverLevelingBiSChar and ForeverLevelingBiSChar.key
    local profile = saved and saved.chars and key and saved.chars[key]
    if type(profile) ~= "table" or (profile.class and profile.class ~= class) then return false end
    local previous, simulated = profile.spec, profile.sim and profile.sim.spec
    profile.spec = spec
    if profile.sim then profile.sim.spec = nil end
    if api.GetSpec() ~= spec then
        profile.spec = previous
        if profile.sim then profile.sim.spec = simulated end
        return false
    end
    local frame = ForeverLevelingBiSFrame
    if frame and frame:IsShown() then
        local redraw = frame:GetScript("OnShow")
        if redraw then redraw(frame) end
    end
    return true
end

function addon.FilterFLBTooltipRegistration()
    local processor = TooltipDataProcessor
    local item = Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item
    local register = processor and processor.AddTooltipPostCall
    if not item or type(register) ~= "function" or type(debugstack) ~= "function" then return end

    local intercept
    local function restore()
        if processor.AddTooltipPostCall == intercept then processor.AddTooltipPostCall = register end
    end
    intercept = function(kind, callback, ...)
        if kind == item then
            local caller = debugstack(2, 1, 0):lower():gsub("\\", "/")
            if caller:find("/foreverlevelingbis/tooltip.lua", 1, true) then
                flbTooltipCallback = callback
                restore()
                return
            end
        end
        return register(kind, callback, ...)
    end
    -- FLB installs its item-tooltip callback on its deferred login pass.
    processor.AddTooltipPostCall = intercept
    return restore
end

local function plainTooltipText(text)
    if type(text) ~= "string" or (issecretvalue and issecretvalue(text)) then return "" end
    return text:gsub("|T.-|t", ""):gsub("|A.-|a", "")
        :gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):match("^%s*(.-)%s*$")
end

function addon.ReadFLBStanding(tip, data, level, comparisonLink)
    if comparisonLink then tip = ItemRefTooltip or GameTooltip end
    if not flbTooltipCallback or type(tip) ~= "table" then return end
    local methods = {"GetName", "NumLines", "AddLine", "AddDoubleLine", "Show", "HookScript"}
    if comparisonLink then
        for _, method in ipairs({"GetItem", "GetPrimaryTooltipData", "GetPrimaryTooltipInfo", "GetOwner", "IsTooltipType"}) do
            methods[#methods + 1] = method
        end
    end
    local original, standings, lineCount, cannotWear = {}, {}, 0, false
    for _, method in ipairs(methods) do original[method] = rawget(tip, method) end

    local function capture(_, left, right)
        lineCount = lineCount + 1
        local label = plainTooltipText(left)
        local rank = plainTooltipText(right):match("^(#%d+)")
        if label == "Can't equip" or label == "착용 불가" then cannotWear = true end
        if label == "Best in slot" or label == "최고 장비" then rank = "#1" end
        if rank then
            -- FLB prints the rank itself in gray, and colors its standing
            -- (Best in slot or percent of best) by the actual tier.
            local color = label ~= "" and left:match("|c(%x%x%x%x%x%x%x%x)")
            local text = "BiS " .. rank
            standings[#standings + 1] = color and ("|c" .. color .. text .. "|r") or text
        end
    end

    -- FLB looks up the native line widgets by tooltip name before placing
    -- its panels. Capturing under an unused name keeps those panels off-screen.
    tip.GetName = function() return "SimpleGearCompareRankCapture" end
    tip.NumLines = function() return lineCount end
    tip.AddLine, tip.AddDoubleLine = capture, capture
    tip.Show = function() end
    tip.HookScript = function(_, event, handler)
        if event == "OnTooltipCleared" then flbCaptureCleanup[tip] = handler end
    end
    if comparisonLink then
        -- FLB's callback accepts only the two standard item tooltips.
        -- Give its capture host the equipped item's data for this call.
        local itemType = Enum.TooltipDataType.Item
        local itemData = {type = itemType, hyperlink = comparisonLink}
        tip.GetItem = function() return nil, comparisonLink end
        tip.GetPrimaryTooltipData = function() return itemData end
        tip.GetPrimaryTooltipInfo = function() return {tooltipData = itemData} end
        tip.GetOwner = function() end
        tip.IsTooltipType = function(_, kind) return kind == itemType end
    end
    local ok = addon.CallFLBAtLevel(level, flbTooltipCallback, tip, data)
    for _, method in ipairs(methods) do tip[method] = original[method] end
    -- The borrowed tooltip is not cleared when the equipped comparison
    -- refreshes. Clear only FLB's render state or it skips the same item.
    local cleanup = flbCaptureCleanup[tip]
    if cleanup then pcall(cleanup, tip) end
    if not ok or lineCount == 0 then return end
    return #standings > 0 and table.concat(standings, " / ") or nil, cannotWear, true
end

local function isComparisonHint(text)
    return type(text) == "string" and not (issecretvalue and issecretvalue(text))
        and (text == ITEM_COMPARISON_CYCLING_DISABLED_MSG_OFFHAND
            or text == ITEM_COMPARISON_CYCLING_DISABLED_MSG_MAINHAND)
end

function addon.FilterComparisonHintAtSource(manager, enabled)
    if not manager or type(manager.SetItemTooltip) ~= "function" then return end
    local setItemTooltip = manager.SetItemTooltip
    manager.SetItemTooltip = function(self, primary, ...)
        local shopping = self.tooltip and self.tooltip.shoppingTooltips
        local target = shopping and shopping[primary and 1 or 2]
        local items = self.compareInfo and self.compareInfo.additionalItems
        if not enabled() or not target or not items or #items < 2
            or (InCombatLockdown and InCombatLockdown()) then
            return setItemTooltip(self, primary, ...)
        end
        local blank = GameTooltip_AddBlankLinesToTooltip
        local highlight = GameTooltip_AddHighlightLine
        local disabled = GameTooltip_AddDisabledLine
        if not (blank and highlight and disabled) then return setItemTooltip(self, primary, ...) end

        -- The comparison footer adds one blank immediately after the stat
        -- deltas. Hold that blank until we know which text follows it.
        local sawDelta, pending
        local function flush()
            if pending then
                pending = nil
                blank(target, 1)
            end
        end
        GameTooltip_AddBlankLinesToTooltip = function(tooltip, count, ...)
            if tooltip == target then
                flush()
                if sawDelta and count == 1 then
                    pending = true
                    return
                end
            end
            return blank(tooltip, count, ...)
        end
        GameTooltip_AddHighlightLine = function(tooltip, ...)
            if tooltip == target then
                flush()
                sawDelta = true
            end
            return highlight(tooltip, ...)
        end
        GameTooltip_AddDisabledLine = function(tooltip, text, ...)
            if tooltip == target then
                if isComparisonHint(text) then
                    pending = nil
                    return
                end
                flush()
            end
            return disabled(tooltip, text, ...)
        end
        local ok, shown = pcall(setItemTooltip, self, primary, ...)
        GameTooltip_AddBlankLinesToTooltip = blank
        GameTooltip_AddHighlightLine = highlight
        GameTooltip_AddDisabledLine = disabled
        if not ok then error(shown, 0) end
        flush()
        return shown
    end
end

local function collapseRow(header, line)
    local path, size, flags = line:GetFont()
    if not path or not size or size <= 1 then return end
    for _, row in ipairs(header.rows) do
        if row.line == line then
            line:SetFont(path, 1, flags or "")
            return
        end
    end
    header.rows[#header.rows + 1] = {line = line, path = path, size = size, flags = flags or ""}
    line:SetFont(path, 1, flags or "")
end

local function readableText(line)
    local text = line and line:GetText()
    if issecretvalue and issecretvalue(text) then return end
    if type(text) == "string" then return text end
end

function addon.RestoreComparisonHints(tooltip)
    local hints = comparisonHints[tooltip]
    if not hints then return end
    for _, hint in pairs(hints.rows) do
        if hint.line:GetAlpha() == 0 then hint.line:SetAlpha(hint.alpha) end
        hint.line:SetHeight(0)
        if hint.spacer then hint.spacer:SetHeight(0) end
        for _, row in ipairs(hint.rows) do
            local _, size = row.line:GetFont()
            if size == 1 then row.line:SetFont(row.path, row.size, row.flags) end
        end
    end
    local height = hints.trimmedHeight and tooltip:GetHeight()
    if height and not (issecretvalue and issecretvalue(height))
        and math.abs(height - hints.trimmedHeight) < 1 then
        tooltip:SetHeight(hints.originalHeight)
    end
    comparisonHints[tooltip] = nil
end

local function comparisonLine(tooltip, index, right)
    local getter = right and tooltip.GetRightLine or not right and tooltip.GetLeftLine
    local name = tooltip:GetName()
    return getter and getter(tooltip, index)
        or name and _G[name .. (right and "TextRight" or "TextLeft") .. index]
end

local function emptyComparisonLine(tooltip, index)
    for _, side in ipairs({false, true}) do
        local text = readableText(comparisonLine(tooltip, index, side))
        if text and text:find("%S") then return false end
    end
    return true
end

function addon.FitComparisonTooltip(tooltip)
    local hints = comparisonHints[tooltip]
    if not hints or not hints.lastContent or not tooltip:IsShown() then return end
    for index = hints.lastContent + 1, tooltip:NumLines() do
        if not emptyComparisonLine(tooltip, index) then return end
    end
    local last = comparisonLine(tooltip, hints.lastContent)
    local top, bottom = tooltip:GetTop(), last and last:GetBottom()
    if not top or not bottom then return end
    if issecretvalue and (issecretvalue(top) or issecretvalue(bottom)) then return end
    local wanted = top - bottom + 8
    local height = tooltip:GetHeight()
    if issecretvalue and issecretvalue(height) then return end
    if wanted > 0 and wanted < height - 1 then
        hints.originalHeight = hints.originalHeight or height
        hints.trimmedHeight = wanted
        tooltip:SetHeight(wanted)
    end
end

function addon.HideComparisonHints(tooltip)
    local name = tooltip:GetName()
    if not name and not tooltip.GetLeftLine then return end
    local hints = comparisonHints[tooltip]
    for index = 1, tooltip:NumLines() do
        local line = comparisonLine(tooltip, index)
        local text = readableText(line)
        if text then
            if isComparisonHint(text) then
                if not comparisonTooltips[tooltip] then
                    comparisonTooltips[tooltip] = true
                    tooltip:HookScript("OnTooltipCleared", addon.RestoreComparisonHints)
                end
                if not hints then
                    hints = {rows = {}}
                    comparisonHints[tooltip] = hints
                end
                local hint = hints.rows[line] or {line = line, alpha = line:GetAlpha(), rows = {}}
                hints.rows[line] = hint
                line:SetAlpha(0)
                line:SetText("")
                collapseRow(hint, line)
                line:SetHeight(1)
                local last = index - 1
                while last > 1 and emptyComparisonLine(tooltip, last) do last = last - 1 end
                if last < index - 1 then
                    local spacer = comparisonLine(tooltip, index - 1)
                    if spacer then
                        hint.spacer = spacer
                        spacer:SetText("")
                        collapseRow(hint, spacer)
                        spacer:SetHeight(1)
                    end
                end
                if last > 0 then hints.lastContent = last end
            end
        end
    end
    addon.FitComparisonTooltip(tooltip)
end

-- UI adapters for the installed layouts. Keep these separate from scoring.
local muted = setmetatable({}, { __mode = "k" })

local function mute(region)
    if not region or not region.GetAlpha then return end
    local alpha = region:GetAlpha()
    if alpha == 0 then return end
    muted[region] = alpha
    region:SetAlpha(0)
end

function addon.RestoreMarkers()
    for region, alpha in pairs(muted) do
        if region:GetAlpha() == 0 then region:SetAlpha(alpha) end
        muted[region] = nil
    end
end

local function isPolestarArrow(region)
    if not region or not region.GetTexture then return false end
    local path = region:GetTexture()
    return type(path) == "string"
        and path:lower():gsub("/", "\\"):find("\\polestar\\media\\ui\\qol-upgrade", 1, true) ~= nil
end

local function isFLBBagArrow(frame)
    -- FLB's glow and animated art have separate hosts. WoW can return a
    -- numeric texture ID even when the addon supplied a file path.
    local glow, art, arrow = frame.glow, frame.art, frame.arrow
    return glow and art and arrow and glow.GetParent and art.GetParent and arrow.GetParent
        and glow:GetParent() == frame and art:GetParent() == frame and arrow:GetParent() == art
end

function addon.MuteBagMarkers(button)
    for _, host in ipairs(button._textOverlay and {button, button._textOverlay} or {button}) do
        for _, region in ipairs({host:GetRegions()}) do
            if isPolestarArrow(region) then mute(region) end
        end
        for _, child in ipairs({host:GetChildren()}) do
            if isFLBBagArrow(child) then mute(child) end
        end
    end
end

function addon.HidePolestarQuestOverlay(button)
    for _, child in ipairs({button:GetChildren()}) do
        if child.Badge and child.Coin and child.Ring and child.Key and child:GetAlpha() ~= 0 then
            child:SetAlpha(0)
        end
    end
end

function addon.HideFLBQuestOverlay(button)
    for _, child in ipairs({button:GetChildren()}) do
        local mark = child.mark
        if child.fill and child.coin and child.edges and child.tag and mark and mark.arrowFrame
            and mark.specFrame and mark.anims and mark.GetParent and mark:GetParent() == child then
            -- This parent owns only FLB's visuals. Keep it transparent for the
            -- session so later Show calls cannot bring back its children.
            if child:GetAlpha() ~= 0 then child:SetAlpha(0) end
        end
    end
end

local polestarRewards
local polestarBagWrapper

function addon.HookPolestarBags(active)
    local bags = Polestar and Polestar.Gear and Polestar.Gear.Bags
    local judge = bags and bags.IsUpgrade
    if type(judge) ~= "function" or judge == polestarBagWrapper then return end
    -- This predicate is used by Polestar's bag painters and corner widgets.
    -- Its reward ranking and automatic selection use Gear.IsUpgrade instead.
    polestarBagWrapper = function(...)
        if active() then return false end
        return judge(...)
    end
    bags.IsUpgrade = polestarBagWrapper
end

function addon.RedrawPolestarBags()
    local bags = Polestar and Polestar.Gear and Polestar.Gear.Bags
    if bags and bags.Redraw then bags.Redraw() end
end

function addon.HookPolestarRewards()
    local rewards = Polestar and Polestar.QoL and Polestar.QoL.Rewards
    if not rewards or rewards == polestarRewards or type(rewards.Mark) ~= "function" then return end
    polestarRewards = rewards
    hooksecurefunc(rewards, "Mark", function()
        local scored = rewards.ScoredLine and rewards.ScoredLine()
        if scored and scored:GetAlpha() ~= 0 then scored:SetAlpha(0) end
        local frame = QuestInfoFrame and QuestInfoFrame.rewardsFrame or QuestInfoRewardsFrame
        if not frame then return end
        for _, button in pairs(frame.RewardButtons or {}) do
            if button:IsShown() and button.type == "choice" then addon.HidePolestarQuestOverlay(button) end
        end
    end)
end
