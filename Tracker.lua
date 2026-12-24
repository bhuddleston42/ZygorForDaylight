-- A single Daylight slot. Daylight SPF or Guide Steward hosts RestedXP.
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

local returning
local function releaseRXP()
    if not hidden then return end
    local f = hidden
    hidden = nil
    local rxp = getRXP()
    local p = rxp and rxp.settings and rxp.settings.profile
    if f ~= rxpWindow() or (p and (p.showEnabled == false or p.hideGuideWindow)) then return end
    f:Show()
    local state = rxp and rxp.v2 and rxp.v2.state
    local window = state and state.guideWindow
    if not window or window.frame ~= f then return end
    -- The host measures the steps during Show, before child anchors can settle.
    -- Check once on the next queued layout. A new owner cancels this return.
    local ticket = {window=window}
    returning = ticket
    C_Timer.After(0, function()
        if returning == ticket then ticket.ready = true; queue() end
    end)
end

local function limit(t, max)
    if not dock or dock.t ~= t or type(max) ~= "number" then return max end
    return math.max(math.min(100, max), max - dock.reserve)
end

-- Keep Zygor's secure buttons on UIParent. Only override the visual
-- position of a snapped bar while the viewer is docked.
local function moving(bar)
    return bar.IsDragging and bar:IsDragging()
end

local function releaseBar(d)
    local bar = d.bar
    if bar and bar.snapped and not moving(bar) and not d.action.Lockdown and d.originalBar then
        bar:ClearAllPoints()
        bar:SetPoint(unpack(d.originalBar))
    end
    d.bar, d.action, d.originalBar = nil, nil, nil
end

local function positionBar(d)
    local b = d.bar
    if not b or not b.snapped or not b:IsShown() or moving(b) or d.action.Lockdown or InCombatLockdown()
        or not d.t.holder:IsVisible() then return end
    local left, right, top = d.slot:GetLeft(), d.slot:GetRight(), d.slot:GetTop()
    if not left or not right or not top then return end
    -- Work in the bar's coordinate system. Keep its nearest edge six
    -- tracker pixels from the panel, regardless of button order or count.
    local ratio = d.slot:GetEffectiveScale() / b:GetEffectiveScale()
    local screen = UIParent:GetWidth() * UIParent:GetEffectiveScale() / b:GetEffectiveScale()
    local y = (top - d.titleCenter) * ratio
    local width = b:GetWidth()
    left, right = (left - 6) * ratio, (right + 6) * ratio
    local corner, x = "RIGHT", left
    if left < width then
        -- If neither side fits, keep the buttons on screen on the roomier side.
        if screen - right > left then
            corner, x = "LEFT", math.min(right, screen - width)
        else
            x = width
        end
    end
    local p, rel, rp, ox, oy = b:GetPoint(1)
    if p == corner and rel == UIParent and rp == "BOTTOMLEFT" and math.abs(ox-x)<.01 and math.abs(oy-y)<.01 then return end
    if not d.originalBar and p then d.originalBar = {p, rel, rp, ox, oy} end
    b:ClearAllPoints()
    b:SetPoint(corner, UIParent, "BOTTOMLEFT", x, y)
end

local function trackBar(z, d)
    local action = z.ActionBar
    local bar = action and action.Frame
    watch(bar)
    if action and action.SavePosition and not watched[action] then
        watched[action] = true
        hooksecurefunc(action, "SavePosition", queue)
    end
    if d.bar and (bar ~= d.bar or not bar.snapped or not bar:IsShown()) then releaseBar(d) end
    if bar and bar.snapped and bar:IsShown() then d.bar, d.action = bar, action end
end

-- Keep the real per-guide close controls (including their tooltip and
-- RemoveTab handler). Zygor normally hides both on mouse leave.
local function tabLabels(d, pool)
    d.tabs = d.tabs or {}
    for _, tab in pairs(pool or {}) do
        local b, c, x, text = tab.Button, tab.ButtonsContainer, tab.Close, tab.Text
        if tab.guide and b and b:IsShown() and c and x and text then
            local state = d.tabs[tab]
            if not state then
                state = {box=c:IsShown(), close=x:IsShown()}
                d.tabs[tab] = state
                if not watched[x] then
                    watched[x] = true
                    local function changed() if dock then queue() end end
                    x:HookScript("OnHide", changed)
                    c:HookScript("OnHide", changed)
                    b:HookScript("OnShow", changed)
                end
            end
            for i=1,text:GetNumPoints() do
                local point, rel, side, offset, y = text:GetPoint(i)
                if point == "RIGHT" then
                    if offset ~= state.inset then state.right = {point, rel, side, offset, y} end
                    state.inset = state.right[4] - c:GetWidth() - 2
                    if offset ~= state.inset then text:SetPoint(point, rel, side, state.inset, y) end
                    break
                end
            end
            c:Show()
            x:Show()
        end
    end
end

local function feedback(z)
    local r = z.BugReport and z.BugReport.GuideRating
    local form = r and r.GuideRatingViewer
    if form and z.Frame and z.Frame.Border and form:GetParent() == z.Frame.Border then return form end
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
    positionBar(d)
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

-- Zygor gives the hamburger a fixed level, but the mouse-enabled title
-- inherits the extra levels of the dock. Keep the native button on top.
local function releaseMenu(d)
    if d.menu and d.menu:GetFrameLevel() == d.raisedLevel then
        d.menu:SetFrameLevel(d.menuLevel)
    end
    d.menu, d.menuLevel, d.raisedLevel = nil, nil, nil
end

local function positionMenu(d)
    local border = d.f.Border
    local button = border and border.MenuSettingsButton
    local titleBar = border and border.TitleBar
    if d.menu and (d.menu ~= button or not titleBar or d.menu:GetFrameLevel() ~= d.raisedLevel) then
        releaseMenu(d)
    end
    if not button or not titleBar then return end
    local level, titleLevel = button:GetFrameLevel(), titleBar:GetFrameLevel()
    if level <= titleLevel then
        d.menu, d.menuLevel = button, d.menuLevel or level
        d.raisedLevel = titleLevel + 1
        button:SetFrameLevel(d.raisedLevel)
    end
end

local function detach()
    local d = dock
    if not d then return end
    dock = nil
    releaseMenu(d)
    releaseBar(d)
    for tab, state in pairs(d.tabs or {}) do
        if state.right then tab.Text:SetPoint(unpack(state.right)) end
        tab.Close:SetShown(state.close)
        tab.ButtonsContainer:SetShown(state.box)
    end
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
    title:SetScript("OnMouseWheel", function(_, n) scroll(n * 32) end)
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
    d.titleCenter = top + (size + metrics.LEADING) / 2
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

-- Several nested native frames consume wheel events. Leave step paging,
-- Ctrl+zoom and multiline comments alone. A short comment has no scroll
-- range of its own, so a wheel there should still reach the Submit row.
local wheelHooked = {}
local function forwardWheel(frame)
    if not frame or wheelHooked[frame] or not frame.HookScript then return end
    wheelHooked[frame] = true
    frame:HookScript("OnMouseWheel", function(self, n)
        local d = dock
        if not d or folded or not d.overflow or d.overflow <= 0 or not d.slot:IsVisible()
            or (IsControlKeyDown and IsControlKeyDown()) then return end
        if self ~= d.f then
            if not d.form or not d.form:IsShown() or d.form:GetParent() ~= d.f.Border then return end
            if self == d.form.scroll then
                if self.child and self.child:GetHeight() > self:GetHeight() then return end
            elseif self ~= d.f.Border.Scroll then return end
        end
        scroll(n * 32)
    end)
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
    positionMenu(d)
    trackBar(z, d)
    tabLabels(d, z.Tabs and z.Tabs.Pool)
    local form = feedback(z)
    watch(form)
    local rating = form and form:IsShown() or false
    d.form = rating and form or nil
    forwardWheel(f)
    if rating then
        forwardWheel(f.Border.Scroll)
        forwardWheel(form.scroll)
    end
    local width = t.Width() + 2*d.pad
    local max = tonumber(api.GetSetting("Quests", "maxHeight")) or 560
    -- Scale the surrounding viewport, never write the viewer's profile or
    -- resizer. Its tabs, scroll area and buttons stay on the same scale.
    local ratio = (width - 4) / f:GetWidth()
    local natural = math.ceil(f:GetHeight() * ratio) + 4
    -- Only inline end-of-guide feedback borrows the extra room. Keep
    -- the native text size and leave 100px for the quest list.
    local room = math.max(32, max - 100 - headerHeight - 6)
    local height = math.min(natural, rating and room or math.max(32, math.min(310, math.floor(max * .45), room)))
    if z.CurrentStep ~= d.step or z.CurrentGuide ~= d.guide or rating ~= d.rating then
        d.rating = rating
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
    title:EnableMouseWheel(visible and d.overflow > 0)
    -- The quest box already contributes its top padding at the stack origin.
    local reserve = total + 6
    if d.pending or reserve ~= d.reserve or max ~= d.max or d.pad ~= d.lastPad or (d.up and d.bottomGap or d.gap) ~= d.lastGap then
        d.reserve, d.max = reserve, max
        reflow(d)
    end
    title:SetShown(t.holder:IsVisible())
    positionBar(d)
end

local mode = "zygor"
-- Share the visible choices across Daylight, Guide Steward and WoW Settings.
-- Keep the complete set of saved values valid across different addon sets.
local order = {"zygor", "none"}
local nativeDock = false
local function hasDaylightSPF()
    local loaded = C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
    -- The old folder can contain just a SavedVariables importer.
    local plugins = DaylightUI and DaylightUI.Plugins and DaylightUI.Plugins.list
    if plugins then
        local current, old = plugins.DaylightSPF, plugins.DaylightUI_ShortestPathForever
        return (current and not current.off) or (old and not old.off)
    end
    return loaded and (loaded("DaylightSPF") or loaded("DaylightUI_ShortestPathForever"))
end
local function integratedRXP()
    if nativeDock or hasDaylightSPF() then return getRXP() end
end
local function positioned(region)
    if not (region and region.GetRect and region:IsVisible()) then return false end
    local x, y, width, height = region:GetRect()
    return x and y and width and height and width > 0 and height > 0
end

local function restoreSteps(rxp, window)
    local v = rxp.v2
    local state = v and v.state
    if not state or state.guideWindow ~= window or not window.frame:IsVisible() then return end
    local settings = rxp.settings
    local profile = settings and settings.profile
    if profile and (profile.showEnabled == false or profile.hideGuideWindow) then return end
    if window.guideSteps and window.guideSteps.frame and window.guideSteps.frame:IsShown() then return end
    if settings and settings.IsStepListShown and settings:IsStepListShown() then return end
    if hasDaylightSPF() and DaylightUI_SPFCharDB and DaylightUI_SPFCharDB.rxpFolded then return end

    local name = rxp.player and rxp.player.name
    local player = state.player and state.player[name]
    local sf = player and player.activeStepFrame
    if not (name and state.player and v.UpdateGuideWindow) then return end
    local items = player and player.activeStepItems or {}
    if #items == 0 then
        -- Use only the view portion of RXP's update. UpdateActiveStepsFrame
        -- also broadcasts progress to the group, which a handoff must not do.
        local steps = rxp.RXPFrame and rxp.RXPFrame.activeSteps
        if not (steps and v.IsActiveStepShown
            and v.ReconcileActiveStepItems and v.UpdatePlayerActiveStepItem) then return end
        local expected = false
        for _,step in ipairs(steps) do
            if v:IsActiveStepShown(step) then expected = true; break end
        end
        if not expected then return end
        if not sf and v.GetActiveStepsFrame then
            sf = v:GetActiveStepsFrame(name)
            player = state.player[name]
        end
        if not (player and sf and player.childContainer == sf and sf.frame and sf.frame:IsShown()) then return end
        v:ReconcileActiveStepItems(player, steps, "RXPV2ActiveStepItem",
            v.UpdatePlayerActiveStepItem, v.PlayerActiveStepItemNeedsUpdate)
    else
        -- Use IsShown for a card inside a collapsed clip. Any laid-out
        -- objective is enough to leave the entire view alone, even scrolled.
        if not (sf and sf.frame and sf.frame:IsShown() and sf.content and sf.DoLayout) then return end
        local shown = {}
        for _,item in ipairs(items) do
            if item.frame and item.frame:GetParent() == sf.content and item.frame:IsShown()
                and item.card and item.card:IsShown() then
                if positioned(item.card) then
                    if (item.activeElementRows or 0) == 0 then return end
                    for i=1,item.activeElementRows do
                        local row = item.elementRows and item.elementRows[i]
                        if row and positioned(row.text) then return end
                    end
                end
                shown[#shown+1] = item
            end
        end
        if #shown == 0 then return end
        sf:DoLayout()
        for _,item in ipairs(shown) do
            if item.RefreshElements then item:RefreshElements() end
        end
    end
    -- Let the dock measure the restored body without jumping to a step.
    v:UpdateGuideWindow(false)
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
    -- The host releases its reserved space on hide. Leave ordinary
    -- floating RXP windows alone when there is no Daylight integration.
    local suppress = integrated and not disabled and t and (mode == "none" or dock)
    if hidden and (hidden ~= r or not suppress) then releaseRXP() end
    if suppress and r and r:IsShown() then
        hidden = r
        r:Hide()
    end
    if suppress or disabled or not integrated or (returning and returning.window.frame ~= r) then
        returning = nil
    elseif returning and returning.ready then
        if IsMouseButtonDown and IsMouseButtonDown("LeftButton") then
            events:RegisterEvent("GLOBAL_MOUSE_UP")
        else
            local window = returning.window
            returning = nil
            restoreSteps(integrated, window)
        end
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
-- Guide Steward loads after this addon. Update the existing picker in place
-- when its native tracker starts or stops, including after a module reload.
function bridge.SetRestedXPDock(active)
    active = not not active
    if nativeDock == active then return end
    nativeDock = active
    queue()
end
function bridge.Option()
    return {type="dropdown", label="Embedded guide", values=names, order=order,
        desc="Zygor docks above your quests. None returns the viewer to its floating position. Guide Steward pauses automatic routing to the hidden guide while Zygor is docked.",
        get=function() return mode end, default=function() return "zygor" end,
        set=function(value) setMode(value, true) end}
end
-- A preference can be selected while the viewer is closed or still loading.
function bridge.IsDocked()
    return not disabled and dock ~= nil and dock.f:IsShown()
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
        {type="button", label = "Release notes", text="What's New", func=function() G.ShowWhatsNew() end},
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
    if event == "GLOBAL_MOUSE_UP" then events:UnregisterEvent(event) end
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
    if dock and z and not InCombatLockdown() then
        local bar = z.ActionBar and z.ActionBar.Frame
        local form = feedback(z)
        if (bar and bar.snapped and bar:IsShown() and bar or nil) ~= dock.bar
            or (form and form:IsShown() or false) ~= dock.rating then queue() end
        positionMenu(dock)
        if dock.bar then positionBar(dock) end
        for _,tab in pairs(z.Tabs and z.Tabs.Pool or {}) do
            if tab.guide and tab.Button and tab.Button:IsShown() and not dock.tabs[tab] then queue(); break end
        end
    end
    if z ~= lastZ or f ~= lastF or r ~= lastR or t ~= lastT or step ~= lastStep or guide ~= lastGuide
        or max ~= lastMax or width ~= lastWidth or scale ~= lastScale or loading ~= lastLoad or ts ~= lastTrackerScale or box ~= lastBox then
        lastTrackerScale, lastBox = ts, box
        lastZ, lastF, lastR, lastT, lastStep, lastGuide, lastMax, lastWidth, lastScale, lastLoad =
            z, f, r, t, step, guide, max, width, scale, loading
        queue()
    end
end)
