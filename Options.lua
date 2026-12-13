-- HealScout options: Esc > Options > AddOns > HealScout.

local HS = HealScout
if not HS then return end
local msg = HS.msg

local function ui() return HS.DB() end
local function refresh() end
local function relayout() if not InCombatLockdown() and HS.Layout then pcall(HS.Layout) end end
local function renumber() pcall(HS.RefreshNumbers); if HS.UpdateHighlight then pcall(HS.UpdateHighlight) end end

local function radio(key, value, label, tip, apply)
    return { type = "check", label = label, tip = tip,
        get = function() local d = HS.DB(); return d and d[key] == value end,
        set = function() local d = HS.DB(); if d then d[key] = value end; if apply then apply() end end }
end

local PAGES = {
    {
        name = "HealScout",
        intro = "A floating bar with every rank of your healing spells. Each button always casts the same rank on your "
            .. "target; the green glow marks the cheapest rank that covers your target's missing health (gold: the best "
            .. "rank of each spell). WoW doesn't let addons change what a button casts in combat, so you still click.",
        options = {
            { type = "header", label = "Bar" },
            { type = "check", key = "shown", label = "Show the bar", apply = relayout },
            { type = "check", key = "onlyFriendly", label = "Only show it when you target a friendly player", apply = relayout },
            { type = "check", key = "locked", label = "Lock its position", tip = "Unlocked: drag the bar by its top line." },
            { type = "slider", key = "scale", label = "Scale", min = 0.6, max = 1.6, step = 0.05,
              fmt = function(v) return ("%d%%"):format(v * 100 + 0.5) end, apply = relayout },
            { type = "button", label = "Choose ranks (edit mode)", run = function() HS.ToggleEdit() end },
            { type = "header", label = "Casting" },
            { type = "check", key = "selfCast", label = "Heal yourself when you have no friendly target", apply = relayout },
            radio("castBy", "macro", "Cast by name and rank: /cast Heal(Rank 2)", "The usual way.", relayout),
            radio("castBy", "id", "Cast by spell ID", "Try this if a button casts the wrong rank or nothing at all.", relayout),
            { type = "header", label = "Choosing the best rank" },
            { type = "check", key = "spellPower", label = "Add an estimate of your +healing to each rank",
              tip = "Classic coefficients (cast time / 3.5) with Forever's downranking falloff. Turn this off if the "
                  .. "spell tooltips already include your +healing.", apply = renumber },
            { type = "check", key = "incoming", label = "Count heals already on their way to the target" },
            { type = "check", key = "rowBest", label = "Also mark the best rank of each spell (gold)" },
            { type = "header", label = "Testing" },
            { type = "button", label = "Record a probe (/healscout probe)", run = function() HS.Probe() end },
            { type = "text", label = "|cffa0a0a0Probe results are saved to WTF/Account/<account>/SavedVariables/HealScout.lua "
                .. "when you /reload or log out. Please send that file with your feedback.|r" },
        },
    },
}

local function label(parent, text, template)
    local fs = parent:CreateFontString(nil, "ARTWORK", template or "GameFontHighlight")
    fs:SetJustifyH("LEFT"); fs:SetText(text)
    return fs
end

local function addTooltip(frame, title, tip)
    if not tip then return end
    frame:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(title, 1, 0.82, 0); GameTooltip:AddLine(tip, 1, 1, 1, true); GameTooltip:Show()
    end)
    frame:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

local function setValue(opt, v)
    local u = ui(); if not u then return end
    u[opt.key] = v
    if opt.apply then pcall(opt.apply, v) end
    refresh()
end

local function makeCheck(parent, opt)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(26, 26)
    local text = label(cb, opt.label); text:SetPoint("LEFT", cb, "RIGHT", 4, 0)
    if type(cb.Text) == "table" and cb.Text.SetText then cb.Text:SetText("") end
    cb:SetScript("OnClick", function(self)
        if opt.set then opt.set(self:GetChecked() and true or false) else setValue(opt, self:GetChecked() and true or false) end
        local page = parent
        if page and page.resync then page.resync() end
    end)
    addTooltip(cb, opt.label, opt.tip)
    cb.sync = function()
        if opt.get then cb:SetChecked(opt.get() and true or false) return end
        local u = ui(); cb:SetChecked(u and u[opt.key] and true or false)
    end
    return cb, 30
end

local function makeSlider(parent, opt)
    local holder = CreateFrame("Frame", nil, parent); holder:SetSize(420, 40)
    local title = label(holder, opt.label); title:SetPoint("TOPLEFT", 4, 0)
    local value = label(holder, "", "GameFontNormal"); value:SetPoint("LEFT", title, "RIGHT", 8, 0)
    local s = CreateFrame("Slider", nil, holder, BackdropTemplateMixin and "BackdropTemplate" or nil)
    s:SetOrientation("HORIZONTAL"); s:SetSize(220, 16); s:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 2, -6)
    if s.SetBackdrop then
        s:SetBackdrop({ bgFile = "Interface\\Buttons\\UI-SliderBar-Background",
            edgeFile = "Interface\\Buttons\\UI-SliderBar-Border", tile = true, tileSize = 8, edgeSize = 8,
            insets = { left = 3, right = 3, top = 6, bottom = 6 } })
    end
    s:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    s:SetMinMaxValues(opt.min, opt.max); s:SetValueStep(opt.step)
    if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
    s:EnableMouseWheel(true)
    s:SetScript("OnMouseWheel", function(self, d) self:SetValue(self:GetValue() + d * opt.step) end)
    local syncing = false
    s:SetScript("OnValueChanged", function(_, v)
        v = math.floor(v / opt.step + 0.5) * opt.step
        value:SetText(opt.fmt and opt.fmt(v) or tostring(v))
        if not syncing then setValue(opt, v) end
    end)
    holder.sync = function()
        local u = ui(); syncing = true
        local v = (u and u[opt.key]) or opt.min
        s:SetValue(v); value:SetText(opt.fmt and opt.fmt(v) or tostring(v))
        syncing = false
    end
    return holder, 46
end

local function makeButton(parent, opt)
    local ok, b = pcall(CreateFrame, "Button", nil, parent, "UIPanelButtonTemplate")
    if not ok or not b then
        b = CreateFrame("Button", nil, parent)
        local t = b:CreateFontString(nil, "ARTWORK", "GameFontNormal"); t:SetAllPoints()
        b.SetText = function(_, s) t:SetText(s) end
    end
    b:SetSize(220, 22); b:SetText(opt.label)
    b:SetScript("OnClick", function() pcall(opt.run); refresh() end)
    return b, 30
end

local function buildPage(page)
    local f = CreateFrame("Frame"); f.name = page.name; f:Hide()
    local title = label(f, page.name, "GameFontNormalLarge"); title:SetPoint("TOPLEFT", 16, -16)
    local y = -44
    if page.intro then
        local intro = label(f, page.intro, "GameFontHighlightSmall")
        intro:SetPoint("TOPLEFT", 16, y); intro:SetPoint("RIGHT", f, "RIGHT", -16, 0); intro:SetWordWrap(true)
        y = y - 40
    end
    local widgets = {}
    for _, opt in ipairs(page.options) do
        local w, h
        if opt.type == "header" then w = label(f, opt.label, "GameFontNormal"); h = 22; y = y - 6
        elseif opt.type == "text" then
            w = label(f, opt.label, "GameFontHighlightSmall"); w:SetPoint("RIGHT", f, "RIGHT", -16, 0); w:SetWordWrap(true); h = 36
        elseif opt.type == "check" then w, h = makeCheck(f, opt)
        elseif opt.type == "slider" then w, h = makeSlider(f, opt)
        elseif opt.type == "button" then w, h = makeButton(f, opt) end
        if w then
            w:SetPoint("TOPLEFT", f, "TOPLEFT", opt.type == "header" and 16 or 20, y)
            if w.sync then widgets[#widgets + 1] = w end
            y = y - h
        end
    end
    f.resync = function() for _, w in ipairs(widgets) do pcall(w.sync) end end
    f:SetScript("OnShow", f.resync)
    f.OnCommit, f.OnDefault, f.OnRefresh = function() end, function() end, function() end
    return f
end

local mainCategory

local function register()
    if mainCategory then return end
    local frames = {}
    for i, page in ipairs(PAGES) do frames[i] = buildPage(page) end
    if Settings and Settings.RegisterCanvasLayoutCategory then
        for i, f in ipairs(frames) do
            local cat
            if i == 1 then cat = Settings.RegisterCanvasLayoutCategory(f, f.name); mainCategory = cat
            else cat = Settings.RegisterCanvasLayoutSubcategory(mainCategory, f, f.name) end
            Settings.RegisterAddOnCategory(cat)
        end
    elseif InterfaceOptions_AddCategory then
        for _, f in ipairs(frames) do InterfaceOptions_AddCategory(f) end
        mainCategory = frames[1]
    end
end

function HS.OpenOptions()
    if InCombatLockdown and InCombatLockdown() then msg("options can't open during combat") return end
    if Settings and Settings.OpenToCategory and mainCategory then
        Settings.OpenToCategory((mainCategory.GetID and mainCategory:GetID()) or mainCategory.ID)
    elseif InterfaceOptionsFrame_OpenToCategory and mainCategory then
        InterfaceOptionsFrame_OpenToCategory(mainCategory); InterfaceOptionsFrame_OpenToCategory(mainCategory)
    end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function()
    local ok, err = pcall(register)
    if not ok then msg("options failed to register: " .. tostring(err)) end
end)
