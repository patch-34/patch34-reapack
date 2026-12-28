-- @description Focus Blanket - Rain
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

-- Preserve the motion study's independent initial phases, periods and weights.
local rain={122,158,179}
local function create()
  addDot{x=0.0263158,phase=0.9373854,period=9.3027377,weight=0.8968095,size=16,drift=0}
  addDot{x=0.0789474,phase=0.7568209,period=12.3468102,weight=0.6959468,size=14,drift=4}
  addDot{x=0.1315789,phase=0.3214641,period=12.1239926,weight=0.7098278,size=18,drift=8}
  addDot{x=0.1842105,phase=0.0367191,period=7.9949040,weight=0.5767373,size=18,drift=12}
  addDot{x=0.2368421,phase=0.8665076,period=12.1333393,weight=0.7972223,size=18,drift=16}
  addDot{x=0.2894737,phase=0.8431983,period=7.8691394,weight=0.8886321,size=18,drift=20}
  addDot{x=0.3421053,phase=0.0962816,period=9.8709593,weight=0.9824480,size=16,drift=24}
  addDot{x=0.3947368,phase=0.7499679,period=7.9096977,weight=0.9949687,size=18,drift=28}
  addDot{x=0.4473684,phase=0.3474606,period=8.7174935,weight=0.9125474,size=18,drift=32}
  addDot{x=0.5000000,phase=0.3757890,period=12.0119160,weight=0.8636979,size=14,drift=36}
  addDot{x=0.5526316,phase=0.7020429,period=10.9016850,weight=0.6339352,size=14,drift=40}
  addDot{x=0.6052632,phase=0.2625521,period=9.3726807,weight=0.6802112,size=16,drift=44}
  addDot{x=0.6578947,phase=0.3701532,period=11.7158102,weight=0.7366717,size=16,drift=48}
  addDot{x=0.7105263,phase=0.5622101,period=9.1239329,weight=0.7438794,size=16,drift=52}
  addDot{x=0.7631579,phase=0.3530021,period=8.8054796,weight=0.5557795,size=16,drift=56}
  addDot{x=0.8157895,phase=0.2326924,period=9.4323772,weight=0.9075255,size=14,drift=60}
  addDot{x=0.8684211,phase=0.6761076,period=8.6857531,weight=0.7526108,size=16,drift=64}
  addDot{x=0.9210526,phase=0.6696469,period=7.9984455,weight=0.7590398,size=16,drift=68}
  addDot{x=0.9736842,phase=0.5859705,period=10.3229276,weight=0.8213636,size=16,drift=72}
end
local function draw(d,t,s)
  local cycle=d.phase+t/d.period
  local u=cycle%1
  local fade=smooth(u/.18)*smooth((1-u)/.24)
  local x=d.x+(22/1440)*sin(d.drift+floor(cycle)*1.9)
  pixel(d,x,(78+726*u)/810,d.size*s,rain,d.weight*fade*.68*.92)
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
  r.GetSetMediaTrackInfo_String(track,'P_NAME','U^.^U  Rain',true)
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
