-- Shared by Steward addons. Each addon owns its own account store.
local P=LibStub:NewLibrary("StewardProfiles-1.0",7)
if not P then return end

local function occupied(alias)
    local upper=alias:upper()
    for _,name in ipairs({"hash_SlashCmdList","hash_EmoteTokenList","hash_ChatTypeInfoList"}) do
        local cache=_G[name]
        if type(cache)=="table" and cache[upper]~=nil then return true end
    end
    for name,value in pairs(_G) do
        if type(name)=="string" and (name:match("^SLASH_") or name:match("^EMOTE%d+_CMD%d+$"))
            and type(value)=="string" and not (issecretvalue and issecretvalue(value))
            and value:lower()==alias then return true end
    end
    return false
end
local function register()
    if P.checked then return end
    P.checked=true
    if occupied("/rl") then return end
    SLASH_STEWARDRELOAD1="/rl"
    SlashCmdList.STEWARDRELOAD=function() ReloadUI() end
end
if IsLoggedIn and IsLoggedIn() then register()
else
    local f=CreateFrame("Frame")
    f:RegisterEvent("PLAYER_LOGIN")
    f:SetScript("OnEvent",function() C_Timer.After(0,register) end)
end

local function clone(t)
    if type(t)~="table" then return t end
    local out={}
    for k,v in pairs(t) do out[k]=clone(v) end
    return out
end
local Model=P.Model or {}
P.Model=Model
Model.__index=Model
function Model:Current()
    local name=self.store.assignments[self.id]
    return name,self.store.profiles[name]
end
function Model:Count(name)
    local n=0
    for _,v in pairs(self.store.assignments) do if v==name then n=n+1 end end
    return n
end
function Model:List()
    local names={}
    for name in pairs(self.store.profiles) do names[#names+1]=name end
    table.sort(names,function(a,b) return a:lower()<b:lower() end)
    return names
end
local function clean(name)
    if type(name)~="string" or name:find("[%c|]") then return end
    name=name:match("^%s*(.-)%s*$")
    if #name>0 and #name<=64 then return name end
end
function Model:Exists(name,except)
    for k in pairs(self.store.profiles) do
        if k~=except and k:lower()==name:lower() then return true end
    end
    return false
end

local function readable(s)
    return not (issecretvalue and issecretvalue(s)) and type(s)=="string" and s~=""
end
-- Forever intentionally withholds realm names. Use the ruleset supplied by
-- the game, never the character's current PvP flag or a guessed server ID.
local function ruleset()
    local rules=Enum and Enum.GameRule
    local active=C_GameRules and C_GameRules.IsGameRuleActive
    if not rules or not active then return end
    local function read(rule)
        if not rule then return end
        local ok,value=pcall(active,rule)
        if ok and not (issecretvalue and issecretvalue(value)) and type(value)=="boolean" then
            return value
        end
    end
    local hc=read(rules.HardcoreRuleset)
    if hc then return "Hardcore" end
    if rules.HardcoreRuleset and hc==nil then return end
    local pvp,rp=read(rules.PvPRuleset),read(rules.RPRuleset)
    if pvp==nil or rp==nil then return end
    if pvp then return rp and "RPvP" or "PvP" end
    return rp and "RP" or "PvE"
end
local function defaultLabel()
    local first,last=UnitName("player")
    local regional=RegionalUniqueNamesEnabled and RegionalUniqueNamesEnabled()
    if UnitFullName and (not readable(first) or (regional and not readable(last))) then
        local given,family=UnitFullName("player")
        if readable(given) then first=given end
        if readable(family) then last=family end
    end
    local label=readable(first) and first or "My profile"
    if regional and readable(first) and readable(last) then label=first.." "..last end
    local realm=GetRealmName and GetRealmName()
    local group=regional and ruleset()
    if readable(realm) then label=label.." - "..realm end
    if group and group~=realm then label=label.." - "..group end
    return label
end

-- Open at login, after both SavedVariables scopes and player identity are ready.
-- Only the caller's explicit settings snapshot is eligible for migration.
function P:Open(store,seed,options)
    local id=UnitGUID("player")
    if (issecretvalue and issecretvalue(id)) or type(id)~="string" or id=="" then
        return nil,"WoW has not provided a character ID yet. Try Profiles again once in the world."
    end
    if type(store)~="table" or (store.version and store.version~=1) then
        return nil,"This version cannot read the account profile data."
    end
    store.profiles=store.profiles or {}
    store.assignments=store.assignments or {}
    if type(store.profiles)~="table" or type(store.assignments)~="table" then
        return nil,"The account profile list is damaged. Your character settings are unchanged."
    end
    local m=setmetatable({store=store,id=id,options=options},Model)
    local name,layout=m:Current()
    if name and type(layout)~="table" then
        return nil,"The assigned profile is missing. Your character settings are unchanged."
    end
    if not name then
        -- Only the GUID identifies the owner. Forever can return an empty
        -- realm indefinitely and uses the second name for a surname.
        local base=defaultLabel()
        name=base
        local i=1
        while m:Exists(name) do
            i=i+1
            name=base.." ("..i..")"
        end
        store.profiles[name]=clone(seed or options.defaults())
        store.assignments[id]=name
    end
    store.version=1
    return m
end

function Model:Change(op,source,input,data)
    if InCombatLockdown() then return nil,"Wait until combat ends." end
    local profiles,assignments=self.store.profiles,self.store.assignments
    local current,layout=self:Current()
    if op=="new" or op=="rename" or op=="duplicate" or op=="import" then
        local name=clean(input)
        if not name then return nil,"Enter a valid profile name (up to 64 bytes)." end
        if self:Exists(name,op=="rename" and current or nil) then return nil,"That name is taken." end
        if op=="rename" then
            profiles[current]=nil
            profiles[name]=layout
            for id,v in pairs(assignments) do if v==current then assignments[id]=name end end
        elseif op=="import" then
            local value=self:Decode(data)
            if not value then return nil,"Invalid profile for this addon." end
            profiles[name]=value
        else
            profiles[name]=clone(op=="duplicate" and layout or self.options.defaults())
        end
        assignments[self.id]=name
    elseif op=="reset" then
        profiles[current]=clone(self.options.defaults())
    elseif not profiles[source] or source==current then
        return nil,"Choose a different profile."
    elseif op=="select" then
        assignments[self.id]=source
    elseif op=="copy" then
        profiles[current]=clone(profiles[source])
    elseif op=="delete" then
        if self:Count(source)>0 then return nil,"That profile is still in use." end
        profiles[source]=nil
    else return nil,"Unknown action." end
    self.options.changed(self:Current())
    return true
end

-- No executable imports. Each addon validates its own settings schema.
function Model:Encode()
    local _,layout=self:Current()
    local options=self.options
    local ok,text=pcall(function()
        if not options.validate(layout) then return end
        return options.prefix..C_EncodingUtil.EncodeBase64(C_EncodingUtil.SerializeCBOR(layout))
    end)
    if ok and text and #text<=65536 then return text end
end
function Model:Decode(text)
    local prefix=self.options.prefix
    if type(text)~="string" or #text>65536 or text:sub(1,#prefix)~=prefix then return end
    local ok,result=pcall(function()
        local value=C_EncodingUtil.DeserializeCBOR(C_EncodingUtil.DecodeBase64(text:sub(#prefix+1)))
        if self.options.validate(value) then return value end
    end)
    if ok then return result end
end

-- Keep the entire window, including its open menus, in one embedded library.
-- Host APIs are optional and are resolved when a player first opens Profiles.
local function appearance()
    local forge=ForeverForge
    if not (forge and forge.Media and forge.Widgets and forge.Config and C_AddOns
        and C_AddOns.IsAddOnLoaded("ForeverForge_UI")) then forge=nil end
    local day=not forge and DaylightUI and DaylightUI.API
    if not (day and day.major==1 and day.Skin and day.Text and day.Colors and day.Accent) then day=nil end
    local eui=not forge and not day and EllesmereUI
    local theme=forge and "Forge" or day and "Daylight" or eui and "EUI" or "Blizzard"
    local media,look
    local accent,body,muted={1,.82,.24},{1,.97,.9},{.78,.74,.66}
    if forge then
        media=forge.Media
        local key=forge.Config:GetStore("ui"):Get("look","suite")
        look=media.skins and media.skins[key] and key or media.look
        local pal=media:Palette(look)
        accent,body,muted=pal.accent or accent,pal.text or body,pal.textMuted or muted
    elseif day then
        local ink=day.Colors()
        accent,body,muted={day.Accent()},ink.TEXT or body,ink.LABEL or muted
    elseif eui then
        local c=eui.ELLESMERE_GREEN or {r=.05,g=.82,b=.62}
        accent=eui.GetAccentColor and {eui.GetAccentColor()} or {c.r,c.g,c.b}
    end
    local function panel(frame,inset)
        if forge then media:CreatePanel(frame,inset and "inset" or "panel",nil,look)
        elseif day then day.Skin(frame,{window=not inset,noBevel=inset,bgAlpha=1})
        elseif eui then
            local bg=frame:CreateTexture(nil,"BACKGROUND")
            bg:SetAllPoints()
            local v=inset and .078 or .035
            bg:SetColorTexture(v,v,v+.008,.98)
            if eui.PP and eui.PP.CreateBorder then eui.PP.CreateBorder(frame,0,0,0,.95,1,"BORDER",1) end
            local edge=frame:CreateTexture(nil,"BORDER")
            edge:SetPoint("TOPLEFT",1,-1)
            edge:SetPoint("TOPRIGHT",-1,-1)
            edge:SetHeight(1)
            edge:SetColorTexture(accent[1],accent[2],accent[3],inset and .28 or .95)
        else
            frame:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8",edgeFile="Interface\\Tooltips\\UI-Tooltip-Border",
                edgeSize=12,insets={left=2,right=2,top=2,bottom=2}})
            frame:SetBackdropColor(.065,.05,.035,1)
            frame:SetBackdropBorderColor(.87,.72,.49,1)
        end
    end
    local function label(parent,value,font)
        local large=font=="GameFontNormalLarge"
        local small=font=="GameFontHighlightSmall" or font=="GameFontRedSmall"
        local color=font=="GameFontRedSmall" and {1,.38,.32}
            or (large or font=="GameFontNormal") and accent or small and muted or body
        local fs
        if forge then
            fs=media:Label(parent,value,large and "display" or "body",large and 15 or small and 12 or 13,color,nil,look)
        elseif day then
            fs=day.Text(parent,large and "head" or small and "small" or "body","LEFT")
        else
            fs=parent:CreateFontString(nil,"OVERLAY",font or "GameFontHighlight")
            if eui and eui.GetFontPath then
                fs:SetFont(eui.GetFontPath(),large and 15 or small and 12 or 13,
                    eui.GetFontOutlineFlag and eui.GetFontOutlineFlag() or "")
            end
        end
        fs:SetTextColor(unpack(color))
        fs:SetText(value)
        fs:SetJustifyH("LEFT")
        return fs
    end
    local function highlight(b)
        local hi=b:CreateTexture(nil,"HIGHLIGHT")
        hi:SetAllPoints()
        hi:SetColorTexture(accent[1],accent[2],accent[3],.19)
    end
    local function action(parent,value,w,h)
        if day and day.Button then
            local b=day.Button(parent,value,h)
            b.profileText=b.text
            return b
        elseif forge and forge.Widgets.Button then
            return forge.Widgets:Button(parent,value,"ghost",w,h)
        elseif theme=="Blizzard" then
            return CreateFrame("Button",nil,parent,"UIPanelButtonTemplate")
        end
        local b=CreateFrame("Button",nil,parent,"BackdropTemplate")
        b:SetSize(w,h)
        panel(b,true)
        b.profileText=label(b,value,"GameFontNormal")
        b.profileText:SetPoint("CENTER")
        highlight(b)
        return b
    end
    return theme,accent,panel,label,action,highlight
end

local function setButtonText(b,value)
    if b.profileText then b.profileText:SetText(value) else b:SetText(value) end
end

local function dialog(model)
    local opts=model.options
    local theme,accent,panel,label,action,highlight=appearance()
    local native=theme=="Blizzard"
    local f=CreateFrame("Frame",opts.key.."ProfileWindow",UIParent,native and "BasicFrameTemplateWithInset" or "BackdropTemplate")
    f.profileTheme=theme
    f:SetSize(420,256)
    f:SetPoint("CENTER")
    f:SetClampedToScreen(true)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart",f.StartMoving)
    f:SetScript("OnDragStop",f.StopMovingOrSizing)
    if not native then panel(f,false) end
    local title=f.TitleText or (f.TitleContainer and f.TitleContainer.TitleText)
    if not title then
        title=label(f,"","GameFontNormalLarge")
        title:SetPoint("TOPLEFT",22,-11)
    end
    title:SetText(opts.title.." - Profiles")
    table.insert(UISpecialFrames,f:GetName())

    local function pane()
        local p=CreateFrame("Frame",nil,f)
        p:SetAllPoints(f)
        return p
    end
    local main,detail=pane(),pane()
    f.main,f.detail=main,detail
    local function at(parent,obj,x,y,w,h)
        obj:SetPoint("TOPLEFT",parent,"TOPLEFT",x,-y)
        obj:SetSize(w,h)
        return obj
    end
    local function text(parent,y,h,value,font)
        local l=at(parent,label(parent,value,font),23,y,374,h)
        l:SetWordWrap(true)
        return l
    end
    local function control(parent,x,y,w,h,value,fn)
        local b=at(parent,action(parent,value,w,h),x,y,w,h)
        setButtonText(b,value)
        b:SetScript("OnClick",fn)
        return b
    end
    if not native then
        f.close=control(f,383,6,28,23,"X",function() f:Hide() end)
    end
    local function button(parent,x,w,value,fn)
        return control(parent,x,209,w,26,value,fn)
    end
    local function input(y,limit)
        local box=at(detail,CreateFrame("EditBox",nil,detail,native and "InputBoxTemplate" or "BackdropTemplate"),29,y,367,26)
        if not native then
            panel(box,true)
            box:SetTextInsets(7,7,0,0)
            box:SetFontObject(GameFontHighlight)
            if title.GetFont then
                local face,_,flags=title:GetFont()
                if face then box:SetFont(face,13,flags or "") end
            end
        end
        box:SetMaxLetters(limit)
        box:SetAutoFocus(false)
        box:SetScript("OnEscapePressed",function(self) self:ClearFocus() end)
        box:SetScript("OnEnterPressed",function(self) self:ClearFocus() end)
        return box
    end

    -- The native menu can draw below a FULLSCREEN_DIALOG. Give the entire
    -- popup an opaque layer above the controls, including between its rows.
    local menu=CreateFrame("Frame",nil,f,"BackdropTemplate")
    f.popup=menu
    menu:Hide()
    menu:SetFrameStrata(f:GetFrameStrata())
    menu:SetFrameLevel(f:GetFrameLevel()+40)
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    menu:EnableMouseWheel(true)
    local base=menu:CreateTexture(nil,"BACKGROUND",nil,-8)
    base:SetAllPoints()
    base:SetColorTexture(.045,.045,.052,1)
    menu.base=base
    panel(menu,true)
    local rows,offset,limit={},0,8
    menu.rows=rows
    local function closeMenu()
        menu:Hide()
        menu.owner,menu.entries=nil,nil
    end
    menu:SetScript("OnShow",function(self) self:RegisterEvent("GLOBAL_MOUSE_DOWN") end)
    menu:SetScript("OnHide",function(self) self:UnregisterEvent("GLOBAL_MOUSE_DOWN") end)
    menu:SetScript("OnEvent",function(self)
        if not self:IsMouseOver() and not (self.owner and self.owner:IsMouseOver()) then closeMenu() end
    end)
    f:HookScript("OnDragStart",closeMenu)
    local function scroll(delta)
        local list=menu.entries
        if not list then return end
        offset=math.max(0,math.min(offset+delta,#list-limit))
        for i,row in ipairs(rows) do
            local entry=list[i+offset]
            row.entry=entry
            row:SetShown(entry~=nil)
            if entry then
                row.label:SetText(entry.title)
                row.mark:SetShown(entry.checked==true)
                row:SetEnabled(not entry.disabled)
                row:SetAlpha(entry.disabled and .48 or 1)
            end
        end
        local paging=#list>limit
        menu.prev:SetShown(paging)
        menu.next:SetShown(paging)
        menu.range:SetShown(paging)
        if paging then
            menu.prev:SetEnabled(offset>0)
            menu.next:SetEnabled(offset+limit<#list)
            menu.range:SetText((offset+1).." - "..(offset+limit).." / "..#list)
        end
    end
    for i=1,limit do
        local row=at(menu,CreateFrame("Button",nil,menu),5,5+(i-1)*25,366,25)
        rows[i]=row
        highlight(row)
        row.label=label(row,"")
        row.label:SetPoint("LEFT",12,0)
        row.label:SetPoint("RIGHT",-26,0)
        row.label:SetWordWrap(false)
        row.mark=row:CreateTexture(nil,"ARTWORK")
        row.mark:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
        row.mark:SetSize(20,20)
        row.mark:SetPoint("RIGHT",-6,0)
        row:SetScript("OnClick",function(self)
            local entry=self.entry
            if not entry or entry.disabled then return end
            closeMenu()
            entry.run()
        end)
        row:SetScript("OnEnter",function(self)
            if self.label.IsTruncated and self.label:IsTruncated() then
                GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
                GameTooltip:SetText(self.entry.title)
                GameTooltip:Show()
            end
        end)
        local function leave(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end
        row:SetScript("OnLeave",leave)
        row:SetScript("OnHide",leave)
    end
    menu.prev=control(menu,10,207,37,22,"<",function() scroll(-limit) end)
    menu.next=control(menu,329,207,37,22,">",function() scroll(limit) end)
    menu.range=label(menu,"","GameFontHighlightSmall")
    menu.range:SetPoint("BOTTOM",0,12)
    menu:SetScript("OnMouseWheel",function(_,delta) scroll(-delta) end)
    local function openMenu(owner,entries)
        if #entries==0 then return end
        menu.owner,menu.entries=owner,entries
        local height=10+25*math.min(#entries,limit)+(#entries>limit and 26 or 0)
        menu:SetSize(376,height)
        menu:ClearAllPoints()
        local above=(owner:GetBottom() or 0)<height+6
        menu:SetPoint(above and "BOTTOMRIGHT" or "TOPRIGHT",owner,above and "TOPRIGHT" or "BOTTOMRIGHT",0,above and 2 or -2)
        offset=0
        for i,item in ipairs(entries) do if item.checked then offset=math.floor((i-1)/limit)*limit end end
        scroll(0)
        menu:Show()
    end
    local function dropdown(x,y,w,build)
        local b=at(main,CreateFrame("Button",nil,main,"BackdropTemplate"),x,y,w,26)
        panel(b,true)
        highlight(b)
        b.profileText=label(b,"")
        b.profileText:SetPoint("LEFT",10,0)
        b.profileText:SetPoint("RIGHT",-28,0)
        b.profileText:SetWordWrap(false)
        local arrow=b:CreateTexture(nil,"ARTWORK")
        arrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
        arrow:SetSize(20,20)
        arrow:SetPoint("RIGHT",-5,0)
        arrow:SetVertexColor(accent[1],accent[2],accent[3],1)
        b:SetScript("OnClick",function(self)
            if menu.owner==self then closeMenu() return end
            closeMenu()
            openMenu(self,build())
        end)
        return b
    end
    text(main,37,19,"Current profile","GameFontNormal")
    local scope=text(main,85,21,"","GameFontHighlightSmall")
    local line=main:CreateTexture(nil,"ARTWORK")
    at(main,line,23,112,374,1)
    line:SetColorTexture(accent[1],accent[2],accent[3],.25)
    text(main,120,19,"Copy from","GameFontNormal")
    local hint=text(main,168,30,"","GameFontHighlightSmall")
    local heading=text(detail,37,22,"","GameFontNormalLarge")
    local prompt=text(detail,60,106,"")
    local nameLabel=text(detail,63,19,"New profile name","GameFontNormal")
    local codeLabel=text(detail,118,19,"Profile code","GameFontNormal")
    local errorText=text(detail,172,32,"","GameFontRedSmall")
    f.nameBox=input(109,64)
    f.code=input(139,65536)
    local op,source,destination,renameTo
    local function refresh(message)
        closeMenu()
        op,source,destination,renameTo=nil,nil,nil,nil
        f.nameBox:ClearFocus()
        f.code:ClearFocus()
        f.nameBox:SetText("")
        f.code:SetText("")
        detail:Hide()
        main:Show()
        local current=model:Current()
        local n=model:Count(current)
        scope:SetText(n==1 and "Only this character uses this profile." or ("Changes apply to all "..n.." characters using this profile."))
        local canCopy=#model:List()>1
        setButtonText(f.current,current)
        setButtonText(f.copy,canCopy and "Choose a profile" or "No other profiles")
        f.copy:SetEnabled(canCopy)
        f.copy:SetAlpha(canCopy and 1 or .55)
        hint:SetText(message or (canCopy and "Copy settings once. Future edits stay separate." or "Create a second profile to copy settings between profiles."))
    end

    local function show(action,from,caption,description,accept)
        op,source,destination=action,from,model:Current()
        main:Hide()
        detail:Show()
        heading:SetText(caption)
        local transfer=op=="import" or op=="export"
        local naming=op=="new" or op=="duplicate" or op=="rename" or op=="import"
        prompt:ClearAllPoints()
        at(detail,prompt,23,60,374,naming and (transfer and 23 or 42) or transfer and 54 or 106)
        prompt:SetText(description)
        errorText:SetText("")
        nameLabel:SetShown(op=="import")
        f.nameBox:SetShown(naming)
        if naming then
            f.nameBox:ClearAllPoints()
            at(detail,f.nameBox,29,transfer and 85 or 111,367,26)
            f.nameBox:SetText(op=="rename" and destination or "")
            f.nameBox:SetFocus()
            f.nameBox:HighlightText()
        else f.nameBox:ClearFocus() end
        codeLabel:SetShown(transfer)
        f.code:SetShown(transfer)
        f.confirm:SetShown(accept~=nil)
        setButtonText(f.confirm,accept or "")
        setButtonText(f.cancel,accept and "Cancel" or "Done")
        if op=="export" then
            local code=model:Encode()
            f.code:SetText(code or "")
            if code then f.code:SetFocus() f.code:HighlightText()
            else errorText:SetText("Could not export this profile.") end
        elseif op=="import" then f.code:SetText("") end
    end
    local function warning()
        local n=model:Count(model:Current())
        return n>1 and ("\n|cffffcc00This affects all "..n.." characters using this profile.|r") or ""
    end
    local function apply(action,from,name)
        local ok,err=model:Change(action,from,name,f.code:GetText())
        if ok then
            refresh(action=="copy" and "|cff80ff80Settings copied. The two profiles are independent.|r" or nil)
        elseif detail:IsShown() then errorText:SetText(err)
        else hint:SetText(err) end
    end
    f.confirm=button(detail,164,111,"",function()
        if not op or op=="export" then return end
        if destination~=model:Current() then refresh("The active profile changed. Please try again.") return end
        if op=="rename" and model:Count(destination)>1 then
            renameTo=clean(f.nameBox:GetText())
            if not renameTo or model:Exists(renameTo,destination) then
                errorText:SetText("Enter a valid, unused profile name.")
                return
            end
            show("confirmRename",nil,"Rename shared profile?",destination.."  to  "..renameTo..warning(),"Rename")
            return
        end
        if op=="confirmRename" then apply("rename",nil,renameTo)
        else apply(op,source,f.nameBox:GetText()) end
    end)
    f.cancel=button(detail,283,113,"Cancel",function() refresh() end)
    local function profileChoices(kind)
        local list={}
        local current=model:Current()
        for _,value in ipairs(model:List()) do
            local name=value
            local n=model:Count(name)
            if kind=="select" or (kind=="copy" and name~=current) or (kind=="delete" and n==0) then
                list[#list+1]={title=name,checked=name==current,run=function()
                    if kind=="copy" then
                        show("copy",name,"Replace current settings?",
                            "Copy from "..name.."\nReplace "..current.."\n\n"..opts.note..warning(),"Copy")
                    elseif kind=="delete" then
                        show("delete",name,"Delete profile?","Permanently delete "..name.."?","Delete")
                    elseif name~=current then
                        if n==0 then apply("select",name) return end
                        local who=n==1 and "one other character" or (n.." other characters")
                        show("select",name,"Share this profile?",name.."\n\nFuture edits will be shared with "..who..".","Use profile")
                    end
                end}
            end
        end
        return list
    end
    f.current=dropdown(22,57,376,function() return profileChoices("select") end)
    f.copy=dropdown(22,140,376,function() return profileChoices("copy") end)
    f.new=button(main,22,117,"New profile",function()
        show("new",nil,"New profile","Enter a name to start with the default settings.","Create")
    end)
    f.duplicate=button(main,146,105,"Save as",function()
        show("duplicate",nil,"Save as","Enter a name for an independent copy of the current profile.","Save")
    end)
    f.more=dropdown(259,209,138,function()
        local unused=profileChoices("delete")
        return {
            {title="Rename profile",run=function()
                show("rename",nil,"Rename profile","Enter a new name for the current profile.","Rename")
            end},
            {title="Import",run=function() show("import",nil,"Import profile","","Import") end},
            {title="Export",run=function()
                show("export",nil,"Export profile","Copy the selected code to share the current profile.")
            end},
            {title="Reset profile",run=function()
                show("reset",nil,"Reset profile?","Restore default settings for "..model:Current().."?"..warning(),"Reset")
            end},
            {title="Delete unused profile",disabled=#unused==0,run=function() openMenu(f.more,unused) end},
        }
    end)
    setButtonText(f.more,"More options")
    f:SetScript("OnHide",function()
        closeMenu()
        op=nil
        f.nameBox:ClearFocus()
        f.code:ClearFocus()
    end)
    f.refresh=refresh
    return f
end
function Model:Show()
    if not self.frame then self.frame=dialog(self) end
    self.frame:Show()
    self.frame.refresh()
end

-- Build on demand. One reader can show any addon's notes without opening
-- or changing a profile. Nothing is saved or shown at login.
function P:ShowNews(addon,title,notes)
    self.newsWindows=self.newsWindows or {}
    local f=self.newsWindows[addon]
    if self.news and self.news~=f then self.news:Hide() end
    if not f then
        local theme,_,panel,label,action=appearance()
        local native=theme=="Blizzard"
        f=CreateFrame("Frame",addon.."ReleaseNotes",UIParent,native and "BasicFrameTemplateWithInset" or "BackdropTemplate")
        self.newsWindows[addon]=f
        f:SetFrameStrata("FULLSCREEN_DIALOG")
        f:SetClampedToScreen(true)
        f:SetPoint("CENTER")
        f:EnableMouse(true)
        f:SetMovable(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart",f.StartMoving)
        f:SetScript("OnDragStop",f.StopMovingOrSizing)
        if not native then
            panel(f,false)
            local close=action(f,"X",28,23)
            setButtonText(close,"X")
            close:SetSize(28,23)
            close:SetPoint("TOPRIGHT",-8,-6)
            close:SetScript("OnClick",function() f:Hide() end)
        end
        f.heading=f.TitleText or (f.TitleContainer and f.TitleContainer.TitleText)
        if not f.heading then
            f.heading=label(f,"","GameFontNormalLarge")
            f.heading:SetPoint("TOPLEFT",20,-10)
        end
        table.insert(UISpecialFrames,f:GetName())
        f.scroll=CreateFrame("ScrollFrame",nil,f,"UIPanelScrollFrameTemplate")
        f.scroll:SetPoint("TOPLEFT",20,-42)
        f.scroll:SetPoint("BOTTOMRIGHT",-40,20)
        f.scroll:EnableMouseWheel(true)
        f.scroll:SetScript("OnMouseWheel",function(self,delta)
            self:SetVerticalScroll(math.max(0,math.min(self:GetVerticalScrollRange(),self:GetVerticalScroll()-delta*38)))
        end)
        f.body=CreateFrame("Frame",nil,f.scroll)
        f.body:SetSize(400,1)
        f.scroll:SetScrollChild(f.body)
        f.label=label
    end
    self.news=f
    f.heading:SetText(title.." - What's New")
    local width=math.min(490,UIParent:GetWidth()-32)
    f:SetWidth(width)
    f.body:SetWidth(width-60)
    if not f.lines then
        f.lines={}
        for i,entry in ipairs(notes) do
            local version,section=entry[1]=="version",entry[1]=="heading"
            local value=version and (entry[2]=="Unreleased" and "Preview" or "Version "..entry[2]) or entry[2]
            local font=version and "GameFontNormalLarge" or section and "GameFontNormal" or "GameFontHighlight"
            local line=f.label(f.body,value,font)
            line:SetWordWrap(true)
            line:SetJustifyV("TOP")
            f.lines[i]=line
        end
    end
    local y=0
    for i,line in ipairs(f.lines) do
        local kind=notes[i][1]
        if i>1 then y=y+(kind=="version" and 16 or kind=="heading" and 6 or 0) end
        local indent=kind=="item" and 10 or 0
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT",indent,-y)
        line:SetWidth(width-62-indent)
        line:SetHeight(0)
        local h=math.ceil(line:GetStringHeight())+2
        line:SetHeight(h)
        y=y+h+8
    end
    f.body:SetHeight(math.max(1,y))
    f:SetHeight(math.min(UIParent:GetHeight()-32,480,math.max(165,y+64)))
    f:Show()
    f.scroll:SetVerticalScroll(0)
    f:Raise()
end
