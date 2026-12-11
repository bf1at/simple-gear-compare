local _, addon = ...

local koreanLabels = {
    arms = "무기", fury = "분노", protection = "방어", holy = "신성", retribution = "징벌",
    beastmastery = "야수", marksmanship = "사격", survival = "생존 (원거리)", survivalmelee = "생존 (근접)",
    assassination = "암살", combat = "전투", subtlety = "잠행",
    discipline = "수양", shadow = "암흑", elemental = "정기", enhancement = "고양", restoration = "복원",
    arcane = "비전", fire = "화염", frost = "냉기", affliction = "고통", demonology = "악마", destruction = "파괴",
    balance = "조화", feral = "야성 (표범)", bear = "야성 (곰)",
}

local englishLabels = {
    beastmastery = "Beast Mastery", survival = "Survival (Ranged)", survivalmelee = "Survival (Melee)",
    feral = "Feral (Cat)", bear = "Feral (Bear)",
}

local function specLabel(spec, class)
    if GetLocale() == "koKR" then
        if spec == "protection" and class == "PALADIN" then return "보호" end
        if spec == "restoration" and class == "DRUID" then return "회복" end
        if koreanLabels[spec] then return koreanLabels[spec] end
    end
    return englishLabels[spec] or spec:sub(1, 1):upper() .. spec:sub(2)
end

local function selectSpec(spec, refresh)
    if addon.SelectFLBSpec(spec) then
        refresh()
    else
        print(GetLocale() == "koKR" and "Simple Gear Compare: FLB 전문화를 변경할 수 없습니다."
            or "Simple Gear Compare: Could not change the FLB specialization.")
    end
end

function addon.InitMinimap(settings, refresh)
    if not (Minimap and MenuUtil and MenuUtil.CreateContextMenu) then return end

    local button = CreateFrame("Button", "LibDBIcon10_SimpleGearCompare", Minimap)
    button:SetSize(31, 31)
    button:SetFrameLevel(Minimap:GetFrameLevel() + 8)
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER", 1, -1)
    icon:SetTexture("Interface\\AddOns\\SimpleGearCompare\\Icon")
    button.icon = icon
    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetPoint("TOPLEFT")
    border:SetSize(53, 53)

    local function position(angle)
        local radians = math.rad(angle)
        button:ClearAllPoints()
        button:SetPoint("CENTER", Minimap, "CENTER", math.cos(radians) * (Minimap:GetWidth() / 2 + 5),
            math.sin(radians) * (Minimap:GetHeight() / 2 + 5))
    end
    position(tonumber(settings.minimapAngle) or 315)

    local function closeMenu()
        local manager = Menu.GetManager()
        local menu = manager:GetOpenMenu()
        if not menu or menu:GetOwnerRegion() ~= button then return false end
        manager:CloseMenu(menu)
        return true
    end

    -- Let the button handle closing its menu on click instead of closing it
    -- on the global mouse-down event and reopening it on mouse-up.
    function button:HandlesGlobalMouseEvent(mouseButton, event)
        return event == "GLOBAL_MOUSE_DOWN" and (mouseButton == "LeftButton" or mouseButton == "RightButton")
    end

    local dragged
    button:SetScript("OnMouseDown", function() dragged = false end)
    button:SetScript("OnClick", function(self)
        if dragged or closeMenu() then return end
        local api = ForeverLevelingBiS_API
        if not api then return end
        local _, _, class = api.GetSpec()
        if not class then return end
        MenuUtil.CreateContextMenu(self, function(_, menu)
            local korean = GetLocale() == "koKR"
            -- Temporarily disabled: leveling/raid choice (needs level support in the FLB API).
            -- local function isMode(mode)
                -- return (settings.mode or "raid") == mode
            -- end
            -- local function selectMode(mode)
                -- if isMode(mode) then return end
                -- settings.mode = mode
                -- refresh()
            -- end
            -- menu:CreateRadio(korean and "레벨링" or "Leveling", isMode, selectMode, "leveling")
            -- menu:CreateRadio(korean and "레이드" or "Raid", isMode, selectMode, "raid")
            -- menu:CreateDivider()
            for _, spec in ipairs(api.GetSpecs(class) or {}) do
                menu:CreateRadio(specLabel(spec, class), function(option)
                    return api.GetSpec() == option
                end, function(option)
                    selectSpec(option, refresh)
                end, spec)
            end
        end)
    end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Simple Gear Compare")
        local api = ForeverLevelingBiS_API
        if api then
            local spec, _, class = api.GetSpec()
            if spec then GameTooltip:AddLine(specLabel(spec, class), 1, 1, 1) end
        end
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)
    local function stopDrag(self) self:SetScript("OnUpdate", nil) end
    button:SetScript("OnDragStart", function(self)
        if self:GetParent() ~= Minimap then return end
        dragged = true
        closeMenu()
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
        self:SetScript("OnUpdate", function()
            local x, y = Minimap:GetCenter()
            if not x or not y then return end
            local cx, cy = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            settings.minimapAngle = math.deg(math.atan2(cy / scale - y, cx / scale - x)) % 360
            position(settings.minimapAngle)
        end)
    end)
    button:SetScript("OnDragStop", stopDrag)
    button:SetScript("OnHide", stopDrag)
end
