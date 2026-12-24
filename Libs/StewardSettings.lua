-- Per-addon bridge. The host continues to own its live options and events.
-- No whole saved database, character record or arbitrary table is serialized.
local addon, ns = ...
local library = LibStub("StewardProfiles-1.0")
local storeKey = addon.."ProfilesDB"
local model, spec, panel, redraw
local events = CreateFrame("Frame")

local function valid(key, value, default)
    local rule = spec.rules and spec.rules[key]
    if type(rule) == "function" then return rule(value) end
    if type(value) ~= type(default) then return false end
    if type(value) == "boolean" then return true end
    if type(value) == "number" then
        return rule and value >= rule[1] and value <= rule[2] and (not rule[3] or value%1 == 0)
    end
    if rule then
        for _, option in ipairs(rule) do if value == option then return true end end
    end
    return false
end

local function validate(values)
    if type(values) ~= "table" then return false end
    for key in pairs(values) do if spec.defaults[key] == nil then return false end end
    for key, default in pairs(spec.defaults) do
        if not valid(key, values[key], default) then return false end
    end
    return true
end

local function read()
    local live, out = spec.read(), {}
    for key, default in pairs(spec.defaults) do
        local value = live[key]
        if not valid(key, value, default) then value = default end
        out[key] = value
    end
    return out
end

local function capture()
    if not model then return end
    local _, current = model:Current()
    for key, value in pairs(read()) do current[key] = value end
end

local function apply(_, values)
    local old = read()
    for key, value in pairs(values) do
        if old[key] ~= value then
            spec.write(values, old)
            break
        end
    end
    if redraw then redraw() end
end

local function open()
    if model then return model end
    if not spec or (spec.ready and not spec.ready()) then return end
    local store = _G[storeKey] or {}
    local seed = read()
    -- Formerly account-wide fields are live caches. Keep the original
    -- defaults for unseen characters, never the last character's edits.
    if type(store) == "table" and type(store.initial) == "table" then
        for key, value in pairs(store.initial) do
            if seed[key] ~= nil and valid(key, value, spec.defaults[key]) then seed[key] = value end
        end
    end
    local m, reason = library:Open(store, seed, {
        key=addon, title=spec.title, note=spec.note, prefix=addon.."!1!",
        defaults=function() return spec.defaults end, validate=validate, changed=apply,
    })
    if not m then return nil, reason end
    local _, active = m:Current()
    if not validate(active) then return nil, "This profile has incompatible settings." end
    if not store.initial then
        store.initial = {}
        for key, value in pairs(seed) do
            if spec.account == true or (spec.account and spec.account[key]) then store.initial[key] = value end
        end
    end
    _G[storeKey], model = store, m
    -- Include edits from slash commands, drag handlers and existing settings
    -- panels even if the dialog stayed open while the player made them.
    local change, encode = m.Change, m.Encode
    function m:Change(...) capture(); return change(self, ...) end
    function m:Encode() capture(); return encode(self) end
    apply(m:Current())
    return m
end

function ns.StartProfiles()
    if not InCombatLockdown() then return open() end
end

function ns.ShowProfiles()
    if InCombatLockdown() then print(spec.title.." - Open profiles after combat."); return end
    local m, reason = open()
    if not m then
        print(spec.title.." - "..(reason or "Settings are still loading."))
        return
    end
    capture()
    m:Show()
end

-- Small brokers without an existing settings category get a visible entry
-- point and the same live controls as their commands.
local function registerPanel()
    if panel or not spec.panel or not Settings or not Settings.RegisterCanvasLayoutCategory then return end
    panel = CreateFrame("Frame")
    panel.name = spec.title
    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText(spec.title)
    local function button(text, y, onClick, width)
        local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        b:SetSize(width or 265, 25)
        b:SetPoint("TOPLEFT", 16, y)
        b:SetText(text)
        b:SetScript("OnClick", onClick)
        return b
    end
    button("Profiles", -52, ns.ShowProfiles, 130)
    if ns.ShowWhatsNew then
        local news=button("What's New", -52, ns.ShowWhatsNew, 130)
        news:ClearAllPoints()
        news:SetPoint("TOPLEFT",154,-52)
    end
    local note = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    note:SetPoint("TOPLEFT", 16, -88)
    note:SetWidth(420)
    note:SetJustifyH("LEFT")
    note:SetText(spec.note)
    local controls = {}
    for i, field in ipairs(spec.panel) do
        local key, label, values, format = unpack(field)
        local b = button(label, -134-(i-1)*32, function()
            if InCombatLockdown() or not open() then return end
            local current = read()
            if values then
                local index = 0
                for n, v in ipairs(values) do if current[key] == v then index = n end end
                current[key] = values[index % #values + 1]
            else current[key] = not current[key] end
            apply(nil, current)
            capture()
        end)
        controls[i] = function(live)
            local value = live[key]
            if format then value = format(value)
            elseif type(value) == "boolean" then value = value and "On" or "Off" end
            b:SetText(label.."   "..tostring(value))
        end
    end
    redraw = function()
        if not model then return end
        local live = read()
        for _, draw in ipairs(controls) do draw(live) end
    end
    panel:SetScript("OnShow", function() open(); redraw() end)
    Settings.RegisterAddOnCategory(Settings.RegisterCanvasLayoutCategory(panel, spec.title))
end

function ns.RegisterProfiles(options)
    spec = options
    events:RegisterEvent("PLAYER_LOGIN")
    events:RegisterEvent("PLAYER_ENTERING_WORLD")
    events:RegisterEvent("PLAYER_LOGOUT")
    events:RegisterEvent("PLAYER_REGEN_ENABLED")
    events:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_LOGOUT" then capture(); return end
        if not model and not InCombatLockdown() then open() end
        registerPanel()
    end)
end
