-- HealScout floating bar: one row per spell, one secure button per rank. Buttons are only built
-- or changed out of combat; the highlight (insecure) updates any time.

local HS = HealScout
if not HS then return end
local S, try, msg = HS.S, HS.try, HS.msg

local SIZE, GAP, LABEL_W, HEAD_H = 30, 3, 0, 18
local bar, header, editText
local buttons, rowIcons = {}, {}
local layoutPending = false
HS.editing = false

-------------------------------------------------------------------------------
-- buttons
-------------------------------------------------------------------------------
local function tooltip(self)
    local r = self.rankInfo
    if not r then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if GameTooltip.SetSpellByID then GameTooltip:SetSpellByID(r.id) else GameTooltip:AddLine(r.name .. " " .. (r.sub or "")) end
    GameTooltip:AddLine(" ")
    if r.heal then
        local sp = (r.spBonus and r.spBonus > 0) and (" (%d + ~%d from +healing)"):format(r.base, r.spBonus) or ""
        GameTooltip:AddDoubleLine("HealScout: heals about", ("%d%s"):format(r.heal, sp), 0.94, 0.94, 0.63, 1, 1, 1)
    else
        GameTooltip:AddLine("HealScout: couldn't read the heal amount", 1, 0.5, 0.5)
    end
    if r.cost then GameTooltip:AddDoubleLine("Mana", tostring(r.cost), 0.94, 0.94, 0.63, 1, 1, 1) end
    if r.hpm then GameTooltip:AddDoubleLine("Healing per mana", ("%.2f"):format(r.hpm), 0.94, 0.94, 0.63, 1, 1, 1) end
    if r.downrank and r.downrank < 1 then
        GameTooltip:AddLine(("Downranked: keeps ~%d%% of your +healing"):format(r.downrank * 100), 0.7, 0.7, 0.7)
    end
    if HS.editing then
        GameTooltip:AddLine(HS.DB().hidden[r.id] and "Click: show this rank" or "Click: hide this rank", 0.5, 1, 0.5)
    end
    GameTooltip:Show()
end

local function getButton(i)
    local b = buttons[i]
    if b then return b end
    b = CreateFrame("Button", "HealScoutButton" .. i, bar, "SecureActionButtonTemplate")
    b:SetSize(SIZE, SIZE)
    b:RegisterForClicks("AnyUp", "AnyDown")
    b.icon = b:CreateTexture(nil, "ARTWORK"); b.icon:SetAllPoints(); b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.rankText = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    b.rankText:SetPoint("BOTTOMRIGHT", -1, 2)
    b.best = b:CreateTexture(nil, "OVERLAY")
    b.best:SetTexture("Interface\\Buttons\\UI-ActionButton-Border"); b.best:SetBlendMode("ADD")
    b.best:SetPoint("CENTER"); b.best:SetSize(SIZE * 1.9, SIZE * 1.9); b.best:Hide()
    b.hiddenX = b:CreateTexture(nil, "OVERLAY")
    b.hiddenX:SetTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up"); b.hiddenX:SetAllPoints(); b.hiddenX:Hide()
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:HookScript("OnEnter", tooltip)
    b:HookScript("OnLeave", function() GameTooltip:Hide() end)
    b:HookScript("OnClick", function(self, _, down)
        if not HS.editing or down or not self.rankInfo or InCombatLockdown() then return end
        local db = HS.DB()
        db.hidden[self.rankInfo.id] = not db.hidden[self.rankInfo.id] or nil
        HS.Layout()
    end)
    buttons[i] = b
    return b
end

local function setCast(b, r)
    local db = HS.DB()
    if HS.editing then
        b:SetAttribute("type", nil)
        return
    end
    if db.castBy == "macro" and r.sub and r.sub ~= "" then
        local cond = db.selfCast and "[@target,help,nodead][@player]" or "[@target,help,nodead]"
        b:SetAttribute("type", "macro")
        b:SetAttribute("macrotext", ("/cast %s %s(%s)"):format(cond, r.name, r.sub))
        b:SetAttribute("spell", nil); b:SetAttribute("unit", nil)
    else
        b:SetAttribute("type", "spell")
        b:SetAttribute("spell", r.id)
        b:SetAttribute("unit", "target")
        b:SetAttribute("macrotext", nil)
    end
end

-------------------------------------------------------------------------------
-- layout (out of combat only)
-------------------------------------------------------------------------------
local function visibilityDriver()
    local db = HS.DB()
    if not RegisterStateDriver then return end
    if HS.editing or not db.shown then
        UnregisterStateDriver(bar, "visibility")
        if db.shown or HS.editing then bar:Show() else bar:Hide() end
    elseif db.onlyFriendly then
        RegisterStateDriver(bar, "visibility", "[@target,help,nodead] show; hide")
    else
        RegisterStateDriver(bar, "visibility", "show")
    end
end

function HS.Layout()
    if not bar then return end
    if InCombatLockdown() then layoutPending = true; return end
    layoutPending = false
    local db = HS.DB()
    bar:SetScale(db.scale or 1)
    local n, rows, width = 0, 0, 120
    for _, s in ipairs(HS.spells) do
        local ranks = HS.VisibleRanks(s, HS.editing)
        if #ranks > 0 then
            rows = rows + 1
            local y = -HEAD_H - (rows - 1) * (SIZE + GAP)
            for col, r in ipairs(ranks) do
                n = n + 1
                local b = getButton(n)
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", bar, "TOPLEFT", 6 + (col - 1) * (SIZE + GAP), y - 4)
                b.rankInfo = r
                b.icon:SetTexture(r.icon or s.icon)
                b.rankText:SetText(r.rank or "")
                b.hiddenX:SetShown(HS.editing and db.hidden[r.id] and true or false)
                b.icon:SetDesaturated(HS.editing and db.hidden[r.id] and true or false)
                setCast(b, r)
                b:Show()
                width = math.max(width, 12 + col * (SIZE + GAP))
            end
        end
    end
    for i = n + 1, #buttons do
        local b = buttons[i]
        b:Hide(); b.rankInfo = nil; b:SetAttribute("type", nil)
    end
    if rows == 0 then
        local cls = HS.PlayerClass()
        header:SetText(HS.HEALS[cls or ""] and "No healing ranks found" or "HealScout: no healing spells for this class")
    end
    editText:SetShown(HS.editing)
    local h = HEAD_H + rows * (SIZE + GAP) + 10 + (HS.editing and 16 or 0)
    bar:SetSize(math.max(width, 160), math.max(h, HEAD_H + 12))
    visibilityDriver()
    HS.UpdateHighlight()
end

-------------------------------------------------------------------------------
-- highlight (any time)
-------------------------------------------------------------------------------
local function fmtK(v)
    if v >= 10000 then return ("%.1fk"):format(v / 1000) end
    return tostring(math.floor(v + 0.5))
end

function HS.UpdateHighlight()
    if not bar then return end
    local db = HS.DB()
    for _, b in ipairs(buttons) do b.best:Hide() end
    local deficit, state, unit, h, m = HS.TargetDeficit()
    local who = unit and S(try(UnitName, unit)) or ""
    if HS.editing then
        header:SetText("|cff80ff80Edit: click ranks to hide/show|r")
    elseif state == "secret" then
        header:SetText(who .. ": |cffff8080health hidden in combat|r")
    elseif state == "dead" then
        header:SetText(who .. ": dead")
    elseif state ~= "ok" then
        header:SetText(state == "enemy" and "Target can't be healed" or "No target")
    elseif deficit <= 0 then
        header:SetText(who .. ": full health")
    else
        header:SetText(("%s: |cffff6060-%s|r"):format(who, fmtK(deficit)))
    end
    if HS.editing or state ~= "ok" or not deficit or deficit <= 0 then return end

    -- best overall (cheapest that covers; else biggest affordable), and best per spell
    -- heals over time are too slow to answer missing health on their own: they only get the gold mark
    local all = {}
    for _, s in ipairs(HS.spells) do
        if not HS.HOT[s.name] then
            for _, r in ipairs(HS.VisibleRanks(s)) do all[#all + 1] = r end
        end
    end
    local best = HS.Best(deficit, all)
    local rowBest = {}
    if db.rowBest then
        for _, s in ipairs(HS.spells) do
            local rb = HS.Best(deficit, HS.VisibleRanks(s))
            if rb then rowBest[rb] = true end
        end
    end
    for _, b in ipairs(buttons) do
        local r = b.rankInfo
        if r and b:IsShown() then
            if r == best then
                b.best:SetVertexColor(0.3, 1, 0.3); b.best:SetAlpha(1); b.best:Show()
            elseif rowBest[r] then
                b.best:SetVertexColor(1, 0.85, 0.2); b.best:SetAlpha(0.5); b.best:Show()
            end
        end
    end
end

-------------------------------------------------------------------------------
-- frame
-------------------------------------------------------------------------------
local function savePos()
    local db = HS.DB()
    local p, _, rp, x, y = bar:GetPoint(1)
    db.point = { p, rp, x, y }
end

local function create()
    local db = HS.DB()
    bar = CreateFrame("Frame", "HealScoutBar", UIParent,
        "SecureHandlerStateTemplate" .. (BackdropTemplateMixin and ",BackdropTemplate" or ""))
    bar:SetSize(160, 60)
    if db.point then bar:SetPoint(db.point[1], UIParent, db.point[2], db.point[3], db.point[4])
    else bar:SetPoint("CENTER", UIParent, "CENTER", 0, -180) end
    bar:SetFrameStrata("MEDIUM"); bar:SetClampedToScreen(true); bar:SetMovable(true)
    if bar.SetBackdrop then
        bar:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 } })
        bar:SetBackdropColor(0, 0, 0, 0.6); bar:SetBackdropBorderColor(0.94, 0.94, 0.63, 0.8)
    end
    local drag = CreateFrame("Frame", nil, bar)
    drag:SetPoint("TOPLEFT", 4, -3); drag:SetPoint("TOPRIGHT", -4, -3); drag:SetHeight(HEAD_H)
    drag:EnableMouse(true); drag:RegisterForDrag("LeftButton")
    drag:SetScript("OnDragStart", function()
        if not HS.DB().locked and not InCombatLockdown() then bar:StartMoving() end
    end)
    drag:SetScript("OnDragStop", function() bar:StopMovingOrSizing(); savePos() end)
    drag:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" and HS.OpenOptions then HS.OpenOptions() end
    end)
    header = drag:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    header:SetPoint("LEFT", 4, 0); header:SetPoint("RIGHT", -4, 0); header:SetJustifyH("LEFT")
    editText = bar:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    editText:SetPoint("BOTTOMLEFT", 8, 6)
    editText:SetText("/healscout edit again when done")
    editText:Hide()

    -- keep the highlight fresh: target / health / mana events, plus a slow refresh of the numbers
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("PLAYER_TARGET_CHANGED")
    ev:RegisterEvent("PLAYER_REGEN_ENABLED")
    ev:RegisterUnitEvent("UNIT_HEALTH", "target", "player")
    ev:RegisterUnitEvent("UNIT_MAXHEALTH", "target", "player")
    if UnitGetIncomingHeals then ev:RegisterUnitEvent("UNIT_HEAL_PREDICTION", "target", "player") end
    ev:RegisterUnitEvent("UNIT_POWER_UPDATE", "player")
    local dirty, nextNumbers = true, 0
    ev:SetScript("OnEvent", function(_, e)
        if e == "PLAYER_REGEN_ENABLED" and layoutPending then pcall(HS.Layout) end
        dirty = true
    end)
    ev:SetScript("OnUpdate", function()
        local now = GetTime()
        if now >= nextNumbers then
            nextNumbers = now + 2
            local ok, err = pcall(HS.RefreshNumbers)
            if not ok then HS.LogError("numbers", err) end
            dirty = true
        end
        if dirty and bar:IsVisible() then
            dirty = false
            local ok, err = pcall(HS.UpdateHighlight)
            if not ok then HS.LogError("highlight", err) end
        end
    end)
end

function HS.ToggleBar()
    if InCombatLockdown() then msg("can't show or hide the bar during combat") return end
    local db = HS.DB()
    db.shown = not db.shown
    if HS.editing and not db.shown then HS.editing = false end
    HS.Layout()
    msg(db.shown and "bar shown" or "bar hidden (/healscout to show it again)")
end

function HS.ToggleEdit()
    if InCombatLockdown() then msg("not during combat") return end
    HS.editing = not HS.editing
    if HS.editing then msg("edit mode: click a rank to hide or show it; /healscout edit again when done") end
    HS.Layout()
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function()
    local ok, err = pcall(create)
    if not ok then HS.LogError("create", err); msg("bar failed to load: " .. tostring(err)) return end
    -- the first layout runs after the spell scan in Core (PLAYER_LOGIN + 0.5s)
    local db = HS.DB()
    if db.shown == nil then db.shown = HS.HEALS[HS.PlayerClass() or ""] ~= nil end   -- off for non-healers
end)
