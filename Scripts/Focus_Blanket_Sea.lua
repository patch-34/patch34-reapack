-- @description Focus Blanket - Sea
-- @version 0.2.0
-- @author Aleksei Vorobev / patch34
-- @about
--   Standalone listening view for REAPER 7. Run again to close.
--   Uses silent, temporary media items. Close before editing, saving or rendering.
--   Temporarily shades the arrange background and cursors, restoring them on exit.
--   No sound analysis, media files, extensions or companion scripts required.

local r = reaper
local project = r.EnumProjects(-1, '')
local _, _, section, command = r.get_action_context()
local namespace = 'patch34.FocusBlanket.Motion'
local trackKey = 'P_EXT:patch34_focus_motion_01'
local token = r.genGuid()
local gridAction = 40145
local floor, min, max, abs = math.floor, math.min, math.max, math.abs
local sin, cos = math.sin, math.cos
local function clamp(a,lo,hi) return min(hi,max(lo,a)) end
local function round(x) return floor(x+.5) end
local function smooth(x) x=clamp(x,0,1); return x*x*(3-2*x) end
local function view() return r.GetSet_ArrangeView2(project,false,0,0,0,0) end
local function focusTime()
  if r.GetPlayStateEx(project) & 3 ~= 0 then return r.GetPlayPositionEx(project) end
  return r.GetCursorPositionEx(project)
end
local function current() return project == r.EnumProjects(-1,'') end
local function valid(t) return t and r.ValidatePtr2(project,t,'MediaTrack*') end
local function get(k) return r.GetExtState(namespace,k) end
local function put(k,v) r.SetExtState(namespace,k,v,false) end
local function light(v)
  if section and command and command>0 then
    r.SetToggleCommandState(section,command,v)
    r.RefreshToolbar2(section,command)
  end
end
local function batch(fn)
  r.PreventUIRefresh(1)
  local ok,msg=xpcall(fn,debug.traceback)
  r.PreventUIRefresh(-1)
  if not ok then error(msg,0) end
end
local track, guid, before, grid, oldStart, oldEnd, oldPos, anchor, oldY, limit
local dots, owned = {}, {}
local height, visible, width, left, span, zoom, nextMeasure
local t0, nextFrame, requested
local function metric(key) return r.GetMediaTrackInfo_Value(track,key) end

-- Locate the visible slice of one tall free-positioning track, in screen
-- coordinates. Do not zoom, resize or minimize any of the user's tracks.
local function measure()
  local a,b=r.GetSet_ArrangeView2(project,false,0,1,0,0)
  if b<=a then return visible or min(height,round(width*.52)) end
  local x=round((left+span*.52-a)/(b-a))
  local _,my=r.GetMousePosition()
  local _,y1,_,y2=r.my_getViewport(0,0,0,0,x,my,x+1,my+1,false)
  local function inside(y) return r.GetTrackFromPoint(x,y)==track end
  local function scan(lo,hi,step)
    local first,last
    for y=lo,hi,step do
      if inside(y) then first=first or y;last=y end
    end
    if not first then return end
    local l,h=first-step,first
    while h-l>1 do local m=floor((h+l)/2); if inside(m) then h=m else l=m end end
    first=h
    l,h=last,last+step
    while h-l>1 do local m=floor((h+l)/2); if inside(m) then l=m else h=m end end
    return l-first+1
  end
  local v=scan(min(y1,y2),max(y1,y2),48)
  if not v and not visible then v=scan(-8192,8192,96) end
  return clamp((v and v>64 and v-10 or visible or round(width*.52)),48,height)
end

local function geometry(now)
  local a,b=view()
  local z=r.GetHZoomLevel()
  local h=metric('I_TCPH')
  if h<40 or z<=0 or b<=a then return false end
  local changed=not zoom or abs(z-zoom)>.001 or abs(span-(b-a))>.0001 or h~=height
  left,span,zoom,height=a,b-a,z,h
  width=max(1,span*zoom-16)
  if changed or now>=nextMeasure then
    visible=measure()
    nextMeasure=now+1.25
  end
  -- Keep the temporary pixels from lengthening an existing programme.
  if limit>0 then width=min(width,(limit-left)*zoom) end
  return width>1
end

-- Store the visible colors (including other scripts' temporary overrides).
-- The .ReaperTheme file is never written to. Do not overwrite later changes.
local background, palette = {39,44,47}, {}
local savedColors, themePath = {}, nil
local function shade(key,rgb)
  local old=r.GetThemeColor(key,0)
  if old<0 then return end
  local desired=r.ColorToNative(rgb[1],rgb[2],rgb[3])
  if desired==old then return end
  if r.SetThemeColor(key,desired,1)~=-1 then
    savedColors[key]={old=old, applied=r.GetThemeColor(key,0)}
  end
end
local function night()
  themePath=r.GetLastColorThemeFile()
  shade('col_tr1_bg',background)
  shade('selcol_tr1_bg',background)
  shade('playcursor_color',{79,95,100})
  shade('col_cursor',{52,63,66})
  shade('col_cursor2',{52,63,66})
end
local function daylight()
  if themePath~=r.GetLastColorThemeFile() then return end
  for key,c in pairs(savedColors) do
    if r.GetThemeColor(key,0)==c.applied then
      r.SetThemeColor(key,-1,0)
      if r.GetThemeColor(key,0)~=c.old then r.SetThemeColor(key,c.old,1) end
    end
  end
end
local function colour(rgb,gain)
  local k=round(clamp(gain,0,1)*256)
  local cache=palette[rgb]
  if not cache then cache={};palette[rgb]=cache end
  if not cache[k] then
    local function c(i) return round(background[i]+(rgb[i]-background[i])*k/256) end
    cache[k]=r.ColorToNative(c(1),c(2),c(3)) | 0x1000000
  end
  return cache[k]
end
local function addDot(d)
  local it=assert(r.AddMediaItemToTrack(track))
  d.it=it
  owned[it]=true
  r.GetSetMediaItemInfo_String(it,trackKey,guid,true)
  r.SetMediaItemInfo_Value(it,'C_BEATATTACHMODE',0)
  r.SetMediaItemInfo_Value(it,'B_LOOPSRC',0)
  r.SetMediaItemInfo_Value(it,'D_LENGTH',.00001)
  r.SetMediaItemInfo_Value(it,'F_FREEMODE_H',.002)
  dots[#dots+1]=d
end

-- Empty items without takes avoid the source/loop triangle in the default theme.
-- FIPM leaves a small vertical margin. Only write values that changed.
local function pixel(d,x,y,size,rgb,gain)
  -- Free-positioning items keep their outline even at background brightness.
  -- Park fully faded items out of sight instead of shrinking to black specks.
  if gain<.025 then
    if d.sy~=.97 then
      r.SetMediaItemInfo_Value(d.it,'F_FREEMODE_Y',.97)
      d.sy=.97
    end
    return
  end
  local side=clamp(round(size),6,20)
  local len=min(side/zoom,max(.00001,width/zoom))
  local pos=max(0,left+round(clamp(x*width-side*.5,0,max(0,width-side-2)))/zoom)
  if limit>0 then len=min(len,limit);pos=min(pos,max(0,limit-len)) end
  local py=round(y*(visible-12)+6-side*.5)-3
  local sy=clamp(py/height,0,1)
  local sh=(side+4)/height
  local col=colour(rgb,gain)
  local it=d.it
  if d.len~=len then r.SetMediaItemLength(it,len,false);d.len=len end
  if d.pos~=pos then r.SetMediaItemPosition(it,pos,false);d.pos=pos end
  if d.sy~=sy then r.SetMediaItemInfo_Value(it,'F_FREEMODE_Y',sy);d.sy=sy end
  if d.sh~=sh then r.SetMediaItemInfo_Value(it,'F_FREEMODE_H',sh);d.sh=sh end
  if d.col~=col then r.SetMediaItemInfo_Value(it,'I_CUSTOMCOLOR',col);d.col=col end
end

-- Three wave fronts sampled at the same points as the motion study.
local layers={
  {y=408,a=15,b=12,size=12,gain=.34,rgb={106,143,151}},
  {y=501,a=30,b=18,size=17,gain=.68,rgb={130,177,172}},
  {y=596,a=19,b=22,size=14,gain=.33,rgb={104,150,158}}
}
local function create()
  addDot{x=109.107156,p=3.6784902,k=0,weight=0.9373305}
  addDot{x=228.490848,p=5.5401314,k=0,weight=0.7458783}
  addDot{x=326.184140,p=2.6631881,k=0,weight=0.7224735}
  addDot{x=362.474576,p=3.2133386,k=0,weight=0.6619293}
  addDot{x=468.959127,p=3.8344760,k=0,weight=0.9105510}
  addDot{x=595.723523,p=0.5426120,k=0,weight=0.6244933}
  addDot{x=656.239865,p=3.4663109,k=0,weight=0.9355375}
  addDot{x=787.540148,p=5.8639501,k=0,weight=0.8355169}
  addDot{x=870.707843,p=1.8334915,k=0,weight=0.7255408}
  addDot{x=935.756113,p=3.3615481,k=0,weight=0.8429023}
  addDot{x=1054.968723,p=2.4616457,k=0,weight=0.7695595}
  addDot{x=1127.208757,p=5.1193818,k=0,weight=0.8324173}
  addDot{x=1255.454354,p=5.0970496,k=0,weight=0.7123354}
  addDot{x=1306.858928,p=1.7765692,k=0,weight=0.9628840}
  addDot{x=99.049439,p=2.5463311,k=1,weight=0.9106305}
  addDot{x=136.241940,p=5.4347272,k=1,weight=0.6361060}
  addDot{x=207.040638,p=6.1568146,k=1,weight=0.7680290}
  addDot{x=250.991490,p=0.8219259,k=1,weight=0.7101015}
  addDot{x=296.960601,p=1.8599790,k=1,weight=0.6273951}
  addDot{x=354.557285,p=0.6551485,k=1,weight=0.8098382}
  addDot{x=413.793547,p=1.4284464,k=1,weight=0.9772874}
  addDot{x=464.953943,p=3.3377493,k=1,weight=0.9578733}
  addDot{x=537.730050,p=6.0641264,k=1,weight=0.8437635}
  addDot{x=597.183753,p=0.4088282,k=1,weight=0.8936399}
  addDot{x=631.009740,p=2.0148663,k=1,weight=0.9078512}
  addDot{x=702.073049,p=2.1471345,k=1,weight=0.7453673}
  addDot{x=738.733292,p=5.8655237,k=1,weight=0.8458888}
  addDot{x=792.993338,p=3.3428052,k=1,weight=0.6231023}
  addDot{x=848.375124,p=3.1490751,k=1,weight=0.9890694}
  addDot{x=926.683271,p=3.4385424,k=1,weight=0.9052448}
  addDot{x=957.674522,p=4.3596612,k=1,weight=0.9984738}
  addDot{x=1008.798432,p=5.8569176,k=1,weight=0.9941501}
  addDot{x=1072.272832,p=5.1117381,k=1,weight=0.9954501}
  addDot{x=1118.552454,p=2.9189786,k=1,weight=0.8375247}
  addDot{x=1199.136388,p=1.6704778,k=1,weight=0.9007265}
  addDot{x=1250.577658,p=5.3872724,k=1,weight=0.8938043}
  addDot{x=1311.793528,p=3.7934875,k=1,weight=0.8172910}
  addDot{x=1350.984261,p=2.5546173,k=1,weight=0.7850433}
  addDot{x=125.369498,p=2.4615526,k=2,weight=0.6580299}
  addDot{x=248.276694,p=5.9350488,k=2,weight=0.7224305}
  addDot{x=435.879423,p=5.2277594,k=2,weight=0.7813876}
  addDot{x=495.190196,p=5.5201731,k=2,weight=0.9820197}
  addDot{x=636.008726,p=4.2003936,k=2,weight=0.9014310}
  addDot{x=797.494809,p=0.7558118,k=2,weight=0.6943163}
  addDot{x=939.059038,p=3.9871954,k=2,weight=0.8686450}
  addDot{x=1029.163451,p=5.5247104,k=2,weight=0.9106214}
  addDot{x=1180.571455,p=5.3683132,k=2,weight=0.7208058}
  addDot{x=1317.149251,p=3.2679777,k=2,weight=0.9873028}
end
local function draw(d,t,s)
  local l=layers[d.k+1]
  local a=d.x/110-t*.63+d.k*1.4
  local b=d.x/196+t*.39+d.k*1.7
  local y=l.y+l.a*sin(a)+l.b*sin(b)+4*sin(d.p+t*.26)
  local gain=(l.gain+.16*sin(.62*t+d.p)+.08*cos(a))*d.weight
  pixel(d,(d.x+5*cos(a))/1440,y/810,l.size*s,l.rgb,gain*.92)
end


local function tagged(tr)
  local _,id=r.GetSetMediaTrackInfo_String(tr,trackKey,'',false)
  return id~='' and id==r.GetTrackGUID(tr)
end
local function mine(it,id)
  if r.CountTakes(it)~=0 then return false end
  local _,tag=r.GetSetMediaItemInfo_String(it,trackKey,'',false)
  local _,notes=r.GetSetMediaItemInfo_String(it,'P_NOTES','',false)
  return tag==id and notes==''
end
local function plain(tr)
  if r.TrackFX_GetCount(tr)>0 or r.TrackFX_GetRecCount(tr)>0 or r.CountTrackEnvelopes(tr)>0
    or r.GetMediaTrackInfo_Value(tr,'I_FOLDERDEPTH')~=0 then return false end
  for i=-1,1 do if r.GetTrackNumSends(tr,i)>0 then return false end end
  return true
end

-- A saved project can contain a stopped blanket. Only reclaim a complete,
-- unmodified set of tagged, silent pixels on its original track.
local function recover()
  for i=r.CountTracks(project)-1,0,-1 do
    local tr=r.GetTrack(project,i)
    if tagged(tr) and plain(tr) then
      local id=r.GetTrackGUID(tr)
      local safe=r.CountTrackMediaItems(tr)>0
      for j=0,r.CountTrackMediaItems(tr)-1 do
        if not mine(r.GetTrackMediaItem(tr,j),id) then safe=false;break end
      end
      if safe then r.DeleteTrack(tr) end
    end
  end
end
local function close()
  light(0)
  if get('owner')==token then r.DeleteExtState(namespace,'owner',false) end
  if get('want')==token then r.DeleteExtState(namespace,'want',false) end
  daylight()
  if not before or not r.ValidatePtr(project,'ReaProject*') then return end
  batch(function()
    if valid(track) and r.GetTrackGUID(track)==guid and tagged(track) then
      for i=r.CountTrackMediaItems(track)-1,0,-1 do
        local it=r.GetTrackMediaItem(track,i)
        if owned[it] and mine(it,guid) then r.DeleteTrackMediaItem(track,it) end
      end
      if r.CountTrackMediaItems(track)==0 and plain(track) then
        r.DeleteTrack(track)
      else
        -- Preserve any content placed on the temporary track by the user.
        r.GetSetMediaTrackInfo_String(track,trackKey,'',true)
        r.SetMediaTrackInfo_Value(track,'I_HEIGHTOVERRIDE',0)
        r.SetMediaTrackInfo_Value(track,'B_SHOWINMIXER',1)
      end
    end
    if grid and (not current() or r.GetToggleCommandState(gridAction)==0) then
      r.Main_OnCommandEx(gridAction,0,project)
    end
    local a=oldStart
    local pos=focusTime()
    if abs(pos-oldPos)>.001 then a=max(0,pos-(oldEnd-oldStart)*.5) end
    r.GetSet_ArrangeView2(project,true,0,0,a,a+(oldEnd-oldStart))
  end)
  -- The TCP positions are current only after releasing PreventUIRefresh.
  r.TrackList_AdjustWindows(false)
  if current() and valid(anchor) then
    local dy=r.GetMediaTrackInfo_Value(anchor,'I_TCPY')-oldY
    if abs(dy)>4 then r.CSurf_OnScroll(0,round(dy/8)) end
  end
  r.UpdateArrange()
end

local function open()
  recover()
  oldStart,oldEnd=view()
  oldPos=focusTime()
  limit=r.GetProjectLength(project)
  for i=0,r.CountTracks(project)-1 do
    local tr=r.GetTrack(project,i)
    if r.GetMediaTrackInfo_Value(tr,'I_TCPH')>0 and r.GetMediaTrackInfo_Value(tr,'B_TCPPIN')==0 then
      anchor=tr;oldY=r.GetMediaTrackInfo_Value(tr,'I_TCPY');break
    end
  end
  local n=r.CountTracks(project)
  r.InsertTrackAtIndex(0,false)
  assert(r.CountTracks(project)==n+1,"Could not insert a Focus Blanket track")
  before=true
  track=assert(r.GetTrack(project,0))
  guid=r.GetTrackGUID(track)
  r.GetSetMediaTrackInfo_String(track,trackKey,guid,true)
  r.GetSetMediaTrackInfo_String(track,'P_NAME','U^.^U  Sea',true)
  r.SetMediaTrackInfo_Value(track,'B_SHOWINMIXER',0)
  r.SetMediaTrackInfo_Value(track,'B_MAINSEND',0)
  r.SetMediaTrackInfo_Value(track,'I_FREEMODE',1)
  r.SetMediaTrackInfo_Value(track,'I_HEIGHTOVERRIDE',6000)
  r.SetMediaTrackInfo_Value(track,'I_CUSTOMCOLOR',r.ColorToNative(39,44,47)|0x1000000)
  r.SetTrackSelected(track,false)
  r.TrackList_AdjustWindows(false)
  r.UpdateTimeline()
  r.CSurf_OnScroll(0,-100000)
  grid=r.GetToggleCommandState(gridAction)==1
  if grid then r.Main_OnCommandEx(gridAction,0,project) end
  local duration=limit>0 and min(180,limit) or 180
  local a=clamp(oldPos-duration/2,0,max(0,limit-duration))
  r.GetSet_ArrangeView2(project,true,0,0,a,a+duration)
  night()
  t0=r.time_precise()
  nextFrame,nextMeasure=t0,0
  create()
end
local function update()
  if get('want')~=token or not current() then return end
  if not before then
    if get('owner')~='' and r.time_precise()-requested<.75 then r.defer(update);return end
    put('owner',token)
    batch(open)
    light(1)
  end
  local now=r.time_precise()
  if now>=nextFrame then
    if not valid(track) or guid~=r.GetTrackGUID(track) or not tagged(track)
      or r.CountTrackMediaItems(track)~=#dots or metric('I_FREEMODE')~=1 then return end
    nextFrame=now+1/30-.005
    if geometry(now) then
      local scale=clamp((width*visible/(1440*810))^.5,.61,1.14)
      for _,d in ipairs(dots) do
        if not r.ValidatePtr2(project,d.it,'MediaItem*') or r.GetMediaItemTrack(d.it)~=track
          or r.CountTakes(d.it)>0 then return end
        draw(d,now-t0,scale)
      end
      r.UpdateArrange()
    end
  end
  r.defer(update)
end
if r.set_action_options then r.set_action_options(1) end
r.atexit(close)
put('want',token)
requested=r.time_precise()
r.defer(update)
