-- Lua 5.1 simulation. Load the production files, including the real profile library.
local source, gs = assert(arg[1]), arg[2]
local function loadAddon(root, file, id, ns)
    return assert(loadfile(root.."/"..file..".lua"))(id,ns)
end
local frames, timers, tickers, combat, integrated = {}, {}, {}, false, false
local checks=0
local function eq(a,b,msg)
    assert(a==b,(msg or "check").." expected "..tostring(b).." got "..tostring(a))
    checks=checks+1
end
local function close(a,b,msg) eq(math.abs(a-b)<.001,true,msg) end
C_Timer={After=function(_,fn) timers[#timers+1]=fn end,
    NewTicker=function(_,fn) tickers[#tickers+1]=fn end}
function InCombatLockdown() return combat end
function UnitGUID() return "player-001" end
function UnitName() return "Tester" end
function GetRealmName() return "Test" end
function IsAddOnLoaded(name) return integrated and name=="DaylightSPF" end
SlashCmdList={}
strmatch=string.match
local F={}
function CreateFrame(kind,name,parent)
    local o=setmetatable({kind=kind,parent=parent,points={},events={},scripts={},scale=1,w=300,h=140,shown=true},{__index=F})
    frames[#frames+1]=o
    return o
end
function F:GetParent() return self.parent end
function F:SetParent(p) self.parent=p end
function F:GetEffectiveScale() return self.scale*(self.parent and self.parent:GetEffectiveScale() or 1) end
function F:GetScale() return self.scale end
function F:SetScale(s) self.scale=s end
function F:GetWidth() return self.w end
function F:GetHeight() return self.h end
function F:SetHeight(h) self:SetSize(self.w,h) end
function F:SetSize(w,h)
    if self.w==w and self.h==h then return end
    self.w,self.h=w,h
    self:fire("OnSizeChanged",w,h)
end
function F:SetScript(e,fn) self.scripts[e]=fn end
function F:HookScript(e,fn)
    local old=self.scripts[e]
    self.scripts[e]=function(...) if old then old(...) end; fn(...) end
end
function F:fire(e,...) if self.scripts[e] then self.scripts[e](self,...) end end
function F:RegisterEvent(e) self.events[e]=true end
function F:UnregisterEvent(e) self.events[e]=nil end
function F:Show() if not self.shown then self.shown=true; self:fire("OnShow") end end
function F:Hide() if self.shown then self.shown=false; self:fire("OnHide") end end
function F:SetShown(v) if v then self:Show() else self:Hide() end end
function F:IsShown() return self.shown end
function F:IsVisible() return self.shown and (not self.parent or self.parent:IsVisible()) end
function F:SetClampedToScreen(v) self.clamp=v end
function F:IsClampedToScreen() return self.clamp or false end
function F:GetNumPoints() return #self.points end
function F:GetPoint(i) return unpack(self.points[i or 1] or {}) end
function F:ClearAllPoints() self.points={} end
function F:SetPoint(p,...)
    for i,v in ipairs(self.points) do if v[1]==p then self.points[i]={p,...}; return end end
    self.points[#self.points+1]={p,...}
end
function F:SetAlpha(v) self.alpha=v end
function F:SetText(v) self.text=v end
function F:SetFrameStrata(v) self.strata=v end
function F:GetFrameLevel() return self.level or (self.parent and self.parent:GetFrameLevel()+1 or 0) end
function F:SetFrameLevel(level)
    assert(not combat,"changing a frame level in combat")
    self.level=level
    self.levelWrites=(self.levelWrites or 0)+1
end
function F:EnableMouse(v) self.mouse=v end
function F:SetWordWrap(v) self.wrap=v end
function F:CreateTexture() return CreateFrame("Texture",nil,self) end
function F:SetTexture(v) self.texture=v end
function F:SetRotation(a) self.angle=a end
function F:IsMouseOver() return false end
function F:GetLeft() return self.left or 300 end
function F:GetRight() return self:GetLeft()+self.w end
function F:GetTop() return 700 end
for _,key in ipairs({"SetNormalFontObject","SetHighlightFontObject","SetNormalTexture","SetPushedTexture","SetDisabledTexture","SetEnabled","EnableMouseWheel","SetClipsChildren"}) do F[key]=function() end end
function hooksecurefunc(t,k,fn)
    local orig=t[k]
    t[k]=function(...) orig(...); fn(...) end
end
local function flush()
    local calls=0
    while #timers>0 do
        calls=calls+1; assert(calls<60,"unbounded layout")
        table.remove(timers,1)()
    end
end
local function event(e,...)
    for _,f in ipairs(frames) do if f.events[e] then f:fire("OnEvent",e,...) end end
    flush()
end
local function tick() for _,fn in ipairs(tickers) do fn() end; flush() end
UIParent=CreateFrame("Frame")
UIParent:SetSize(1280,900)
local holder=CreateFrame("Frame",nil,UIParent)
local view=CreateFrame("Frame",nil,holder)
view:SetPoint("TOPRIGHT",holder,"TOPRIGHT",0,-33)
local function y() return select(5,view:GetPoint(1)) end
local width,settings=240,{maxHeight=560,box=true}
local t={view=view,holder=holder,built=true,contentHeight=600,Width=function() return width end}
local q={Tracker=t,Scroll={Set=function(h,max) return math.min(h,max) end},
    Layout={WouldMoveItems=function(_,_,v) return v.max end}}
local headerSize,signals,box=12,{}
t.BOX_PAD={8,10,6}
function t.Look() return {s={header=headerSize}} end
q.Layout.HEADER_TOP,q.Layout.LEADING,q.Layout.HEADER_PAD,q.Layout.HEADER_LINE,q.Layout.HEADER_GAP=2,3,3,2,6
q.Rows={CHEVRON=12,LightChevron=function(b,on) b.warm=on end}
q.Look={CHEVRON="arrow", PaintText=function(label,look,key,text) label:SetText(text);label.color=key end,
    PaintTexture=function(texture,look,key) texture.color=key end}
q.MEDIA={font="Quest font"}
function t.SetHeight(h) view:SetHeight(q.Scroll.Set(h,settings.maxHeight)) end
local mod,fade
local function wrap(tbl,key,fn)
    local orig=tbl[key]
    tbl[key]=function(...) return fn(orig,...) end
    return {}
end
local meta={}
for line in io.lines(arg[4] or source.."/ZygorForDaylight.toc") do
    local key,value=line:match("^## ([%w-]+):%s*(.-)%s*$")
    if key then meta[key]=value end
end
local function registerPlugin(_,name)
    if name=="ZygorForDaylight" then
        assert(meta.Title:match(" %(DaylightUI Plugin%)$"),"missing Daylight plugin tag")
        assert(meta.Category=="DaylightUI Plugins" and meta.Group==name,"wrong addon grouping")
    end
    return {}
end
DaylightUI={RegisterPlugin=registerPlugin, RegisterModule=function(_,key,m) mod=m;return m end,
    GetModule=function(_,name) if name=="Quests" then return {enabled=true,ns=q} end end,
    Style={Text=function(parent,_,justify,font)
        local label=CreateFrame("FontString",nil,parent)
        label.font,label.justify=font,justify
        return label
    end, SetTextSize=function(label,size) label.size=size end,Upper=string.upper},
    API={GetSetting=function(_,key) return settings[key] end,
        Skin=function(frame,opts) box=frame;frame.look=opts.look end,
        For=function() return {Wrap=wrap,On=function(name,fn) signals[name]=fn end} end},
    Fade={Register=function(def) fade=def end}}
-- Pass the installed DaylightUI folder as argument 3 to exercise its actual
-- registration code. Argument 4 can be an old manifest for a negative test.
if arg[3] then
    local ui,api=DaylightUI,DaylightUI.API
    local function noop() end
    ui.L=setmetatable({},{__index=function(_,key) return key end})
    ui.IsSecret=function() return false end
    ui.SafeReturn=pcall
    ui.On,ui.Fire,ui.RegisterCommand,ui.Print=noop,noop,noop,print
    ui.Options={RegisterSection=function() return {} end}
    ui.OptionsTheme={SECTIONS={},GradientAt=function() return {} end}
    function strtrim(s) return s:match("^%s*(.-)%s*$") end
    function debugstack() return 'Interface/AddOns/ZygorForDaylight/Tracker.lua' end
    C_AddOns={GetAddOnMetadata=function(name,key) if name=="ZygorForDaylight" then return meta[key] end end,
        GetAddOnDependencies=function() return meta.Dependencies end, IsAddOnLoaded=IsAddOnLoaded}
    loadAddon(arg[3],"Plugins","DaylightUI",ui)
    ui.API.For,ui.API.GetSetting=api.For,api.GetSetting
    ui.API.Skin=api.Skin
    -- Run the installed quest header painters with actual Daylight metrics.
    ui.MEDIA="Interface/AddOns/DaylightUI/Media/"
    ui.Npc={Data={TAG_WORDS={}}}
    ui.Style.Accent=function() return .3,.7,1 end
    ui.Motion={FAST=.1,Tween=function(_,_,_,_,fn) if fn then fn(1) end end}
    ui.Palette={Role=noop,Paint=function(tex,method,c) tex[method](tex,unpack(c)) end}
    function F:SetTextColor(r) self.color=r end
    function F:SetVertexColor(r) self.color=r end
    local checkItems=q.Layout.WouldMoveItems
    for _,file in ipairs({"Look","Layout","Rows"}) do
        loadAddon(arg[3].."_Quests",file,"DaylightUI_Quests",q)
    end
    q.Layout.WouldMoveItems=checkItems
    function t.Look() return q.Look.Get({sizes={header=headerSize},colors={header={.95,1,1},headerLine={.75,1,1}}}) end
end
local master=CreateFrame("Frame",nil,UIParent)
master:SetPoint("CENTER",UIParent,"CENTER",60,12)
local f=CreateFrame("Frame",nil,master)
-- The native hamburger is a sibling of the draggable title, pinned to level 5.
-- Adding a slot and clip raises the title from level 4 to level 6.
f.Border=CreateFrame("Frame",nil,f)
local drag=CreateFrame("Frame",nil,f.Border)
local menu=CreateFrame("Button",nil,f.Border)
f.Border.TitleBar, f.Border.MenuSettingsButton=drag,menu
drag:EnableMouse(true)
menu:SetFrameLevel(5)
local clicks=0
local function openMenu() clicks=clicks+1 end
menu:SetScript("OnClick",openMenu)
f:SetPoint("TOPLEFT",master,"TOPLEFT",0,0)
f:SetClampedToScreen(true)
ZGV={Frame=f,MasterFrame=master,CurrentStep={},loading=true,db={profile={enable_viewer=true}},
    SetVisible=function(_,_,v) f:SetShown(v) end,
    ReanchorFrame=function() f:ClearAllPoints(); f:SetPoint("TOPLEFT",master,"TOPLEFT",0,0) end}
local ns={}
for _,file in ipairs({"Libs/LibStub","Libs/StewardProfiles","Libs/StewardSettings","Tracker"}) do
    loadAddon(source,file,"ZygorForDaylight",ns)
end
if arg[3] then
    local plugin=assert(DaylightUI.Plugins.list.ZygorForDaylight)
    assert(not plugin.off,plugin.why)
    eq(plugin.untagged,false,"plugin title")
    eq(plugin.unfiled,false,"plugin grouping")
    eq(plugin.title,"Zygor for Daylight","clean title inside Daylight")
end
local addon=assert(ZygorForDaylight)
local option=mod.options.pages[1].groups[1].items[1]
local function selectGuide(v) option.set(v); flush() end
event("PLAYER_LOGIN")
tick()
eq(master.parent,UIParent,"wait for Zygor startup")
ZGV.loading=nil
tick()
eq(option.get(),"zygor","standalone default")
eq(option.default(),"zygor")
eq(option.order[1],"zygor","Zygor is first")
eq(option.order[2],"none")
eq(#option.order,2,"only docking choices for a single guide")
eq(fade.scope,"Quests")
eq(fade.path,"fade")
local slot=fade.frames()[1]
local clip=master.parent
eq(clip.parent,slot)
eq(menu:GetFrameLevel()>drag:GetFrameLevel(),true,"hamburger above the docked drag surface")
eq(drag.mouse,true,"drag surface still works")
eq(menu.scripts.OnClick,openMenu,"native click handler retained")
if menu:GetFrameLevel()>drag:GetFrameLevel() then menu:fire("OnClick") end
eq(clicks,1,"native menu reached")
local writes=menu.levelWrites
tick()
eq(menu.levelWrites,writes,"no redundant writes on refresh")
menu:SetFrameLevel(5);tick()
eq(menu:GetFrameLevel()>drag:GetFrameLevel(),true,"recover after Zygor reapplies its skin")
eq(f.parent,master)
eq(f:IsVisible(),true)
eq(f.w,300)
eq(f:GetNumPoints(),1)
eq(select(2,f:GetPoint()),clip)
close(f:GetEffectiveScale()*f.w,252,"content width")
local reserve=slot.h+6
eq(y(),-33-reserve)
eq(view.h,560-reserve)
local v={max=560}
eq(q.Layout.WouldMoveItems(nil,nil,v),560-reserve)
eq(v.max,560)
for n=1,40 do view:SetPoint("TOPRIGHT",holder,"TOPRIGHT",0,-n) end
eq(y(),-40-reserve,"journey anchor")
ZGV:ReanchorFrame(); flush()
eq(select(2,f:GetPoint()),clip)
holder:SetScale(.8); width=300; tick()
close(f:GetEffectiveScale()*f.w,312*.8,"scaled tracker resize")
f:SetHeight(900); flush()
eq(slot.h,290,"cap")
clip:fire("OnMouseWheel",-1); flush()
eq(select(5,f:GetPoint())>0,true)
ZGV.CurrentStep={}; tick()
eq(select(5,f:GetPoint())<0,true)
local title
for _,b in ipairs(frames) do if b.label and b.chevron then title=b end end
eq(box.look,"Quests")
eq(title.label.text,"ZYGOR")
do
    local bar=CreateFrame("Frame",nil,UIParent)
    bar:SetPoint("BOTTOMLEFT",UIParent,"BOTTOMLEFT",42,70)
    bar:SetSize(80,40);bar.snapped=true
    ZGV.ActionBar={Frame=bar,IsExpandingRight=function() return true end,
        SavePosition=function() bar:ClearAllPoints();bar:SetPoint("TOPLEFT",UIParent,"BOTTOMLEFT",100,100) end}
    tick()
    eq(slot.h,290,"action buttons use no extra tracker height")
    eq(bar:GetPoint(),"RIGHT","right edge of action bar faces title")
    eq(select(2,bar:GetPoint()),UIParent,"no secure anchor to tracker")
    close(select(4,bar:GetPoint()),(300-6)*.8,"gap outside left edge")
    close(select(5,bar:GetPoint()),(700-12-7.5)*.8,"center on the title text")
    ZGV.ActionBar:SavePosition();flush()
    eq(bar:GetPoint(),"RIGHT","restore side placement after native snap")
    bar:SetScale(1.5);slot.left=100;tick()
    eq(bar:GetPoint(),"LEFT","switch sides if scaled bar won't fit")
    close(select(4,bar:GetPoint()),(100+slot.w+6)*.8/1.5,"gap outside right edge")
    slot.left=300;tick()
    eq(bar:GetPoint(),"RIGHT","prefer left again when there is room")
    headerSize=16;signals.StyleChanged();flush()
    close(select(5,bar:GetPoint()),(700-12-9.5)*.8/1.5,"track new font size")
    headerSize=12;signals.StyleChanged();flush()
    title:fire("OnClick");flush();eq(slot.h,38,"no action row when collapsed")
    title:fire("OnClick");flush()
    bar.snapped=false;bar:ClearAllPoints();bar:SetPoint("TOPLEFT",UIParent,"BOTTOMLEFT",21,80);tick()
    eq(slot.h,290,"dragging away does not shift quests")
    eq(select(4,bar:GetPoint()),21,"retain manual placement")
    combat=true;bar.snapped=true;tick()
    eq(select(4,bar:GetPoint()),21,"no protected frame changes in combat")
    combat=false;event("PLAYER_REGEN_ENABLED")
    eq(slot.h,290)
    eq(bar:GetPoint(),"RIGHT","resume side placement after combat")
    bar:Hide();flush();eq(slot.h,290)
    ZGV.ActionBar=nil;tick()
    eq(select(4,bar:GetPoint()),21,"release original anchor")
    local rating=CreateFrame("Frame",nil,f.Border)
    f.Border.Scroll=CreateFrame("ScrollFrame",nil,f.Border)
    rating.scroll=CreateFrame("ScrollFrame",nil,rating)
    rating.scroll.child=CreateFrame("EditBox",nil,rating.scroll)
    local textWheels=0
    rating.scroll:SetScript("OnMouseWheel",function() textWheels=textWheels+1 end)
    f.Border.Scroll:SetScript("OnMouseWheel",function() end)
    ZGV.BugReport={GuideRating={GuideRatingViewer=rating}}
    f:SetHeight(350);tick()
    eq(slot.h,38+368,"inline form fits including submit")
    rating:Hide();flush();eq(slot.h,290,"restore normal limit")
    rating:SetParent(UIParent);rating:Show();tick();eq(slot.h,290,"ignore popup")
    rating:SetParent(f.Border);f:SetHeight(900);tick()
    eq(view.h,100,"preserve quests alongside oversized form")
    f:fire("OnMouseWheel",-1);flush()
    eq(select(5,f:GetPoint())>0,true,"wheel over native viewer")
    local offset=select(5,f:GetPoint())
    rating.scroll.child:SetHeight(300)
    rating.scroll:fire("OnMouseWheel",-1);flush()
    eq(select(5,f:GetPoint()),offset,"long comments keep native scrolling")
    rating.scroll.child:SetHeight(20)
    rating.scroll:fire("OnMouseWheel",-1);flush()
    eq(textWheels,2,"preserve native feedback handler")
    close(select(5,f:GetPoint())-offset,32/1.04,"wheel over empty comment box")
    f.Border.Scroll:fire("OnMouseWheel",-1);flush()
    close(select(5,f:GetPoint())-offset,64/1.04,"wheel over inner step area")
    title:fire("OnMouseWheel",-100);flush()
    close(select(5,f:GetPoint())*1.04,940-416-2,"header wheel reaches bottom")
    rating:Hide();flush();eq(select(5,f:GetPoint())<0,true,"reset after rating")
    f.Border.Scroll:fire("OnMouseWheel",-1);flush()
    eq(select(5,f:GetPoint())<0,true,"no forwarding during ordinary steps")
    ZGV.BugReport=nil
end
local tabs={}
ZGV.Tabs={Pool=tabs}
for i=1,2 do
    local b=CreateFrame("Button",nil,f)
    local c=CreateFrame("Frame",nil,b);c:SetSize(13,11);c:Hide()
    local x=CreateFrame("Button",nil,c);x:Hide()
    local text=CreateFrame("FontString",nil,b);text:SetPoint("RIGHT",b,"RIGHT",-1,0)
    local tab={guide={},Button=b,Text=text,Close=x,ButtonsContainer=c}
    x:SetScript("OnClick",function() tab.guide=nil;b:Hide() end)
    tabs[i]=tab
end
tick()
eq(tabs[1].Close:IsVisible() and tabs[2].Close:IsVisible(),true,"both native close buttons")
tabs[2].Close:Hide();tabs[2].ButtonsContainer:Hide();flush()
eq(tabs[2].Close:IsVisible(),true,"persistent after hover ends")
eq(select(4,tabs[2].Text:GetPoint())<=-13,true,"leave room for X")
tabs[1].Close:fire("OnClick");flush()
eq(tabs[1].guide==nil and tabs[2].guide~=nil,true,"native click closes just its tab")
eq(title.label.justify,"LEFT")
eq(title.label.font,"Quest font")
eq(title.label.color,arg[3] and .95 or "header")
eq(title.rule.color,arg[3] and .75 or "headerLine")
eq(title.rule.h,2)
eq(title.chevron.angle,0)
eq(select(4,title.label:GetPoint()),8)
eq(select(4,title.chevron:GetPoint()),-8)
title:fire("OnEnter");eq(title.chevron.color or title.warm,arg[3] and .3 or true)
title:fire("OnLeave");eq(title.chevron.color or title.warm,arg[3] and q.Look.CHEVRON_COLOR[1] or false)
title:fire("OnClick"); flush()
eq(slot.h,38,"fold")
eq(title.chevron.angle,math.pi/2)
eq(clip.alpha,0)
eq(f:IsVisible(),true,"avoid native OnHide")
addon.Open(); flush(); eq(slot.h,290)
headerSize=15;signals.StyleChanged();flush()
eq(title.label.size,15)
eq(slot.h,293)
close(select(5,clip:GetPoint())*clip.scale,-41,"viewport follows header")
settings.box=false;signals.SettingChanged("Quests");flush()
eq(box.shown,false)
eq(select(4,title.label:GetPoint()),0)
eq(slot.h,283)
settings.box=true;headerSize=12;signals.SettingChanged("Quests");flush()
eq(box.shown,true)
eq(slot.h,290)
eq(clip.alpha,1)
combat=true
view:SetPoint("TOPRIGHT",holder,"TOPRIGHT",0,-51)
eq(y(),-51,"no anchor correction during combat")
combat=false;event("PLAYER_REGEN_ENABLED")
eq(y(),-51-slot.h-6,"recover latest anchor after combat")
view:SetPoint("TOPRIGHT",holder,"TOPRIGHT",0,-40)
combat=true; selectGuide("none")
eq(master.parent,clip,"defer protected move")
eq(menu:GetFrameLevel()>drag:GetFrameLevel(),true,"menu remains usable during deferred undock")
combat=false;event("PLAYER_REGEN_ENABLED")
eq(master.parent,UIParent)
eq(menu:GetFrameLevel(),5,"restore native level on undock")
eq(addon.ActionLabel(),"Left-click opens embedded guide settings")
eq(select(2,f:GetPoint()),master)
eq(select(4,master:GetPoint()),60)
eq(f.clamp,true)
eq(tabs[2].Close:IsVisible(),false,"floating viewer goes back to hover controls")
eq(select(4,tabs[2].Text:GetPoint()),-1,"restore tab label inset")
eq(view.h,560)
eq(y(),-40,"restore latest journey offset")
view:ClearAllPoints()
view:SetPoint("BOTTOMRIGHT",holder,"BOTTOMRIGHT",0,0)
selectGuide("auto")
eq(y(),slot.h+6,"upward tracker")
eq(menu:GetFrameLevel()>drag:GetFrameLevel(),true,"redock keeps menu above title")
menu:SetFrameLevel(12)
eq(select(5,slot:GetPoint()),-12,"bottom padding on upward tracker")
mod.OnDisable();flush();eq(y(),0)
eq(menu:GetFrameLevel(),12,"leave a newer skin's higher level alone")
mod.OnEnable();flush();eq(master.parent,clip)
local r=CreateFrame("Frame",nil,UIParent)
RXP={v2={IsEnabled=function() return true end,state={guideWindow={frame=r}}},settings={profile={}}}
tick()
eq(master.parent,clip,"a floating second guide does not displace Zygor")
eq(r.shown,true,"leave unintegrated guide alone")
DaylightUI.Plugins=DaylightUI.Plugins or {list={}}
integrated=true;event("ADDON_LOADED");flush()
eq(r.shown,true,"an unregistered folder cannot own the RXP dock")
integrated=false
addon.SetRestedXPDock(true);flush()
eq(option.order[4],"rxp","Guide Steward without Daylight SPF")
eq(r.shown,false,"one guide when Zygor is docked")
selectGuide("rxp")
eq(master.parent,UIParent,"release the Zygor slot")
eq(r.shown,true,"return to the native RestedXP dock")
selectGuide("none")
eq(r.shown,false,"None hides the integrated guide")
selectGuide("auto")
eq(master.parent,clip)
addon.SetRestedXPDock(false);flush()
eq(r.shown,true,"restore the floating guide when the host stops")
eq(option.order[4],nil)
DaylightUI.Plugins.list.DaylightSPF={}
integrated=true;event("ADDON_LOADED");flush()
eq(master.parent,clip,"automatic keeps a visible Zygor docked")
eq(r.shown,false)
eq(option.order[3],"auto")
eq(option.order[4],"rxp")
eq(addon.ActionLabel(),"Left-click opens Zygor")
-- Closing the native viewer can expose a header over a zero-height clip.
-- RXP has current steps even if its cards never laid out while hidden.
do
    local v=RXP.v2
    local w=v.state.guideWindow
    local viewport=CreateFrame("Frame",nil,r)
    local sf={frame=CreateFrame("Frame",nil,viewport)}
    sf.content=CreateFrame("Frame",nil,sf.frame)
    local item={frame=CreateFrame("Frame",nil,sf.content),activeElementRows=1}
    item.card=CreateFrame("Frame",nil,item.frame)
    local label=CreateFrame("FontString",nil,item.card)
    item.elementRows={{text=label}}
    function item.card:GetRect() return 50,100,300,70 end
    function label:GetRect() if self.placed then return 60,110,220,24 end end
    local player={activeStepFrame=sf,childContainer=sf,activeStepItems={item}}
    RXP.player={name="Player"}
    local steps={{active=true,sticky=true}}
    RXP.RXPFrame={activeSteps=steps}
    v.state.player={Player=player}
    local layouts,rows,snapshots,builds=0,0,0,0
    function sf:DoLayout() layouts=layouts+1 end
    function item:RefreshElements() rows=rows+1;label.placed=true end
    function v:UpdateGuideWindow(scroll)
        eq(scroll,false,"keep the scroll position")
        eq(r:IsVisible(),true,"wait for the handoff")
        snapshots=snapshots+1
        viewport:Show()
    end
    function v:IsActiveStepShown(step) return step.active and not step.hidetip end
    function v:UpdatePlayerActiveStepItem() end
    function v:ReconcileActiveStepItems(p,current,kind,update)
        eq(p,player);eq(current,steps);eq(kind,"RXPV2ActiveStepItem");eq(update,v.UpdatePlayerActiveStepItem)
        builds=builds+1
        p.activeStepItems={item}
    end
    local broadcasts=0
    function v:UpdateActiveStepsFrame() broadcasts=broadcasts+1 end
    local function closeViewer() f:Show();flush();f:Hide();flush() end
    viewport:Hide()
    f:Hide()
    table.remove(timers,1)()
    eq(r.shown,true);eq(layouts,0,"no synchronous layout inside Show")
    flush()
    eq(layouts,1,"recover collapsed card area on X")
    eq(rows,1);eq(snapshots,1);eq(viewport:IsVisible(),true)
    closeViewer();tick();tick()
    eq(layouts,1,"healthy returns need no repairs");eq(snapshots,1)
    label.placed=false
    closeViewer()
    eq(rows,2,"repair missing row geometry even at a valid width")
    player.activeStepItems={}
    steps[1].hidetip=true
    closeViewer();eq(builds,0,"no displayable objectives")
    steps[1].hidetip=nil
    closeViewer();eq(builds,1,"recover missing cards without a group update")
    label.placed=false
    w.guideSteps={frame=CreateFrame("Frame",nil,r)}
    closeViewer();eq(rows,2,"leave the step list alone")
    w.guideSteps=nil
    DaylightUI_SPFCharDB={rxpFolded=true}
    closeViewer();eq(rows,2,"preserve folded view")
    DaylightUI_SPFCharDB=nil
    f:Show();flush();f:Hide();table.remove(timers,1)();f:Show();flush()
    eq(rows,2,"cancel when Zygor reopens")
    f:Hide();table.remove(timers,1)();combat=true;flush()
    eq(rows,2,"defer in combat")
    combat=false;event("PLAYER_REGEN_ENABLED")
    eq(rows,3,"finish the pending handoff after combat")
    label.placed=false
    IsMouseButtonDown=function(button) return button=="LeftButton" end
    closeViewer();eq(rows,3,"never relayout while clicking a checkbox")
    IsMouseButtonDown=nil
    event("GLOBAL_MOUSE_UP");eq(rows,4,"one check after release")
    event("GLOBAL_MOUSE_UP");tick();eq(rows,4)
    player.activeStepItems={}
    player.activeStepFrame,player.childContainer=nil,nil
    function v:GetActiveStepsFrame(name)
        eq(name,"Player")
        player.activeStepFrame,player.childContainer=sf,sf
        return sf
    end
    closeViewer();eq(builds,2,"create a missing player container from current steps")
    RXP.settings.profile.hideGuideWindow=true
    closeViewer();eq(r.shown,false,"respect a guide hidden in RestedXP settings")
    RXP.settings.profile.hideGuideWindow=nil
    r:Show();flush()
    eq(broadcasts,0)
    RXP.player,RXP.RXPFrame,v.state.player=nil,nil,nil
    f:Show();flush()
end
f:Hide();flush()
eq(master.parent,UIParent)
eq(r.shown,true,"restore the other guide when Zygor closes")
eq(addon.UsesZygor(),false)
r:Hide();flush()
eq(addon.UsesZygor(),true,"reopen Zygor when neither viewer is visible")
r:Show();flush()
f:Show();flush()
eq(master.parent,clip,"Zygor takes priority again on reopen")
eq(addon.IsDocked(),true,"Automatic mode reports actual dock")
eq(r.shown,false)
selectGuide("rxp")
eq(r.shown,true,"honor explicit second guide")
eq(addon.IsDocked(),false,"floating Zygor does not own navigation")
eq(master.parent,UIParent)
selectGuide("zygor")
eq(master.parent,clip)
eq(r.shown,false)
r:Show(); flush(); eq(r.shown,false)
selectGuide("rxp")
eq(master.parent,UIParent)
eq(r.shown,true)
r:Hide(); flush()
selectGuide("zygor"); selectGuide("none");selectGuide("rxp")
eq(r.shown,false,"do not re-open manually hidden guide")
selectGuide("zygor")
f:Hide();flush();eq(master.parent,UIParent)
mod.options.pages[1].groups[1].items[2].func();flush()
eq(master.parent,clip,"Show and dock")
eq(addon.ActionLabel(),"Left-click opens Zygor")
f:Hide();flush()
addon.Open();flush();eq(master.parent,clip)
selectGuide("auto")
if gs then
    local guide={daylight=true}
    loadAddon(gs,"Routing","ForeverGuide",guide)
    local items=mod.options.pages[1].groups[1].items
    local shared=items[#items]
    eq(shared.label,"Embedded guide")
    shared.set("zygor")
    eq(option.get(),"zygor")
    option.set("rxp")
    eq(shared.get(),"rxp")
end
-- A late reparent fires Zygor's OnSizeChanged after AceDB removes defaults.
-- The real viewer needs its working profile to refresh, even on logout.
selectGuide("zygor")
eq(master.parent,clip)
eq(r.shown,false)
local lastY = y()
local function tooLate() error("redrew a viewer during shutdown") end
master.SetParent, r.Show = tooLate, tooLate
signals.StyleChanged()
event("PLAYER_LOGOUT")
flush()
tick()
eq(master.parent,clip)
eq(r.shown,false)
eq(y(),lastY)
local db=ZygorForDaylightProfilesDB
eq(db.profiles[db.assignments["player-001"]].embeddedGuide,option.get(),"saved preference")
print("Zygor for Daylight passed "..checks.." checks")
