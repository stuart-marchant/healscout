-- HealScout: a floating bar with every rank of your healing spells. Each button always casts the
-- same rank on your target; HealScout highlights the cheapest rank that covers the target's missing
-- health. (WoW doesn't let addons change what a button casts during combat, so you click - the
-- addon only points.)
--
--   /healscout          show / hide the bar
--   /healscout edit     choose which ranks appear (click ranks to hide or show them)
--   /healscout probe    record what this client reports (written to SavedVariables on /reload)
--   /healscout config   options

local ADDON = ...
local HS = {}
_G.HealScout = HS
HS.VERSION = "0.1.0"

local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) and true or false end
local function S(v) if isSecret(v) then return nil end return v end
local function try(f, ...)
    if type(f) ~= "function" then return nil end
    local r = { pcall(f, ...) }
    if r[1] then return unpack(r, 2) end
end
HS.isSecret, HS.S, HS.try = isSecret, S, try
function HS.msg(...) print("|cfff0f0a0HealScout|r:", ...) end
local msg = HS.msg

-- single-target heals per class (English names; matched against the spellbook)
HS.HEALS = {
    PRIEST = { "Lesser Heal", "Heal", "Greater Heal", "Flash Heal", "Renew" },
    DRUID = { "Healing Touch", "Regrowth", "Rejuvenation" },
    SHAMAN = { "Lesser Healing Wave", "Healing Wave" },
    PALADIN = { "Flash of Light", "Holy Light" },
}
-- Classic Era spell IDs per rank, in case the spellbook only lists the top rank
HS.CLASSIC_IDS = {
    ["Lesser Heal"] = { 2050, 2052, 2053 },
    ["Heal"] = { 2054, 2055, 6063, 6064 },
    ["Greater Heal"] = { 2060, 10963, 10964, 10965, 25314 },
    ["Flash Heal"] = { 2061, 9472, 9473, 9474, 10915, 10916, 10917 },
    ["Renew"] = { 139, 6074, 6075, 6076, 6077, 6078, 10927, 10928, 10929, 25315 },
}
-- heal over time: the whole tick total counts, and its spell power coefficient is duration/15
HS.HOT = { ["Renew"] = 15, ["Rejuvenation"] = 12 }

local DEFAULTS = {
    -- shown: decided on first login (on for healing classes)
    locked = false,
    scale = 1,
    selfCast = true,          -- cast on yourself when you have no friendly target
    onlyFriendly = false,     -- hide the bar unless you have a friendly target
    spellPower = true,        -- add an estimate of your +healing to each rank
    incoming = true,          -- subtract heals already incoming on the target
    rowBest = true,           -- also mark the best rank of each spell
    castBy = "macro",         -- "macro": /cast Name(Rank N)  "id": cast the spell ID directly
    hidden = {},              -- [spellID] = true: rank hidden from the bar
}
local db
function HS.DB() return db end
function HS.InitDB()
    HealScoutDB = HealScoutDB or {}
    db = HealScoutDB
    for k, v in pairs(DEFAULTS) do
        if db[k] == nil then db[k] = type(v) == "table" and {} or v end
    end
    db.errors = db.errors or {}
end
function HS.LogError(where, err)
    if not db then return end
    local e = db.errors
    e[#e + 1] = { date("%Y-%m-%d %H:%M"), where, tostring(err) }
    while #e > 20 do table.remove(e, 1) end
end

function HS.PlayerClass()
    local _, cls = UnitClass("player")
    return S(cls)
end

-------------------------------------------------------------------------------
-- finding the ranks you know
-------------------------------------------------------------------------------
local function spellbookIDs(wanted)
    local found = {}
    if C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines and C_SpellBook.GetSpellBookItemInfo then
        local bank = (Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player) or 0
        local lines = try(C_SpellBook.GetNumSpellBookSkillLines) or 0
        for line = 1, lines do
            local info = try(C_SpellBook.GetSpellBookSkillLineInfo, line)
            if type(info) == "table" and info.itemIndexOffset and info.numSpellBookItems then
                for i = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
                    local it = try(C_SpellBook.GetSpellBookItemInfo, i, bank)
                    if type(it) == "table" and it.spellID and it.name and wanted[it.name] then
                        found[it.spellID] = "book"
                    end
                end
            end
        end
    elseif GetNumSpellTabs and GetSpellBookItemName then
        local book = BOOKTYPE_SPELL or "spell"
        for tab = 1, GetNumSpellTabs() do
            local _, _, offset, num = GetSpellTabInfo(tab)
            for i = offset + 1, offset + num do
                local name = GetSpellBookItemName(i, book)
                if name and wanted[name] then
                    local _, id = GetSpellBookItemInfo(i, book)
                    if id then found[id] = "book" end
                end
            end
        end
    end
    return found
end

local function knows(id)
    if IsPlayerSpell and try(IsPlayerSpell, id) then return true end
    if IsSpellKnown and try(IsSpellKnown, id) then return true end
    if C_SpellBook and C_SpellBook.IsSpellKnown and try(C_SpellBook.IsSpellKnown, id) then return true end
    return false
end

local function spellInfo(id)
    if C_Spell and C_Spell.GetSpellInfo then
        local i = try(C_Spell.GetSpellInfo, id)
        if type(i) == "table" then return i.name, i.castTime, i.iconID end
    elseif GetSpellInfo then
        local name, _, icon, castTime = try(GetSpellInfo, id)
        return name, castTime, icon
    end
end

local function subtext(id)
    local s = (C_Spell and C_Spell.GetSpellSubtext and try(C_Spell.GetSpellSubtext, id))
        or (GetSpellSubtext and try(GetSpellSubtext, id))
    return S(s)
end

local function description(id)
    local d = (C_Spell and C_Spell.GetSpellDescription and try(C_Spell.GetSpellDescription, id))
        or (GetSpellDescription and try(GetSpellDescription, id))
    return S(d)
end

local function manaCost(id)
    local costs = (C_Spell and C_Spell.GetSpellPowerCost and try(C_Spell.GetSpellPowerCost, id))
        or (GetSpellPowerCost and try(GetSpellPowerCost, id))
    if type(costs) == "table" then
        for _, c in ipairs(costs) do
            local t = S(c.type)
            if t == 0 or t == nil then return S(c.cost) end
        end
    end
end

-- the heal amount in a spell description: "for 47 to 58", "of 45 damage over 15 sec", "for 120"
local function num(s) return tonumber((tostring(s or ""):gsub(",", ""))) end
function HS.ParseHeal(desc)
    if type(desc) ~= "string" then return nil end
    local a, b = desc:match("for ([%d,]+) to ([%d,]+)")
    if a then return (num(a) + num(b)) / 2, num(a), num(b) end
    a = desc:match("of ([%d,]+) damage over") or desc:match("([%d,]+) damage over")
        or desc:match("for ([%d,]+) over") or desc:match("heals? [%a%s]-for ([%d,]+)")
    if a then return num(a), num(a), num(a) end
    a = desc:match("for ([%d,]+)")
    if a then return num(a), num(a), num(a) end
end

-- Forever's downranking rule (community-measured, beta): a rank keeps its full spell power bonus
-- for 17 levels after it's learned, then loses 5% per level.
function HS.DownrankFactor(learnLevel, level)
    if not learnLevel or not level then return 1 end
    return math.max(0, math.min(1, 1 - (level - 17 - learnLevel) * 0.05))
end

local function learnedLevel(id)
    if GetSpellLevelLearned then
        local l = S(try(GetSpellLevelLearned, id))
        if l and l > 0 then return l end
    end
    if C_Spell and C_Spell.GetSpellLevelLearned then
        local l = S(try(C_Spell.GetSpellLevelLearned, id))
        if l and l > 0 then return l end
    end
end

-- HS.spells = { { name, icon, ranks = { { id, rank, name, sub, cost, castTime, base, min, max, learn } } } }
HS.spells = {}
function HS.ScanSpells()
    local cls = HS.PlayerClass()
    local list = HS.HEALS[cls or ""] or {}
    local wanted = {}
    for _, n in ipairs(list) do wanted[n] = true end
    local ids = spellbookIDs(wanted)
    HS.foundBy = { book = 0, ids = 0 }
    for _ in pairs(ids) do HS.foundBy.book = HS.foundBy.book + 1 end
    for _, n in ipairs(list) do
        for _, id in ipairs(HS.CLASSIC_IDS[n] or {}) do
            if not ids[id] and knows(id) then ids[id] = "id"; HS.foundBy.ids = HS.foundBy.ids + 1 end
        end
    end
    local byName = {}
    for id in pairs(ids) do
        local name, castTime, icon = spellInfo(id)
        name = S(name)
        if name and wanted[name] then
            local sub = subtext(id)
            local r = { id = id, name = name, sub = sub, rank = sub and tonumber(sub:match("(%d+)")),
                        castTime = (S(castTime) or 0) / 1000, icon = S(icon) }
            local spell = byName[name]
            if not spell then spell = { name = name, icon = r.icon, ranks = {} }; byName[name] = spell end
            spell.ranks[#spell.ranks + 1] = r
        end
    end
    HS.spells = {}
    for _, n in ipairs(list) do
        local s = byName[n]
        if s then
            table.sort(s.ranks, function(a, b)
                if a.rank and b.rank then return a.rank < b.rank end
                return a.id < b.id
            end)
            for i, r in ipairs(s.ranks) do if not r.rank then r.rank = i end end
            HS.spells[#HS.spells + 1] = s
        end
    end
    HS.RefreshNumbers()
    return HS.spells
end

-- re-read costs and heal amounts (spell power, talents and gear change them)
function HS.RefreshNumbers()
    local level = S(try(UnitLevel, "player")) or 1
    local bonus = S(try(GetSpellBonusHealing)) or 0
    HS.bonusHealing = bonus
    for _, s in ipairs(HS.spells) do
        for _, r in ipairs(s.ranks) do
            local desc = description(r.id)
            if not desc and C_Spell and C_Spell.RequestLoadSpellData then try(C_Spell.RequestLoadSpellData, r.id) end
            r.desc = desc
            r.base, r.min, r.max = HS.ParseHeal(desc)
            r.cost = manaCost(r.id)
            local name, castTime = spellInfo(r.id)
            if S(castTime) then r.castTime = S(castTime) / 1000 end
            r.learn = learnedLevel(r.id)
            -- spell power estimate: Classic coefficients (cast time / 3.5, or duration / 15 for HoTs)
            local coef
            if HS.HOT[s.name] then coef = HS.HOT[s.name] / 15
            else coef = math.min(math.max(r.castTime or 1.5, 1.5), 3.5) / 3.5 end
            r.coef = coef
            r.downrank = HS.DownrankFactor(r.learn, level)
            r.spBonus = db.spellPower and bonus * coef * r.downrank or 0
            r.heal = r.base and (r.base + r.spBonus) or nil
            r.hpm = (r.heal and r.cost and r.cost > 0) and r.heal / r.cost or nil
        end
    end
end

-------------------------------------------------------------------------------
-- the target's missing health, and the best rank for it
-------------------------------------------------------------------------------
-- returns deficit (number) or nil, and a state: "none" | "enemy" | "dead" | "secret" | "ok"
function HS.TargetDeficit()
    local unit = "target"
    if not UnitExists(unit) then
        if db.selfCast then unit = "player" else return nil, "none" end
    elseif not (UnitCanAssist and UnitCanAssist("player", unit)) then
        if db.selfCast then unit = "player" else return nil, "enemy" end
    end
    if UnitIsDeadOrGhost and UnitIsDeadOrGhost(unit) then return nil, "dead", unit end
    local h, m = UnitHealth(unit), UnitHealthMax(unit)
    if isSecret(h) or isSecret(m) then return nil, "secret", unit end
    local deficit = (m or 0) - (h or 0)
    if db.incoming and UnitGetIncomingHeals then
        local inc = try(UnitGetIncomingHeals, unit)
        if inc and not isSecret(inc) then deficit = deficit - inc end
    end
    return math.max(0, deficit), "ok", unit, h, m
end

-- the cheapest rank that heals at least the deficit; if none does, the biggest one you can afford
function HS.Best(deficit, ranks)
    if not deficit or deficit <= 0 then return nil end
    local mana = S(try(UnitPower, "player", 0)) or math.huge
    local cover, biggest
    for _, r in ipairs(ranks) do
        if r.heal and r.cost and r.cost <= mana then
            if r.heal >= deficit then
                if not cover or r.cost < cover.cost or (r.cost == cover.cost and (r.castTime or 0) < (cover.castTime or 0)) then
                    cover = r
                end
            end
            if not biggest or r.heal > biggest.heal then biggest = r end
        end
    end
    return cover or biggest, cover ~= nil
end

function HS.VisibleRanks(spell, all)
    local out = {}
    for _, r in ipairs(spell.ranks) do
        if all or not db.hidden[r.id] then out[#out + 1] = r end
    end
    return out
end

-------------------------------------------------------------------------------
-- probe
-------------------------------------------------------------------------------
local function healthSnapshot(unit)
    if not UnitExists(unit) then return nil end
    local h, m = UnitHealth(unit), UnitHealthMax(unit)
    local o = { unit = unit, healthSecret = isSecret(h), maxSecret = isSecret(m), health = S(h), max = S(m),
                canAssist = S(try(UnitCanAssist, "player", unit)) }
    if UnitHealthMissing then
        local x = try(UnitHealthMissing, unit); o.missingSecret = isSecret(x); o.missing = S(x)
    end
    if UnitGetIncomingHeals then
        local x = try(UnitGetIncomingHeals, unit); o.incomingSecret = isSecret(x); o.incoming = S(x)
    end
    return o
end

function HS.HealthSnapshot()
    local snap = { inCombat = InCombatLockdown and InCombatLockdown() or false, when = date("%H:%M:%S") }
    for _, u in ipairs({ "player", "target", "party1", "party2", "raid1" }) do
        local s = healthSnapshot(u)
        if s then snap[u] = s end
    end
    snap.mana = { value = S(try(UnitPower, "player", 0)), secret = isSecret(try(UnitPower, "player", 0)) }
    return snap
end

function HS.Probe()
    HS.ScanSpells()
    local p = { when = date("%Y-%m-%d %H:%M"), version = HS.VERSION, class = HS.PlayerClass(),
                level = S(try(UnitLevel, "player")), bonusHealing = HS.bonusHealing, foundBy = HS.foundBy }
    p.apis = {
        C_SpellBook = C_SpellBook ~= nil, GetSpellSubtext = (C_Spell and C_Spell.GetSpellSubtext) ~= nil,
        GetSpellDescription = (C_Spell and C_Spell.GetSpellDescription) ~= nil,
        GetSpellLevelLearned = GetSpellLevelLearned ~= nil, UnitGetIncomingHeals = UnitGetIncomingHeals ~= nil,
        UnitHealthMissing = UnitHealthMissing ~= nil, issecretvalue = issecretvalue ~= nil,
        GetSpellBonusHealing = GetSpellBonusHealing ~= nil,
    }
    p.spells = {}
    for _, s in ipairs(HS.spells) do
        for _, r in ipairs(s.ranks) do
            p.spells[#p.spells + 1] = { id = r.id, name = r.name, sub = r.sub, rank = r.rank, desc = r.desc,
                cost = r.cost, castTime = r.castTime, learn = r.learn, base = r.base, spBonus = r.spBonus,
                heal = r.heal, hidden = db.hidden[r.id] or nil }
        end
    end
    -- every rank the Classic IDs say we know, with the spellbook's view of it
    p.classicIDs = {}
    for name, ids in pairs(HS.CLASSIC_IDS) do
        for _, id in ipairs(ids) do
            if knows(id) then p.classicIDs[#p.classicIDs + 1] = { id = id, name = name, sub = subtext(id) } end
        end
    end
    p.health = HS.HealthSnapshot()
    p.combatHealth = db.combatProbe
    db.probe = p
    msg(("probe recorded: %d ranks found (%d from the spellbook, %d by spell ID). /reload to write it to disk.")
        :format(#p.spells, HS.foundBy.book, HS.foundBy.ids))
    if db.combatProbe then
        local t = db.combatProbe.target or db.combatProbe.player
        msg("in combat, health was " .. ((t and t.healthSecret) and "|cffff8080hidden from addons|r" or "readable"))
    else
        msg("enter combat once (with a friendly target if you can) - HealScout records whether health is readable there")
    end
end

-------------------------------------------------------------------------------
-- slash + events
-------------------------------------------------------------------------------
SLASH_HEALSCOUT1 = "/healscout"
SLASH_HEALSCOUT2 = "/hscout"
SlashCmdList.HEALSCOUT = function(arg)
    arg = (arg or ""):lower():match("^%s*(.-)%s*$")
    if arg == "" or arg == "show" or arg == "toggle" then
        if HS.ToggleBar then HS.ToggleBar() end
    elseif arg == "edit" then
        if HS.ToggleEdit then HS.ToggleEdit() end
    elseif arg == "probe" then
        HS.Probe()
    elseif arg == "config" or arg == "options" then
        if HS.OpenOptions then HS.OpenOptions() end
    elseif arg == "reset" then
        if InCombatLockdown() then msg("not during combat") return end
        db.point = nil; db.scale = 1; wipe(db.hidden)
        if HS.Layout then HS.Layout() end
        msg("bar position and hidden ranks reset")
    else
        msg("/healscout [show | edit | probe | config | reset]")
    end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("SPELLS_CHANGED")
ev:RegisterEvent("PLAYER_LEVEL_UP")
ev:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
local rescanAt, numbersAt, combatProbeAt
ev:SetScript("OnEvent", function(_, e, name)
    if e == "ADDON_LOADED" and name == ADDON then
        HS.InitDB()
    elseif e == "PLAYER_LOGIN" or e == "SPELLS_CHANGED" or e == "PLAYER_LEVEL_UP" then
        rescanAt = GetTime() + 0.5
    elseif e == "PLAYER_EQUIPMENT_CHANGED" then
        numbersAt = GetTime() + 0.5
    elseif e == "PLAYER_REGEN_DISABLED" then
        if not HS.combatProbed then combatProbeAt = GetTime() + 1 end
    end
end)
ev:SetScript("OnUpdate", function()
    local now = GetTime()
    if rescanAt and now >= rescanAt then
        rescanAt, numbersAt = nil, nil
        local ok, err = pcall(HS.ScanSpells)
        if not ok then HS.LogError("scan", err) end
        if HS.Layout then
            ok, err = pcall(HS.Layout)
            if not ok then HS.LogError("layout", err) end
        end
    elseif numbersAt and now >= numbersAt then
        numbersAt = nil
        local ok, err = pcall(HS.RefreshNumbers)
        if not ok then HS.LogError("numbers", err) end
    end
    if combatProbeAt and now >= combatProbeAt then
        combatProbeAt = nil
        if InCombatLockdown() then
            HS.combatProbed = true
            local ok, snap = pcall(HS.HealthSnapshot)
            if ok then db.combatProbe = snap else HS.LogError("combat probe", snap) end
        end
    end
end)

function HealScout_OnCompartmentClick(_, button)
    if button == "RightButton" then
        if HS.OpenOptions then HS.OpenOptions() end
    elseif HS.ToggleBar then HS.ToggleBar() end
end
