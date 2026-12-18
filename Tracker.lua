-- A single Daylight slot. SPF keeps ownership of RestedXP and the journey.
-- The viewer stays native. Only its transient screen placement changes.
local addon, G = ...
if not (DaylightUI and DaylightUI.API) then return end
local ui = DaylightUI
local api = ui.API
local events = CreateFrame("Frame")
local dock, hidden, disabled, quitting, queued, folded, requested
local watched, wrapped = {}, {}
local refresh
local function queue()
    if queued or quitting then return end
    queued = true
    C_Timer.After(0, function()
        queued = nil
        if not quitting and G.ready and not InCombatLockdown() then refresh() end
    end)
end

local function watch(f)
    if not f or watched[f] then return end
    watched[f] = true
    f:HookScript("OnShow", queue)
    f:HookScript("OnHide", queue)
    f:HookScript("OnSizeChanged", queue)
end

local function getRXP()
    if _G.RXP then return _G.RXP end
    local ace = LibStub and LibStub("AceAddon-3.0", true)
    return ace and ace:GetAddon("RXPGuides", true)
end

local function rxpWindow()
    local rxp = getRXP()
    if not rxp then return end
    local v = rxp.v2
    local check = v and (v.IsEnabled or v.IsGuideWindowEnabled)
    if check then
        local ok, on = pcall(check, v)
        if ok and on then
            local w = v.state and v.state.guideWindow
            return w and w.frame
        end
    end
    return rxp.RXPFrame or _G.RXPFrame
end

local function releaseRXP()
    if not hidden then return end
    local f = hidden
    hidden = nil
    local rxp = getRXP()
    local p = rxp and rxp.settings and rxp.settings.profile
    if f == rxpWindow() and not (p and (p.showEnabled == false or p.hideGuideWindow)) then f:Show() end
end

local function limit(t, max)
    if not dock or dock.t ~= t or type(max) ~= "number" then return max end
    return math.max(math.min(100, max), max - dock.reserve)
end

-- SPF animates the quest list anchor. Keep its *incoming* offset, even
-- mid-animation, so repeated updates cannot compound our reservation.
local placing
local function place(d)
    local p = d.base
    if not p then return end
    if InCombatLockdown() then d.pending = true; return end
    d.pending = nil
    placing = true
    local up = p[1] == "BOTTOMRIGHT"
    d.t.view:SetPoint(p[1], p[2], p[3], p[4], p[5] + (up and d.reserve or -d.reserve))
    placing = nil
    local gap = up and d.bottomGap or d.gap
    if d.up ~= up or d.pad ~= d.lastPad or gap ~= d.lastGap then
        d.lastGap = gap
        d.up, d.lastPad = up, d.pad
        d.slot:ClearAllPoints()
        d.slot:SetPoint(up and "TOPRIGHT" or "BOTTOMRIGHT", d.t.view,
            up and "BOTTOMRIGHT" or "TOPRIGHT", d.pad, up and -gap or gap)
    end
end

local function observe(q, t)
    if wrapped[t] then return wrapped[t] end
    if not (api and api.For and q.Scroll and q.Scroll.Set and q.Layout and q.Layout.WouldMoveItems) then return end
    local me = api.For(addon)
    if not (me and me.Wrap) then return end
    local hook = me.Wrap(q.Scroll, "Set", function(original, h, max, ...)
        return original(h, limit(t, max), ...)
    end)
    if not hook then return end
    local check = me.Wrap(q.Layout, "WouldMoveItems", function(original, old, new, v, ...)
        if dock and dock.t == t and type(v) == "table" then
            local copy = {}
            for k, val in pairs(v) do copy[k] = val end
            copy.max = limit(t, v.max)
            v = copy
        end
        return original(old, new, v, ...)
    end)
    if not check then me.Unhook(hook); return end
    hooksecurefunc(t.view, "SetPoint", function(view)
        if placing or not dock or dock.t ~= t then return end
        local p = {view:GetPoint(1)}
        if p[2] == t.holder and (p[1] == "TOPRIGHT" or p[1] == "BOTTOMRIGHT") then
            dock.base = p
            place(dock)
        end
    end)
    watch(t.holder)
    watch(t.view)
    wrapped[t] = true
    return true
end

local function reflow(d)
    local t = d.t
    place(d)
    if t.SetHeight and t.contentHeight then t.SetHeight(t.contentHeight, false) end
    if d.q.Items and d.q.Items.Follow then d.q.Items.Follow() end
end

local function detach()
    local d = dock
    if not d then return end
    dock = nil
    d.master:SetParent(d.parent)
    d.f:ClearAllPoints()
    for _, point in ipairs(d.points) do d.f:SetPoint(unpack(point)) end
    d.f:SetClampedToScreen(d.clamped)
    d.slot:Hide()
    d.reserve = 0
    reflow(d)
end

local slot, clip, title, panel, prev, nextPage
local function scroll(delta)
    if not dock or InCombatLockdown() then return end
    dock.scroll = math.max(0, math.min(dock.overflow, dock.scroll - delta))
    queue()
end

local function createSlot(q)
    slot = CreateFrame("Frame", nil, UIParent)
    slot:Hide()
    panel = CreateFrame("Frame", nil, slot)
    panel:SetFrameStrata("LOW")
    panel:SetPoint("TOPLEFT")
    panel:SetPoint("TOPRIGHT")
    panel:EnableMouse(false)
    clip = CreateFrame("Frame", nil, slot)
    clip:SetClipsChildren(true)
    clip:EnableMouseWheel(true)
    clip:SetScript("OnMouseWheel", function(_, n) scroll(n * 32) end)
    title = CreateFrame("Button", nil, slot)
    title:SetPoint("TOPLEFT")
    title:SetPoint("TOPRIGHT")
    title.label = ui.Style.Text(title, 12, "LEFT", q.MEDIA and q.MEDIA.font)
    title.label:SetWordWrap(false)
    title.rule = title:CreateTexture(nil, "ARTWORK")
    title.rule:SetTexture("Interface\\Buttons\\WHITE8X8")
    title.chevron = title:CreateTexture(nil, "ARTWORK")
    title.chevron:SetTexture(q.Look.CHEVRON)
    title:SetScript("OnEnter", function() q.Rows.LightChevron(title, true) end)
    title:SetScript("OnLeave", function() q.Rows.LightChevron(title, false) end)
    title:SetScript("OnClick", function() folded = not folded; queue() end)
    local function arrow(up)
        local b = CreateFrame("Button", nil, title)
        local texture = "Interface\\Buttons\\UI-ScrollBar-Scroll"..(up and "Up" or "Down").."Button-"
        b:SetNormalTexture(texture.."Up")
        b:SetPushedTexture(texture.."Down")
        b:SetDisabledTexture(texture.."Disabled")
        b:SetSize(20, 20)
        b:SetPoint("RIGHT", title.chevron, "LEFT", up and -27 or -6, 0)
        b:SetScript("OnClick", function() scroll((up and 1 or -1) * math.max(32, dock.height - 20)) end)
        return b
    end
    prev, nextPage = arrow(true), arrow(false)
    if ui.Fade and ui.Fade.Register then
        local frames = {slot}
        ui.Fade.Register({key="Quests.tracker.guideSteward", scope="Quests", path="fade",
            frames=function() return frames end, over=function() return slot:IsVisible() and slot:IsMouseOver() end})
    end
end

-- Use the same typography, colors and measurements as Daylight's pinned
-- Quests row. The native viewer keeps its own tabs and step controls.
local function header(d, boxed, pad)
    local q, t = d.q, d.t
    local look, metrics = t.Look(), q.Layout
    local size, arrow = look.s.header, q.Rows.CHEVRON
    local top = (boxed and pad[2] or 0) + metrics.HEADER_TOP
    local ruleY = top + size + metrics.LEADING + metrics.HEADER_PAD
    local height = ruleY + metrics.HEADER_LINE + metrics.HEADER_GAP
    local x = d.pad
    ui.Style.SetTextSize(title.label, size)
    q.Look.PaintText(title.label, look, "header", ui.Style.Upper("Zygor"))
    title.label:SetPoint("TOPLEFT", title, "TOPLEFT", x, -top)
    title.label:SetPoint("RIGHT", title, "RIGHT", -(x + arrow + 48), 0)
    title.chevron:SetSize(arrow, arrow)
    title.chevron:SetPoint("TOPRIGHT", title, "TOPRIGHT", -x, -top - 1)
    title.chevron:SetRotation(folded and math.pi / 2 or 0)
    q.Rows.LightChevron(title, title:IsMouseOver(), true)
    q.Look.PaintTexture(title.rule, look, "headerLine", .9)
    title.rule:SetPoint("TOPLEFT", title, "TOPLEFT", x, -ruleY)
    title.rule:SetPoint("TOPRIGHT", title, "TOPRIGHT", -x, -ruleY)
    title.rule:SetHeight(metrics.HEADER_LINE)
    title:SetHeight(height)
    panel:SetShown(boxed and t.holder:IsVisible())
    if boxed then
        -- Back the rounded top corners of the native viewer, without
        -- painting a second background behind its step text.
        panel:SetHeight(height + (folded and 0 or 6))
        api.Skin(panel, {look="Quests", panel=true})
    end
    return height
end

local function attach(z, q, t)
    local f, master = z.Frame, z.Frame:GetParent()
    local p = {t.view:GetPoint(1)}
    if master == UIParent or not master or master ~= (z.MasterFrame or _G.ZygorGuidesViewerFrameMaster)
        or master:GetParent() ~= UIParent or p[2] ~= t.holder
        or (p[1] ~= "TOPRIGHT" and p[1] ~= "BOTTOMRIGHT") or f:GetNumPoints() == 0 then return end
    if not observe(q, t) then return end
    if not slot then createSlot(q) end
    local points = {}
    for i=1,f:GetNumPoints() do points[i] = {f:GetPoint(i)} end
    dock = {t=t, q=q, f=f, master=master, parent=master:GetParent(), base=p, slot=slot,
        points=points, clamped=f:IsClampedToScreen(), reserve=0, scroll=0}
    -- Keep Zygor's master anchor and saved window dimensions untouched.
    slot:Show()
    master:SetParent(clip)
    f:SetClampedToScreen(false)
    if not watched[z] then
        watched[z] = true
        if z.ReanchorFrame then hooksecurefunc(z, "ReanchorFrame", queue) end
    end
end

local function layout(z, d)
    local t, f = d.t, d.f
    local scale = t.view:GetEffectiveScale()
    local pad = t.BOX_PAD or {8, 6}
    local boxed = api.GetSetting("Quests", "box") == true
    d.pad, d.gap = boxed and pad[1] or 0, (boxed and pad[2] or 0) + 6
    d.bottomGap = (boxed and (pad[3] or pad[2]) or 0) + 6
    local headerHeight = header(d, boxed, pad)
    local width = t.Width() + 2*d.pad
    local max = tonumber(api.GetSetting("Quests", "maxHeight")) or 560
    -- Scale the surrounding viewport, never write the viewer's profile or
    -- resizer. Its tabs, scroll area and buttons stay on the same scale.
    local ratio = (width - 4) / f:GetWidth()
    local natural = math.ceil(f:GetHeight() * ratio) + 4
    local height = math.min(natural, math.max(32, math.min(310, math.floor(max * .45), max - 100 - headerHeight - 6)))
    if z.CurrentStep ~= d.step or z.CurrentGuide ~= d.guide then
        d.step, d.guide, d.scroll = z.CurrentStep, z.CurrentGuide, 0
    end
    d.height, d.overflow = height, natural - height
    d.scroll = math.min(d.scroll, d.overflow)
    local body = folded and 0 or height
    local total = headerHeight + body
    local factor = f:GetEffectiveScale() / clip:GetEffectiveScale()
    local zoom = ratio / factor
    slot:SetScale(scale / UIParent:GetEffectiveScale())
    slot:SetSize(width, total)
    clip:SetScale(zoom)
    local visible = not folded and t.holder:IsVisible()
    clip:SetSize(width / zoom, (visible and height or 1) / zoom)
    if d.zoom ~= zoom or d.headerHeight ~= headerHeight then
        d.zoom, d.headerHeight = zoom, headerHeight
        clip:ClearAllPoints()
        clip:SetPoint("TOP", slot, "TOP", 0, -headerHeight / zoom)
    end
    local y = ((visible and d.scroll or 0) - 2) / ratio
    local p, rel, rp, _, oldY = f:GetPoint(1)
    if p ~= "TOP" or rel ~= clip or rp ~= "TOP" or math.abs(y - oldY) > .01 then
        f:ClearAllPoints()
        f:SetPoint("TOP", clip, "TOP", 0, y)
    end
    prev:SetShown(visible and d.overflow > 0)
    nextPage:SetShown(visible and d.overflow > 0)
    prev:SetEnabled(d.scroll > 0)
    nextPage:SetEnabled(d.scroll < d.overflow)
    -- Hiding a viewer ancestor writes enable_viewer=false in Zygor.
    clip:SetAlpha(visible and 1 or 0)
    clip:EnableMouseWheel(visible and d.overflow > 0)
    -- The quest box already contributes its top padding at the stack origin.
    local reserve = total + 6
    if d.pending or reserve ~= d.reserve or max ~= d.max or d.pad ~= d.lastPad or (d.up and d.bottomGap or d.gap) ~= d.lastGap then
        d.reserve, d.max = reserve, max
        reflow(d)
    end
    title:SetShown(t.holder:IsVisible())
end

local mode = "zygor"
-- Share the visible choices across Daylight, Guide Steward and WoW Settings.
-- Keep the complete set of saved values valid across different addon sets.
local order = {"zygor", "none"}
local function integratedRXP()
    local loaded = C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
    return loaded and (loaded("DaylightSPF") or loaded("DaylightUI_ShortestPathForever")) and getRXP()
end
local function viewer()
    return _G.ZGV or _G.ZygorGuidesViewer
end

local function target()
    local module = ui:GetModule("Quests")
    local q = module and module.enabled and module.ns
    local t = q and q.Tracker
    if t and t.built and t.holder and t.view and t.Width and t.Width() > 10 then return q, t end
end

local function showZygor()
    local z = viewer()
    if not (z and z.Frame and z.db and z.db.profile) then return false end
    if not z.Frame:IsShown() then
        if not z.SetVisible then return false end
        z:SetVisible(nil, true)
    end
    folded = false
    queue()
    return true
end

refresh = function()
    local z = viewer()
    local f = z and z.Frame
    local q, t = target()
    local r = rxpWindow()
    watch(f)
    watch(r)
    if requested and not disabled and z and z.db and z.Frame and not z.loading then
        requested = nil
        showZygor()
    end
    local integrated = integratedRXP()
    order[3] = integrated and "auto" or nil
    order[4] = integrated and "rxp" or nil
    local want = not disabled and (mode == "zygor" or mode == "auto") and t and f and f:IsShown()
        and f:GetWidth() > 1 and f:GetHeight() > 1 and z.db and z.db.profile and not z.loading
    if dock and (not want or dock.f ~= f or dock.t ~= t) then detach() end
    if want and not dock then attach(z, q, t) end
    -- Hide the RXP display only after we have somewhere to put Zygor.
    -- SPF's own visibility hooks release its reserved space. Leave ordinary
    -- floating RXP windows alone when there is no Daylight integration.
    local suppress = integrated and not disabled and t and (mode == "none" or dock)
    if hidden and (hidden ~= r or not suppress) then releaseRXP() end
    if suppress and r and r:IsShown() then
        hidden = r
        r:Hide()
    end
    if dock then layout(z, dock) end
end

local names = {auto="Automatic", rxp="RestedXP", zygor="Zygor", none="None"}
local validModes = {"zygor", "none", "auto", "rxp"}
local function setMode(value, user)
    if not names[value] then return end
    mode, folded, requested = value, false, user and value == "zygor"
    queue()
end

local bridge = {}
function bridge.Option()
    return {type="dropdown", label="Embedded guide", values=names, order=order,
        desc="Zygor docks above your quests. None returns the viewer to its floating position. Your travel arrow stays unchanged.",
        get=function() return mode end, default=function() return "zygor" end,
        set=function(value) setMode(value, true) end}
end
function bridge.UsesZygor()
    if disabled then return false end
    if mode ~= "auto" then return mode == "zygor" end
    local r = integratedRXP() and rxpWindow()
    return dock ~= nil or not (r and r:IsShown())
end
function bridge.ActionLabel()
    if not disabled and mode == "none" then return "Left-click opens embedded guide settings" end
    return bridge.UsesZygor() and "Left-click opens Zygor" or "Left-click opens RestedXP"
end
function bridge.Open()
    if not disabled and mode == "none" and api.OpenOptions then
        api.OpenOptions("plugin:"..addon)
        return true
    end
    if not bridge.UsesZygor() then return false end
    if InCombatLockdown() then requested = true; queue()
    elseif not showZygor() then print("Zygor for Daylight - The viewer is still loading.") end
    return true
end

local plugin = ui:RegisterPlugin(addon, {needs={1, 3}, title="Zygor for Daylight", short="Dock",
    blurb="Dock the native Zygor guide in the Daylight quest tracker."})
if not plugin or plugin.off then return end
_G.ZygorForDaylight = bridge
local pluginAPI = api.For(addon)
pluginAPI.On("StyleChanged", queue)
pluginAPI.On("SettingChanged", function(scope)
    if scope == "Quests" or scope == "general" then queue() end
end)
ui:RegisterModule("ZygorForDaylightTracker", {
    plugin=addon, label="Guide window", defaults={},
    options={pages={{id="main", label="Guide window", groups={{label="Quest tracker", items={
        bridge.Option(),
        {type="button", label="Zygor viewer", text="Show and dock", func=function()
            setMode("zygor", true)
        end},
        {type="button", label="Zygor for Daylight", text="Profiles", func=function() G.ShowProfiles() end},
    }}}}}},
    OnEnable=function() disabled=false; queue() end,
    OnDisable=function() disabled=true; queue() end,
})

G.RegisterProfiles({
    title="Zygor for Daylight", note="Choose the guide shown in Daylight. Guide progress and travel settings stay with their respective addons.",
    defaults={embeddedGuide="zygor"}, rules={embeddedGuide=validModes},
    panel={{"embeddedGuide","Embedded guide",order,function(v) return names[v] end}},
    read=function() return {embeddedGuide=mode} end,
    write=function(v) setMode(v.embeddedGuide, G.ready) end,
})

for _, event in ipairs({"PLAYER_LOGIN","PLAYER_ENTERING_WORLD","PLAYER_REGEN_ENABLED","ADDON_LOADED",
    "DISPLAY_SIZE_CHANGED","UI_SCALE_CHANGED","PLAYER_LOGOUT"}) do events:RegisterEvent(event) end
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGOUT" then
        quitting = true
        -- The frame tree is discarded. Reparenting here resizes the viewer after
        -- its saved-variable defaults may already have been removed.
        return
    end
    if event == "PLAYER_LOGIN" then G.ready = true end
    queue()
end)

-- Zygor finishes building its viewer asynchronously. Catch replacement
-- windows, completed startup and settings changes without polling geometry
-- or rewriting stable anchors each frame.
local lastZ, lastF, lastR, lastT, lastStep, lastGuide, lastMax, lastWidth, lastScale, lastLoad, lastTrackerScale, lastBox
C_Timer.NewTicker(.5, function()
    if not G.ready or disabled or quitting then return end
    local z, r = viewer(), rxpWindow()
    local _, t = target()
    local f, step, guide, loading = z and z.Frame, z and z.CurrentStep, z and z.CurrentGuide, z and z.loading
    local max, width, scale = t and api.GetSetting("Quests","maxHeight"), t and t.Width(), f and f:GetScale()
    local ts, box = t and t.view:GetEffectiveScale(), t and api.GetSetting("Quests","box")
    if z ~= lastZ or f ~= lastF or r ~= lastR or t ~= lastT or step ~= lastStep or guide ~= lastGuide
        or max ~= lastMax or width ~= lastWidth or scale ~= lastScale or loading ~= lastLoad or ts ~= lastTrackerScale or box ~= lastBox then
        lastTrackerScale, lastBox = ts, box
        lastZ, lastF, lastR, lastT, lastStep, lastGuide, lastMax, lastWidth, lastScale, lastLoad =
            z, f, r, t, step, guide, max, width, scale, loading
        queue()
    end
end)
