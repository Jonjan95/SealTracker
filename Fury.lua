-- Righteous Fury reminder for Protection.
--
-- Shows a pulsing Righteous Fury icon with "No Righteous Fury!" while you're
-- Prot and don't have it, and plays a warning when you enter combat without it.
--
-- Buffs are hidden from addons in combat on WoW Forever, so the addon reads
-- your buffs out of combat and keeps that answer through the fight. In combat
-- it still sees you cast Righteous Fury (casts are readable) and you dying.
local ADDON, ns = ...

local FURY_IDS = { [25780] = true }          -- Righteous Fury; others are matched by name
local FURY_NAME = "Righteous Fury"
local FURY_ICON = "Interface\\Icons\\Spell_Holy_SealOfFury"
local PROT_SPEC = 2                          -- Paladin specs: 1 Holy, 2 Protection, 3 Retribution
local FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"

local defaults = { furyReminder = true, furySound = true,
                   furyPoint = "CENTER", furyRelPoint = "CENTER", furyX = 0, furyY = 120 }

local db, frame
local hasFury = true        -- assume fine until a real read says otherwise
local specSource = "unknown"

local function Secret(v) return issecretvalue and issecretvalue(v) end

local function IsFury(id, name)
    if type(id) == "number" and FURY_IDS[id] then return true end
    return type(name) == "string" and name == FURY_NAME
end

---------------------------------------------------------------------------
-- Are we Protection? Spec APIs first; if this client has none, a shield in
-- the off hand counts as tanking.
---------------------------------------------------------------------------
local function SpecIndex()
    for _, fn in ipairs({ GetSpecialization,
                          C_SpecializationInfo and C_SpecializationInfo.GetSpecialization,
                          GetPrimaryTalentTree }) do
        if type(fn) == "function" then
            local ok, idx = pcall(fn)
            if ok and type(idx) == "number" and idx > 0 then return idx end
        end
    end
end

local function HasShield()
    local id = GetInventoryItemID("player", 17)
    if not id or not (C_Item and C_Item.GetItemInfoInstant) then return false end
    local _, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(id)
    return classID == 4 and subclassID == 6   -- Armor > Shield
end

local function IsProt()
    local _, class = UnitClass("player")
    if class ~= "PALADIN" then specSource = "not a Paladin"; return false end
    local idx = SpecIndex()
    if idx then
        specSource = "spec " .. idx
        return idx == PROT_SPEC
    end
    specSource = "shield check"
    return HasShield()
end

---------------------------------------------------------------------------
-- Reading the buff (out of combat only)
---------------------------------------------------------------------------
local function ScanFury()
    if InCombatLockdown() or not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return end
    local found, readable = false, true
    for i = 1, 40 do
        local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
        if not ok or not a then break end
        if Secret(a) or type(a) ~= "table" or Secret(a.name) or Secret(a.spellId) then
            readable = false
        elseif IsFury(a.spellId, a.name) then
            found = true
            FURY_IDS[a.spellId] = true   -- remember this client's ID for cast detection
            break
        end
    end
    if found or readable then hasFury = found end
end

---------------------------------------------------------------------------
-- Display
---------------------------------------------------------------------------
local function Update()
    if not frame then return end
    local want = db.furyReminder and IsProt()
    local unlocked = not db.locked
    frame:EnableMouse(unlocked)
    frame:SetShown(want and (not hasFury or unlocked))
    frame.label:SetText(hasFury and "Righteous Fury (drag to move)" or "No Righteous Fury!")
    if frame:IsShown() and not hasFury then frame.anim:Play() else frame.anim:Stop(); frame:SetAlpha(1) end
end
ns.UpdateFury = Update

local function CreateUI()
    frame = CreateFrame("Frame", "SealTrackerFuryFrame", UIParent)
    frame:SetSize(160, 64)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) if not db.locked then self:StartMoving() end end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, rp, x, y = self:GetPoint(1)
        db.furyPoint, db.furyRelPoint, db.furyX, db.furyY = p, rp, x, y
    end)

    local icon = frame:CreateTexture(nil, "ARTWORK")
    icon:SetSize(40, 40)
    icon:SetPoint("TOP")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local tex = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(25780)
    icon:SetTexture((not Secret(tex) and tex) or FURY_ICON)
    pcall(function()
        local mask = frame:CreateMaskTexture()
        mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(icon)
        icon:AddMaskTexture(mask)
    end)

    local label = frame:CreateFontString(nil, "OVERLAY")
    label:SetFont(FONT, 14, "OUTLINE")
    label:SetPoint("TOP", icon, "BOTTOM", 0, -4)
    label:SetTextColor(1, 0.3, 0.2)
    frame.label = label

    local ag = frame:CreateAnimationGroup()
    ag:SetLooping("BOUNCE")
    local fade = ag:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0.4)
    fade:SetDuration(0.6)
    frame.anim = ag
end

local function ApplyPosition()
    frame:ClearAllPoints()
    frame:SetPoint(db.furyPoint, UIParent, db.furyRelPoint, db.furyX, db.furyY)
end

function ns.ResetFuryPosition()
    if not frame then return end
    db.furyPoint, db.furyRelPoint, db.furyX, db.furyY = defaults.furyPoint, defaults.furyRelPoint, defaults.furyX, defaults.furyY
    ApplyPosition()
end

function ns.FuryStatus()
    return ("Righteous Fury reminder %s, Prot: %s (%s), has Fury: %s"):format(
        db.furyReminder and "on" or "off", tostring(IsProt()), specSource, tostring(hasFury))
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local events = CreateFrame("Frame")

function ns.InitFury()
    db = ns.db
    for k, v in pairs(defaults) do if db[k] == nil then db[k] = v end end
    CreateUI()
    ApplyPosition()

    events:RegisterEvent("PLAYER_ENTERING_WORLD")
    events:RegisterEvent("PLAYER_REGEN_DISABLED")
    events:RegisterEvent("PLAYER_REGEN_ENABLED")
    events:RegisterEvent("PLAYER_DEAD")
    events:RegisterEvent("PLAYER_UNGHOST")
    events:RegisterEvent("PLAYER_ALIVE")
    events:RegisterUnitEvent("UNIT_AURA", "player")
    events:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    events:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
    for _, ev in ipairs({ "PLAYER_SPECIALIZATION_CHANGED", "ACTIVE_TALENT_GROUP_CHANGED",
                          "PLAYER_TALENT_UPDATE", "TRAIT_CONFIG_UPDATED" }) do
        pcall(events.RegisterEvent, events, ev)
    end
    events:SetScript("OnEvent", function(_, event, _, _, spellID)
        if event == "UNIT_SPELLCAST_SUCCEEDED" then
            if Secret(spellID) then return end
            local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spellID)
            if Secret(name) then name = nil end
            if IsFury(spellID, name) then hasFury = true end
        elseif event == "PLAYER_DEAD" then
            hasFury = false                      -- dying removes it
        elseif event == "PLAYER_REGEN_DISABLED" then
            if db.furyReminder and db.furySound and not hasFury and IsProt() then
                PlaySound(SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959, "Master")
            end
        else
            ScanFury()                           -- returns at once in combat
        end
        Update()
    end)
    ScanFury()
    Update()
end
