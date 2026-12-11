local _, addon = ...

addon.raidLevel = 60

function addon.GetComparisonLevel()
    -- Temporarily always the current level (needs level support in the FLB API).
    -- local settings = SimpleGearCompareSettings
    -- if settings and settings.mode == "leveling" then return UnitLevel("player") end
    -- return addon.raidLevel
    return UnitLevel("player")
end

local equipment = {
    HEAD = {1}, NECK = {2}, SHOULDER = {3}, CHEST = {5}, ROBE = {5},
    WAIST = {6}, LEGS = {7}, FEET = {8}, WRIST = {9}, HAND = {10},
    FINGER = {11, 12}, TRINKET = {13, 14}, CLOAK = {15},
    RANGED = {18}, RANGEDRIGHT = {18}, THROWN = {18}, RELIC = {18},
}

local meleePrimary = {
    WARRIOR = {arms = "str", fury = "str"},
    PALADIN = {retribution = "str"},
    ROGUE = {assassination = "agi", combat = "agi", subtlety = "agi"},
    DRUID = {feral = "agi"},
    SHAMAN = {enhancement = "str"},
    HUNTER = {survivalmelee = "agi"},
}

-- WoW Forever weapon proficiencies by weapon subclass, independent of
-- training level. Source: https://undying.app/guides/weapons-armor
local weaponUsers = {
    [0] = {WARRIOR=true, PALADIN=true, HUNTER=true, ROGUE=true, SHAMAN=true}, -- axes
    [1] = {WARRIOR=true, PALADIN=true, HUNTER=true, SHAMAN=true}, -- two-handed axes
    [2] = {WARRIOR=true, HUNTER=true, ROGUE=true}, -- bows, guns, thrown, crossbows
    [4] = {WARRIOR=true, PALADIN=true, ROGUE=true, PRIEST=true, SHAMAN=true, DRUID=true}, -- maces
    [5] = {WARRIOR=true, PALADIN=true, SHAMAN=true, DRUID=true}, -- two-handed maces
    [6] = {WARRIOR=true, PALADIN=true, HUNTER=true, DRUID=true}, -- polearms
    [7] = {WARRIOR=true, PALADIN=true, HUNTER=true, ROGUE=true, MAGE=true, WARLOCK=true}, -- swords
    [8] = {WARRIOR=true, PALADIN=true, HUNTER=true}, -- two-handed swords
    [10] = {WARRIOR=true, HUNTER=true, PRIEST=true, SHAMAN=true, MAGE=true, WARLOCK=true, DRUID=true}, -- staves
    [13] = {WARRIOR=true, HUNTER=true, ROGUE=true, SHAMAN=true, DRUID=true}, -- fist weapons
    [15] = {WARRIOR=true, HUNTER=true, ROGUE=true, PRIEST=true, SHAMAN=true, MAGE=true, WARLOCK=true, DRUID=true},
    [19] = {PRIEST=true, MAGE=true, WARLOCK=true}, -- wands
}
weaponUsers[3], weaponUsers[16], weaponUsers[18] = weaponUsers[2], weaponUsers[2], weaponUsers[2]

local armorLimit = {
    WARRIOR=4, PALADIN=4, HUNTER=3, SHAMAN=3, ROGUE=2, DRUID=2, PRIEST=1, MAGE=1, WARLOCK=1,
}
local shieldUsers = {WARRIOR=true, PALADIN=true, SHAMAN=true}
local dualWieldUsers = {WARRIOR=true, HUNTER=true, ROGUE=true, SHAMAN=true}
local relicClass = {[7]="PALADIN", [8]="DRUID", [9]="SHAMAN"}

local function stat(raw, name)
    return raw["ITEM_MOD_" .. name .. "_SHORT"]
end

local function readStats(link)
    local raw = C_Item.GetItemStats(link)
    if not raw then return end
    return {
        armor = raw.RESISTANCE0_NAME or stat(raw, "ARMOR"),
        bonusArmor = stat(raw, "BONUS_ARMOR") or stat(raw, "EXTRA_ARMOR"),
    }
end

local function destinations(kind, setup)
    if kind == "2HWEAPON" then return setup == "twohand" and {16} or nil end
    if kind == "SHIELD" or kind == "HOLDABLE" then
        return (setup == "shield" or setup == "held") and {17} or nil
    end
    if kind == "WEAPONOFFHAND" then return setup == "dualwield" and {17} or nil end
    if kind == "WEAPON" or kind == "WEAPONMAINHAND" then
        if setup == "twohand" then return end
        return kind == "WEAPON" and setup == "dualwield" and {16, 17} or {16}
    end
    return equipment[kind]
end

local context, comparisons, items

function addon.ResetScores()
    context, comparisons, items = nil, {}, {}
end

addon.ResetScores()

local function item(link)
    if items[link] then return items[link] end
    local name, _, quality, _, _, _, _, _, location, _, _, classID, subclassID = C_Item.GetItemInfo(link)
    if not name then return end
    local kind = location and location:match("^INVTYPE_(.+)$")
    local data = {
        link = link, kind = kind, quality = quality, classID = classID, subclassID = subclassID,
        stats = readStats(link), scores = {},
    }
    items[link] = data
    return data
end

local function bonusArmor(data)
    if not data then return 0 end
    if data.bonusArmor ~= nil then return data.bonusArmor end
    local raw = data.stats.bonusArmor
    local armor = data.stats.armor or 0
    local readTooltip = C_TooltipInfo and C_TooltipInfo.GetHyperlink
    local info = raw == nil and readTooltip and readTooltip(data.link)
    local base
    for _, line in ipairs(info and info.lines or {}) do
        if line.args and TooltipUtil and TooltipUtil.SurfaceArgs then TooltipUtil.SurfaceArgs(line) end
        local text = line.leftText
        if type(text) == "string" and not (issecretvalue and issecretvalue(text)) then
            text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub(",", "")
            local explicit = text:match("^%+(%d+)%s+Bonus Armor$")
                or text:match("^Equip:%s*Increases your armor by (%d+)%.?$")
                or text:match("^Increases your armor by (%d+)%.?$")
                or text:match("^%+(%d+)%s*추가 방어도$")
                or text:match("^%+(%d+)%s*보너스 방어도$")
                or text:match("^착용 효과:%s*방어도가%s*(%d+)%s*만큼 증가합니다%.?$")
                or text:match("^착용 효과:%s*방어력이%s*(%d+)%s*만큼 증가합니다%.?$")
                or text:match("^착용 효과:%s*방어도%s*(%d+)만큼 증가.?$")
            if explicit then
                raw = tonumber(explicit)
                break
            end
            base = base or tonumber(text:match("^(%d+)%s+Armor$") or text:match("^방어도%s*(%d+)$"))
        end
    end
    local kind = data.kind
    if raw == nil and (kind == "NECK" or kind == "FINGER" or kind == "TRINKET" or data.classID == 2) then
        raw = armor
    end
    data.bonusArmor = raw or (base and math.max(0, armor - base)) or 0
    return data.bonusArmor
end

local function score(data, slot)
    if not data then return 0 end
    local offHand = slot == 17
    if data.scores[offHand] ~= nil then return data.scores[offHand] end
    local ok, value = addon.CallFLBAtLevel(context.level, ForeverLevelingBiS_API.ScoreItem,
        data.link, offHand, 1)
    if ok and type(value) == "number" then
        data.scores[offHand] = value
        return value
    end
end

local function buildContext(api)
    local spec, setup, class = api.GetSpec()
    if not spec then return end
    local level = UnitLevel("player")
    if level < 1 then return end
    level = addon.GetComparisonLevel()
    local raid = api.GetWeights(class, spec, level, setup)
    if not raid then return end
    local lines = api.GetSpecLines()
    local primary = meleePrimary[class] and meleePrimary[class][spec]
    return {
        spec = spec, setup = setup, class = class, line = lines and lines[1], level = level,
        raid = raid, armorWeight = primary and (raid[primary] or 0) * 0.04,
        comparesWorn = not (lines and lines[1]) or lines[1].compare == "worn",
    }
end

local weaponSlots = {
    ["2HWEAPON"] = 16, WEAPON = 16, WEAPONMAINHAND = 16, WEAPONOFFHAND = 17,
    SHIELD = 17, HOLDABLE = 17,
}

local function classCanEquip(data, class)
    local subtype = data.subclassID
    if data.classID == 2 then
        if data.kind == "WEAPONOFFHAND" and not dualWieldUsers[class] then return false end
        local users = weaponUsers[subtype]
        if subtype ~= 14 and not (users and users[class]) then return false end
    elseif data.classID == 4 then
        if data.kind == "SHIELD" and not shieldUsers[class] then return false end
        if data.kind == "RELIC" and relicClass[subtype] ~= class then return false end
        if data.kind ~= "CLOAK" and subtype and subtype >= 1 and subtype <= 4
            and subtype > (armorLimit[class] or 0) then return false end
    else
        return false
    end

    -- The FLB verdict also enforces item-specific class requirements. When
    -- falling back from its spec/setup filters, read those from the game.
    local format = ITEM_CLASSES_ALLOWED or (GetLocale() == "koKR" and "직업: %s" or "Classes: %s")
    local prefix = format:match("^(.-)%%s")
    local name = UnitClass("player")
    local info = C_TooltipInfo and C_TooltipInfo.GetHyperlink and C_TooltipInfo.GetHyperlink(data.link)
    if not (prefix and name and info and info.lines) then return false end
    for _, line in ipairs(info.lines) do
        if line.args and TooltipUtil and TooltipUtil.SurfaceArgs then TooltipUtil.SurfaceArgs(line) end
        local text = line.leftText
        if type(text) == "string" and not (issecretvalue and issecretvalue(text)) then
            text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            if text:sub(1, #prefix) == prefix then
                return text:sub(#prefix + 1):find(name, 1, true) ~= nil
            end
        end
    end
    return true
end

local function armorAdjustment(data, weights)
    if not data then return 0 end
    if not data.stats then return end
    local total = data.stats.armor or data.stats.bonusArmor or 0
    local adjustment = total * (weights.target - weights.base)
    if weights.base ~= weights.bonus then
        adjustment = adjustment + bonusArmor(data) * (weights.base - weights.bonus)
    end
    return adjustment
end

local function gain(data, slots, armorWeights)
    local best, bestWithArmor
    local candidateAdjustment = armorWeights and armorAdjustment(data, armorWeights)
    if armorWeights and candidateAdjustment == nil then return end
    for _, slot in ipairs(slots) do
        local link = GetInventoryItemLink("player", slot)
        local worn = link and item(link)
        if link and not worn then return end
        local previous = score(worn, slot)
        if previous == nil then return end
        local replacedAdjustment = armorWeights and armorAdjustment(worn, armorWeights)
        if armorWeights and replacedAdjustment == nil then return end
        local otherSlot = data.kind == "2HWEAPON" and 17
            or (slot == 17 and GetInventoryItemLink("player", 16) and 16)
        local otherLink = otherSlot and GetInventoryItemLink("player", otherSlot)
        if otherLink then
            local other = item(otherLink)
            if not other then return end
            if slot == 16 or other.kind == "2HWEAPON" then
                local otherScore = score(other, otherSlot)
                if otherScore == nil then return end
                previous = previous + otherScore
                if armorWeights then
                    local otherAdjustment = armorAdjustment(other, armorWeights)
                    if otherAdjustment == nil then return end
                    replacedAdjustment = replacedAdjustment + otherAdjustment
                end
            end
        end
        local candidate = score(data, slot)
        if candidate == nil then return end
        local delta = candidate - previous
        if not best or delta > best then best = delta end
        if armorWeights then
            local adjusted = delta + candidateAdjustment - replacedAdjustment
            if not bestWithArmor or adjusted > bestWithArmor then bestWithArmor = adjusted end
        end
    end
    return best, bestWithArmor
end

function addon.DescribeItem(link, equipped, carried)
    if (issecretvalue and issecretvalue(link)) or type(link) ~= "string" then return end
    local api = ForeverLevelingBiS_API
    if not api or (api.version or 0) < 5 then return end
    context = context or buildContext(api)
    if not context then return end
    local data = item(link)
    if not (data and data.kind) then return end
    local slots = equipment[data.kind]
    local slot = slots and slots[1] or weaponSlots[data.kind]
    if not slot then return end
    if data.kind == "WEAPON" and context.setup == "dualwield"
        and link == GetInventoryItemLink("player", 17) then
        slot = 17
    end
    local total = score(data, slot)
    if total == nil then return end
    local comparison = not equipped and addon.Compare(link, carried)
    local line = context.line
    return {
        spec = line and line.label or context.spec,
        icon = line and line.icon,
        weapon = data.classID == (Enum and Enum.ItemClass and Enum.ItemClass.Weapon or 2),
        showRank = (data.quality or 0) > 0
            and (not weaponSlots[data.kind] or destinations(data.kind, context.setup) ~= nil),
        raid = total,
        raidDelta = comparison and comparison.raid or nil,
    }
end

local function nativeGain(link, carried)
    local api = ForeverLevelingBiS_API
    local ok, value, loading = addon.CallFLBAtLevel(addon.GetComparisonLevel(), api.GetGain,
        link, 1, {carried = carried})
    if not ok then return nil, true end
    if value ~= nil or loading then return value, loading end
    ok, value, loading = addon.CallFLBAtLevel(addon.GetComparisonLevel(), api.GetGain,
        link, 1, {carried = carried, later = true})
    if not ok then return nil, true end
    return value, loading
end

function addon.HasWeaponComparison(link)
    return nativeGain(link) ~= nil
end

function addon.Compare(link, carried)
    if (issecretvalue and issecretvalue(link)) or type(link) ~= "string" then return end
    local api = ForeverLevelingBiS_API
    if not api or (api.version or 0) < 5 then return end
    context = context or buildContext(api)
    if not context then return end
    local key = (carried and "bag:" or "item:") .. link
    if comparisons[key] ~= nil then return comparisons[key] or nil end
    local data = item(link)
    if not data then return end
    local preferred = destinations(data.kind, context.setup)
    local slot = weaponSlots[data.kind]
    local slots = preferred or (slot and {slot})
    if not slots then
        comparisons[key] = false
        return
    end

    -- Try both FLB verdicts so a requirement above the player's level does
    -- not hide an upgrade. Fall back to class eligibility if FLB declines
    -- because of its optional gear filters or weapon setup.
    local native, loading = nativeGain(link, carried)
    if loading then return end
    if native == nil and not classCanEquip(data, context.class) then
        comparisons[key] = false
        return
    end
    local raid = native or gain(data, slots)
    if raid == nil then return end
    local result = {
        raid = raid, spec = context.spec,
        native = native, threshold = api.UPGRADE_GAIN or 0.05,
    }
    if raid < result.threshold and context.armorWeight and (native == nil or context.comparesWorn) then
        -- Price total armor at the melee weight for the blue verdict. The
        -- existing scorer already prices armor, so adjust only the difference.
        local base, adjusted = gain(data, slots, {
            target = context.armorWeight,
            base = math.min(context.armorWeight, context.raid.armor or 0),
            bonus = math.min(context.armorWeight, context.raid.armorbonus or 0),
        })
        if base and adjusted > base then result.armorRaid = raid + adjusted - base end
    end
    comparisons[key] = result
    return result
end

function addon.UpgradeColor(result)
    if not result then return end
    if result.raid >= result.threshold then return 0.35, 0.95, 0.40 end
    if result.armorRaid and result.armorRaid >= result.threshold then return 0.32, 0.68, 1 end
end
