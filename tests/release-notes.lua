-- Exercise the real reader on a clean install with explicit frame methods.
local root=arg[1] or "."
strmatch=string.match
local function load(name,...)
    return assert(loadfile(root.."/"..name..".lua"))(...)
end
local frames,api={},{}
local function noop() end
for _,name in ipairs({"SetFrameStrata","SetClampedToScreen","SetPoint","ClearAllPoints","EnableMouse",
    "SetMovable","RegisterForDrag","StartMoving","StopMovingOrSizing","EnableMouseWheel","SetTextColor",
    "SetWordWrap","SetJustifyV","SetJustifyH","Raise","SetAllPoints","SetColorTexture","SetBackdrop",
    "SetBackdropColor","SetBackdropBorderColor","RegisterEvent"}) do api[name]=noop end
function api:SetSize(w,h) self.w,self.h=w,h end
function api:SetWidth(w) self.w=w end
function api:SetHeight(h) self.h=h end
function api:GetWidth() return self.w end
function api:GetHeight() return self.h end
function api:SetScript(key,fn) self[key]=fn end
function api:SetScrollChild(child) self.child=child end
function api:GetVerticalScroll() return self.offset end
function api:SetVerticalScroll(n) self.offset=n end
function api:GetVerticalScrollRange() return math.max(0,self.child.h-self.parent.h+62) end
function api:SetText(s) self.value=s end
function api:GetStringHeight() return 16*math.ceil(#self.value*8/self.w) end
function api:Hide() self.shown=false end
function api:Show() self.shown=true end
function api:CreateFontString() return CreateFrame("Label",nil,self) end
function api:CreateTexture() return CreateFrame("Texture",nil,self) end
function CreateFrame(kind,name,parent,template)
    local obj=setmetatable({parent=parent,name=name},{__index=api})
    if name then assert(not frames[name]);frames[name]=obj end
    if template=="BasicFrameTemplateWithInset" then obj.TitleText=obj:CreateFontString() end
    if kind=="Button" then parent.close=obj end
    return obj
end
function api:GetName() return self.name end
UIParent=CreateFrame("Frame")
UIParent:SetSize(700,450)
UISpecialFrames,SlashCmdList={},{}
function IsLoggedIn() return true end
load("Libs/LibStub")
load("Libs/StewardProfiles")
local P=LibStub("StewardProfiles-1.0")
local ns={}
load("WhatsNew","ReaderTest",ns)
assert(not P.news and #UISpecialFrames==0)
ns.ShowWhatsNew()
local f=P.news
assert(f.shown and f.heading.value:find("What's New",1,true))
assert(#f.lines>=3 and f.lines[3].value~="" and f.h<UIParent.h)
f.scroll:OnMouseWheel(-10)
assert(f.scroll.offset==math.min(380,f.scroll:GetVerticalScrollRange()))
f.scroll:OnMouseWheel(20)
assert(f.scroll.offset==0)
f:Hide()
ns.ShowWhatsNew()
assert(P.news==f and f.shown and f.scroll.offset==0 and #UISpecialFrames==1)
local long={{"version","1.0.0"},{"heading","Improved"}}
for i=1,30 do long[#long+1]={"item","Change number "..i} end
local function skin(name)
    P:ShowNews(name,name,long)
    local nextWindow=P.news
    assert(not f.shown and nextWindow.shown and nextWindow.lines[32].value=="Change number 30")
    nextWindow.scroll:OnMouseWheel(-500)
    assert(nextWindow.scroll.offset>0 and nextWindow.scroll.offset==nextWindow.scroll:GetVerticalScrollRange())
    nextWindow.close:OnClick()
    assert(not nextWindow.shown)
    ns.ShowWhatsNew()
    assert(P.news==f and f.shown)
end
EllesmereUI={}
skin("EUI")
EllesmereUI=nil
DaylightUI={API={major=1,Skin=noop,Text=api.CreateFontString,Colors=function()return {} end,Accent=function()return 1,1,1 end}}
skin("Daylight")
DaylightUI=nil
C_AddOns={IsAddOnLoaded=function() return true end}
ForeverForge={Widgets={},Config={GetStore=function()return {Get=noop} end},
    Media={Palette=function()return {} end,CreatePanel=noop,Label=function(_,p)return p:CreateFontString() end}}
skin("Forge")
print("Release notes, shared reader, scrolling, reopen and UI themes passed")
