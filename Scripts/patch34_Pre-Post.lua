-- @description patch34 Pre/Post - Waveform and loudness comparison
-- @version 0.7.2
-- @author patch34
-- @link Website https://github.com/patch-34/pre-post
-- @screenshot Pre/Post docked in REAPER https://raw.githubusercontent.com/patch-34/pre-post/8c0aefc19bdb79ecd088efb455b0fea83ff1e1aa/docs/pre-post.png
-- @changelog First release as patch34 Pre/Post. Retains Loop Scope 0.7 settings.
-- @about
--   Compare waveforms, sample peaks and LUFS in one dockable REAPER 7 window.
--
--   Run patch34 Pre/Post from the Main action list. Choose a track or enable
--   Follow selection. Select the full FX chain or a single serial effect.
--   In Overlay, violet shows the input and green shows the output.
--
--   Compare passes captures the first complete loop as a reference.
--   Enable repeat, use normal playback speed and set a 0.05 to 30 second loop.
--
--   Pre/Post installs its pass-through JSFX automatically. Close the window
--   or use Clear selection before saving to keep temporary meters out of the project.

-- Keep the embedded JSFX title out of the ReaPack metadata header.
local source="desc"..[==[:patch34 Pre/Post Tap (P34)
// Private analysis insert for the Lua window. Both audio pins pass untouched.
slider1:0<0,2,1{Input,Output,Master}>-Side
slider2:0<0,16777215,1>-Session
in_pin:Left
in_pin:Right
out_pin:Left
out_pin:Right
options:no_meter
options:maxmem=2097152
options:gmem=P34PrePostWindow07

@init
ext_noinit=1;
ext_nodenorm=1;
bank=131072;
delaybase=0;
// Stereo K weighting. Bilinear coefficients are rebuilt at the host rate.
function setupK(sr) local(k,k2,q,n,v,vb) (
  k=tan($pi*1681.974450955533/sr); k2=k*k;
  q=k/0.7071752369554196; n=1/(1+q+k2);
  v=10^(3.999843853973347/20); vb=v^0.4996667741545416;
  kb0=(v+vb*q+k2)*n; kb1=2*(k2-v)*n; kb2=(v-vb*q+k2)*n;
  ka1=2*(k2-1)*n; ka2=(1-q+k2)*n;
  k=tan($pi*38.13547087602444/sr); k2=k*k;
  q=k/0.5003270373238773; n=1/(1+q+k2);
  ha1=2*(k2-1)*n; ha2=(1-q+k2)*n;
  hop=max(1,floor(sr*0.1+0.5));
);
function clearK() instance(a,b,c,d) (a=b=c=d=0;);
function weight(x) instance(a,b,c,d) local(y,z) (
  y=kb0*x+a; a=kb1*x-ka1*y+b; b=kb2*x-ka2*y;
  z=y+c; c=d-2*y-ha1*z; d=y-ha2*z;
  z*z;
);
function lu(e) (e>0.000000000000001 ? -0.691+10*log10(e) : -200;);
// A 30-hop ring for M/S plus a cumulative power histogram. A Fenwick
// tree keeps gated I bounded in cost, even on very long recordings.
// Gate lookup resolution 0.001 LU. Energy itself is never quantized.
function resetLU(base)
  instance(mem,gen,chunk,frames,hops,ix,allE,allN,m,s,i,mm,sm)
(
  mem=base; gen+=1;
  chunk=frames=hops=ix=allE=allN=0;
  m=s=i=mm=sm=-200;
  this.left.clearK(); this.right.clearK();
);
function integrate(e) instance(mem,gen,allE,allN,i)
  local(j,p,gate,belowE,belowN) (
  allE+=e; allN+=1;
  j=max(1,min(131072,floor((lu(e)+70)*1000)+1));
  while(j<=131072) (
    p=mem+32+j*3;
    p[0]!=gen ? (p[0]=gen; p[1]=p[2]=0;);
    p[1]+=e; p[2]+=1;
    j+=j&(-j);
  );
  gate=lu(allE/allN)-10;
  j=min(131071,max(0,floor((gate+70)*1000+0.5)));
  belowE=belowN=0;
  while(j>0) (
    p=mem+32+j*3;
    p[0]==gen ? (belowE+=p[1]; belowN+=p[2];);
    j-=j&(-j);
  );
  i=lu((allE-belowE)/max(1,allN-belowN));
);
function pushLU(x1,x2)
  instance(mem,chunk,frames,hops,ix,m,s,mm,sm)
  local(e,j) (
  chunk+=this.left.weight(x1)+this.right.weight(x2);
  (frames+=1)>=hop ? (
    mem[ix]=chunk/hop; ix=(ix+1)%30;
    frames=chunk=0; hops+=1;
    hops>=4 ? (
      j=ix+26; e=0;
      loop(4,e+=mem[j%30];j+=1;);
      e*=0.25; m=lu(e); mm=max(mm,m);
      m > -70 ? this.integrate(e);
    );
    hops>=30 ? (
      j=0; e=0;
      loop(30,e+=mem[j];j+=1;);
      s=lu(e/30); sm=max(sm,s);
    );
  );
);
function newMeters() (
  ina.resetLU(3*bank);
  outb.resetLU(7*bank);
);

// Preserve independent extrema for both channels, even in combined view.
// 2M: aligned live input/output. 3M: rotating pass banks. 4M: master.
function zeroLR() instance(lmax,lmin,rmax,rmin) (
  lmax=lmin=rmax=rmin=0;
);
function observeLR(a,b) instance(lmax,lmin,rmax,rmin) (
  lmax=max(lmax,a);lmin=min(lmin,a);
  rmax=max(rmax,b);rmin=min(rmin,b);
);
function writeLR(i) instance(lmax,lmin,rmax,rmin) (
  gmem[i]=lmax;gmem[i+1]=lmin;gmem[i+2]=rmax;gmem[i+3]=rmin;
);
function forget() (
  locked=complete=donecount=validrun=mismatch=oversize=0;
  refbuf=0; prevbuf=bank; workbuf=2*bank;
  carrying=written=runlen=total=peakval=0;
  waiting=0;
  epoch+=1;
);
function start_run(t) (
  outb.resetLU(7*bank);
  lap+=1; origin=t;
  carrying=written=runlen=total=peakval=0;
  validrun=!locked || abs(origin-anchor)<=2;
  mismatch=locked && !validrun;
  oversize=0;
  topval=botval=0; post.zeroLR();
);
function commit_bin() local(ix)(
  ix=2000000+8*(counter%65536);
  pre.zeroLR();pre.writeLR(ix);post.writeLR(ix+4);
  ix=100000+6*(counter%65536);
  gmem[ix]=gmem[ix+1]=gmem[ix+4]=gmem[ix+5]=0;
  gmem[ix+2]=topval; gmem[ix+3]=botval; counter+=1;
  validrun && written<65536 ? (
    post.writeLR(3000000+2*workbuf+written*4);
    ix=600000+workbuf+written*2;
    gmem[ix]=topval;
    gmem[ix+1]=botval;
    written+=1;
  );
  topval=botval=carrying=0; post.zeroLR();
);
function wrap_run(t) local(swapbuf) (
  carrying>0 ? commit_bin();
  abs(t-origin)<=2 && runlen>=srate*.05 && runlen<=srate*30+2 ? (
    !locked ? (
      anchor=origin; duration=runlen; bins=written;
      refM=outb.mm; refS=outb.sm; refI=outb.i;
      refpower=total/runlen; refpk=peakval;
      swapbuf=refbuf; refbuf=workbuf; workbuf=swapbuf;
      locked=1; waiting=0; epoch+=1;
    ) : validrun && abs(runlen-duration)<=2 ? (
      // Accommodate a one-sample host rounding difference at the end.
      written<bins ? (post.zeroLR();post.writeLR(3000000+2*workbuf+written*4);gmem[600000+workbuf+2*written]=0; gmem[600001+workbuf+2*written]=0;);
      prevM=outb.mm; prevS=outb.sm; prevI=outb.i;
      prevpower=total/runlen; prevpk=peakval;
      swapbuf=prevbuf; prevbuf=workbuf; workbuf=swapbuf;
      complete=1; donecount+=1;
    );
  ) : !locked ? waiting=1;
);
forget();

// Shared memory: controller 0..9, published frame 10..59, input 100..,
// aligned live extrema 100000..493215, rotating pass banks 600000..993215.
function resetlive() (
  newMeters();
  counter=carrying=atop=abot=topval=botval=sumA=sumB=0;
  dw=buffered=0; epoch+=1; pre.zeroLR();post.zeroLR();
);
function livebin() local(j) (
  j=2000000+8*(counter%65536);
  pre.writeLR(j);post.writeLR(j+4);pre.zeroLR();post.zeroLR();
  j=100000+6*(counter%65536);
  gmem[j]=atop; gmem[j+1]=abot; gmem[j+2]=topval; gmem[j+3]=botval;
  gmem[j+4]=sumA; gmem[j+5]=sumB;
  counter+=1; carrying=atop=abot=topval=botval=sumA=sumB=0;
  // Keep the most recent loudness readings for alignment with anticipative FX.
  counter%20==0 ? (
    j=1300000+8*((counter/20)%512);
    gmem[j]=ina.m; gmem[j+1]=ina.s; gmem[j+2]=ina.i;
    gmem[j+3]=outb.m; gmem[j+4]=outb.s; gmem[j+5]=outb.i;
    gmem[j+6]=counter;gmem[j+7]=epoch;
  );
);
function publish() (
  gmem[10]=0;
  gmem[11]=epoch; gmem[12]=rate; gmem[13]=stride;
  gmem[14]=counter; gmem[15]=linked; gmem[16]=delayN; gmem[17]=issue;
  gmem[18]=mode; gmem[19]=running;
  gmem[20]=ina.m; gmem[21]=ina.s; gmem[22]=ina.i;
  gmem[23]=outb.m; gmem[24]=outb.s; gmem[25]=outb.i;
  gmem[26]=locked; gmem[27]=complete; gmem[28]=donecount;
  gmem[29]=validrun; gmem[30]=mismatch; gmem[31]=oversize;
  gmem[32]=duration; gmem[33]=bins; gmem[34]=written;
  gmem[35]=refbuf; gmem[36]=prevbuf; gmem[37]=workbuf;
  gmem[38]=refM; gmem[39]=refS; gmem[40]=refI;
  gmem[41]=prevM; gmem[42]=prevS; gmem[43]=prevI;
  gmem[44]=refpower; gmem[45]=prevpower; gmem[46]=refpk; gmem[47]=prevpk;
  gmem[48]=lap; gmem[49]=clearseen;
  playing ? gmem[53]=play_position+(samplesblock-carrying)/rate;
  gmem[50]+=1;
  gmem[10]=session;
);
@block
idx=get_host_placement(chain,flags);
session=floor(slider2+0.5);
active=session>0 && session==gmem[0] && idx==gmem[1] && !(flags&15);
playing=play_state==1 || play_state==5;
isout=slider1>0.5;
// The independent master uses its own timestamps and ring. A master tap
// always observes only the real sum after the last master insert.
mastertap=slider1>1.5;
active=active && !mastertap;
mix=mastertap && idx==-1 && !(flags&15) && session>0 && session==gmem[51];
mix ? (
  !wasmix || mrate!=srate || mkey!=session || mreset!=gmem[52] || (playing && !mprev) ? (
    mrate=srate; mkey=session; mreset=gmem[52]; mstride=max(1,floor(srate/2000+0.5));
    setupK(mrate); outb.resetLU(7*bank);
    mcount=mcarry=mhi=mlo=0; mepoch+=1;bus.zeroLR();
  );
  mprev=playing;
);
wasmix=mix;
p=100;
remaining=samplesblock;
active && !isout && playing && samplesblock<=32768 ? (
  gmem[60]+=1; gmem[61]=session; gmem[62]=chain; gmem[63]=play_position;
  gmem[64]=samplesblock; gmem[65]=srate;
);
active && isout ? (
  mode=gmem[3];
  pos=floor(play_position*srate+0.5);
  rate!=srate || mode!=oldmode || gmem[2]!=clearseen || oldsession!=session ? (
    rate=srate; stride=max(1,floor(rate/2000+0.5));
    setupK(rate); forget(); resetlive();
    oldsession=session; oldmode=mode; clearseen=gmem[2];
    promoted=gmem[4]; running=linked=delayN=issue=0;
  );
  mode==1 ? (
    promoted!=gmem[4] ? (
      promoted=gmem[4];
      locked && complete ? (
        tmpbuf=refbuf; refbuf=prevbuf; prevbuf=tmpbuf;
        refM=prevM; refS=prevS; refI=prevI;
        refpower=prevpower; refpk=prevpk; complete=donecount=0;
        epoch+=1;
      );
    );
    playing ? (
      // A repeat can fall inside a block. Track its sample offset instead
      // of treating the first block after the jump as the loop start.
      lo=floor(gmem[7]*rate+0.5); hi=floor(gmem[8]*rate+0.5);
      cycling=gmem[9] && hi-lo>=rate*.05;
      !running || lo!=oldlo || hi!=oldhi || cycling!=oldcycling ? (
        locked && (abs(lo-anchor)>2 || abs(hi-lo-duration)>2) ? forget();
        start_run(pos); counter=0; epoch+=1;
        oldlo=lo; oldhi=hi; oldcycling=cycling;
      ) : abs(pos-expected)>2 ? (
        start_run(pos);
      );
      wrapin=cycling && pos<hi ? hi-pos : -1;
      expected=pos+samplesblock;
      cycling && pos<hi && expected>=hi ? expected=lo+(expected-hi)%(hi-lo);
      !locked && runlen>rate*30 ? oversize=1;
      locked && runlen>duration+2 ? mismatch=1;
    );
  ) : playing ? (
    seq=gmem[60]; ok=0; issue=1;
    seq!=lastseq && session==gmem[61] && gmem[62]<chain ? (
      issue=2;
      samplesblock==gmem[64] && rate==gmem[65] && samplesblock<=32768 ? (
        lag=floor((gmem[63]-play_position)*rate+0.5);
        lag<0 && linked && running ? lag=delayN;
        issue=3;
        lag>=0 && lag<131072 ? (
          ok=1; issue=0;
          !linked || lag!=delayN || !running ? resetlive();
          delayN=lag;
        );
      );
    );
    lastseq=seq;
    !ok && linked ? resetlive();
    linked=ok;
  );
  wasrunning=running; running=playing;
  !playing && (wasrunning || gmem[10]!=session || gmem[49]!=clearseen || mode!=gmem[18]) ? publish();
) : running=0;
@sample
mix && playing ? (
  outb.pushLU(spl0,spl1);
  bus.observeLR(spl0,spl1);
  mhi=max(mhi,max(spl0,spl1)); mlo=min(mlo,min(spl0,spl1));
  (mcarry+=1)>=mstride ? (
    bus.writeLR(4000000+4*(mcount%65536));bus.zeroLR();
    mj=1100000+2*(mcount%65536);
    gmem[mj]=mhi; gmem[mj+1]=mlo;
    mcount+=1; mcarry=mhi=mlo=0;
    mcount%20==0 ? (
      mj=1310000+3*((mcount/20)%512);
      gmem[mj]=outb.m;gmem[mj+1]=mcount;gmem[mj+2]=mepoch;
    );
  );
  (remaining-=1)==0 ? (
    gmem[1000000]=0; gmem[1000001]=mepoch; gmem[1000002]=mcount;
    gmem[1000003]=mstride/mrate; gmem[1000004]=outb.m; gmem[1000005]=outb.s;
    gmem[1000006]=outb.i; gmem[1000007]=mreset; gmem[1000009]=play_position+(samplesblock-mcarry)/mrate; gmem[1000008]+=1;
    gmem[1000000]=session;
  );
);
active && playing ? (
  !isout ? (
    samplesblock<=32768 ? (gmem[p]=spl0; gmem[p+1]=spl1; p+=2;);
  ) : (
    mode==1 ? (
      post.observeLR(spl0,spl1);
      outb.pushLU(spl0,spl1);
      topval=max(topval,max(spl0,spl1)); botval=min(botval,min(spl0,spl1));
      total+=0.5*(spl0*spl0+spl1*spl1); peakval=max(peakval,max(topval,-botval));
      runlen+=1; (carrying+=1)>=stride ? commit_bin();
      (wrapin-=1)==0 ? (
        wrap_run(lo); start_run(lo);
        wrapin=hi-lo;
      );
    ) : linked ? (
      wr=delaybase+2*dw;
      wr[0]=gmem[p]; wr[1]=gmem[p+1]; p+=2;
      rd=delaybase+2*((dw-delayN+131072)&131071);
      dw=(dw+1)&131071; buffered=min(131072,buffered+1);
      buffered>delayN ? (
        aL=rd[0]; aR=rd[1]; ina.pushLU(aL,aR); outb.pushLU(spl0,spl1);
        pre.observeLR(aL,aR);post.observeLR(spl0,spl1);
        atop=max(atop,max(aL,aR)); abot=min(abot,min(aL,aR));
        topval=max(topval,max(spl0,spl1)); botval=min(botval,min(spl0,spl1));
        sumA+=aL*aL+aR*aR; sumB+=spl0*spl0+spl1*spl1;
        (carrying+=1)>=stride ? livebin();
      );
    );
    (remaining-=1)==0 ? publish();
  );
);
]==]
local r,g=reaper,gfx
local rd,wr=r.gmem_read,r.gmem_write
local fmt,min,max,floor,abs=string.format,math.min,math.max,math.floor,math.abs
local function clamp(v,a,b) return min(max(a,v),b) end
local function db(x) return 20*math.log(max(1e-12,x),10) end
local function project() return r.EnumProjects(-1,"") end
local function trAt(p,i) return i<0 and r.GetMasterTrack(p) or r.GetTrack(p,i) end
local name="patch34 Pre/Post"
local space="P34PrePostWindow07"
-- Share the preference keys and single-instance guard with Loop Scope 0.7.x.
local config="P34.LoopScope.07"
local mac=r.GetOS():match("OSX") or r.GetOS():match("macOS")
local function saved(k,def) return tonumber(r.GetExtState(config,k)) or def end
local function save(k,v) r.SetExtState(config,k,tostring(v),true) end
local proj,active,rows,scroll=project(),nil,{},0
local frame,mode,hold,split,match={},0,false,saved("split",1)==1,false
local master,showMaster,details,mf=nil,false,false,{}
local stale,seenChange,lastProject={},nil,nil
local zoom,pan,boost=1,0,0
local spans={0.1,0.5,1,3,5,10,15,30}
local span=clamp(floor(saved("span",5)),1,#spans)
local notice,untilwhen="",0
local function alert(msg) notice=msg; untilwhen=r.time_precise()+5 end
local function newFrame() frame={}; hold=false; zoom=1;pan=0 end
local function loopBounds()
  local a,b=r.GetSet_LoopTimeRange(false,true,0,0,false)
  wr(7,a); wr(8,b); wr(9,r.GetSetRepeat(-1)==1 and 1 or 0)
end
local function restart()
  if mode==1 then loopBounds() end
  newFrame(); mf={};wr(52,rd(52)+1); wr(3,mode); wr(2,rd(2)+1)
end
local fileID="P34_Pre_Post_Tap_0_7_2"
local tapPath="Patch34/"..fileID..".jsfx"
local function install()
  local root=r.GetResourcePath().."/Effects/"
  r.RecursiveCreateDirectory(root.."Patch34",0)
  local path=root..tapPath
  local f=io.open(path,"rb")
  if f then
    local ok=f:read("*a")==source; f:close()
    if not ok then error("A different file already exists at "..path..". Move it aside before installing.",0) end
    return
  end
  local out,err=io.open(path,"wb")
  if not out then error(err,0) end
  local ok=out:write(source)
  if not out:close() or not ok then error("Cannot write "..path,0) end
end
local function get(t,i,k)
  local ok,s=r.TrackFX_GetNamedConfigParm(t,i,k)
  if ok then return s end
  return nil
end
local function ourTap(t,i)
  return i>=0 and (get(t,i,"fx_ident") or ""):gsub("\\","/"):lower():sub(-#tapPath)==tapPath:lower()
end
local function indexOf(t,id)
  if not id then return end
  for i=0,r.TrackFX_GetCount(t)-1 do
    if r.TrackFX_GetFXGUID(t,i)==id then return i end
  end
end
local function validProject(p) return p and r.ValidatePtr(p,"ReaProject*") end
local function valid(a)
  return a and validProject(a.p) and r.ValidatePtr2(a.p,a.t,"MediaTrack*") and r.GetTrackGUID(a.t)==a.guid
end
local function mutate(p,desc,fn)
  r.Undo_BeginBlock2(p); r.PreventUIRefresh(1)
  local ok,err=pcall(fn)
  r.PreventUIRefresh(-1); r.Undo_EndBlock2(p,desc,2)
  if not ok then error(err,0) end
end
-- Never match by name alone. Only GUIDs inserted by this run are removable.
local function removeOwn(a)
  if not a or not validProject(a.p) or not next(a.owned) then return end
  local function sweep(t)
    for i=r.TrackFX_GetCount(t)-1,0,-1 do
      local id=r.TrackFX_GetFXGUID(t,i)
      if a.owned[id] and ourTap(t,i) then
        if r.TrackFX_Delete(t,i) then a.owned[id]=nil end
      end
    end
  end
  if valid(a) then sweep(a.t) end
  if next(a.owned) then
    for i=-1,r.CountTracks(a.p)-1 do
      sweep(trAt(a.p,i)); if not next(a.owned) then break end
    end
  end
end
local function stopMix()
  wr(51,0); mf={}
  if master then removeOwn(master);master=nil end
end
local function clear()
  wr(0,0);wr(51,0);newFrame();mf={};match=false;boost=0
  if validProject(proj) and (active or master) then
    mutate(proj,"patch34 Pre/Post - clear selection",function() removeOwn(active);stopMix() end)
  end
  master=nil;active=nil;seenChange=nil;untilwhen=0
end

local names={"patch34 Pre/Post  /  IN","patch34 Pre/Post  /  OUT","patch34 Pre/Post  /  MASTER"}
local legacyNames={"P34 Scope  /  IN","P34 Scope  /  OUT","P34 Scope  /  MASTER"}
local function isMeter(t,i)
  local path=(get(t,i,"fx_ident") or ""):lower():gsub("\\","/")
  if path:sub(-#tapPath)==tapPath:lower() then return names end
  if path:match("patch34/p34_loop_scope_tap_0_[4567]_0%.jsfx$") then return legacyNames end
end
local function addTap(a,side,at)
  local t=a.t
  local i=r.TrackFX_AddByName(t,"JS: "..tapPath,false,-1000-at)
  if i<0 then error("Could not load "..tapPath..". Refresh the FX browser.",0) end
  local id=r.TrackFX_GetFXGUID(t,i)
  if not ourTap(t,i) then r.TrackFX_Delete(t,i); error("Unexpected JSFX. No monitoring started.",0) end
  a.owned[id]=true
  if i~=at then error("Could not insert the meter at the requested position.",0) end
  r.TrackFX_SetParam(t,i,0,side)
  r.TrackFX_SetParam(t,i,1,a.key)
  r.TrackFX_SetNamedConfigParm(t,i,"renamed_name",names[side+1])
  if r.TrackFX_GetFloatingWindow(t,i) then r.TrackFX_Show(t,i,2) end
  if r.TrackFX_GetParam(t,i,0)~=side or abs(r.TrackFX_GetParam(t,i,1)-a.key)>.25 then
    error("Could not set meter parameters.",0)
  end
  return id
end
local function object(row)
  return {p=proj,t=row.t,guid=row.guid,idx=row.idx,row=row,key=math.random(1000,16000000),owned={}}
end
local function parallel(t,i)
  return i>=0 and i<r.TrackFX_GetCount(t) and (tonumber(get(t,i,"parallel")) or 0)~=0
end
local function uniqueName(t,i)
  local _,s=r.TrackFX_GetFXName(t,i)
  return s:gsub("^%w+: ",""):gsub(" %(Cockos%)$","")
end
local function fxlist(t)
  local list={}
  for i=0,r.TrackFX_GetCount(t)-1 do
    if not isMeter(t,i) then
      list[#list+1]={id=r.TrackFX_GetFXGUID(t,i),i=i,label=fmt("%02d   %s",#list+1,uniqueName(t,i)),
        blocked=parallel(t,i) or parallel(t,i+1)}
    end
  end
  return list
end
local function findSaved()
  stale={}
  for _,row in ipairs(rows) do
    local t=row.t
    for i=0,r.TrackFX_GetCount(t)-1 do
      local id=r.TrackFX_GetFXGUID(t,i)
      if not (active and active.owned[id] or master and master.owned[id]) then
        local _,s=r.TrackFX_GetFXName(t,i)
        local labels=(s:find("patch34 Pre/Post",1,true) or s:find("P34 Scope",1,true)) and isMeter(t,i)
        if labels then
          local role=r.TrackFX_GetParam(t,i,0)
          if labels[role+1]==s and r.TrackFX_GetParam(t,i,1)>0 then
            stale[#stale+1]={t=t,id=id,label=s,key=r.TrackFX_GetParam(t,i,1),track=row.label}
          end
        end
      end
    end
  end
end
local function cleanSaved()
  findSaved()
  if #stale==0 then return end
  local report={}
  for _,item in ipairs(stale) do report[#report+1]=item.track.."    /    "..item.label end
  if r.MB("Remove the listed Pre/Post or legacy Loop Scope meters from this project? Close earlier versions first.\n\n"..table.concat(report,"\n"),name,4)~=6 or project()~=proj then return end
  mutate(proj,"patch34 Pre/Post - remove inactive meters",function()
    for _,s in ipairs(stale) do
      if r.ValidatePtr2(proj,s.t,"MediaTrack*") then
        local i=indexOf(s.t,s.id)
        if i and isMeter(s.t,i) and select(2,r.TrackFX_GetFXName(s.t,i))==s.label
            and r.TrackFX_GetParam(s.t,i,1)==s.key then r.TrackFX_Delete(s.t,i) end
      end
    end
  end)
  seenChange=nil;findSaved()
end
local function maybeSaved(t)
  for _,s in ipairs(stale) do if s.t==t then return true end end
end
local function mixOn()
  if not active or active.idx<0 or master then return end
  local a=object(rows[1])
  if maybeSaved(a.t) then showMaster=false;return alert("Remove inactive meters on Master first.") end
  local ok,err=pcall(function()
    mutate(proj,"patch34 Pre/Post - monitor master output",function()
      a.last=addTap(a,2,r.TrackFX_GetCount(a.t))
    end)
  end)
  if not ok then removeOwn(a);showMaster=false;return alert(tostring(err)) end
  master=a;mf={};wr(1000000,0);wr(52,rd(52)+1);wr(51,a.key)
end
local function toggleMix()
  if master then
    mutate(proj,"patch34 Pre/Post - stop master monitor",stopMix);showMaster=false
  else showMaster=true;mixOn() end
  seenChange=nil
end
local function attach(row,target,force)
  if not force and active and active.guid==row.guid and target==active.target then return end
  if not r.ValidatePtr2(proj,row.t,"MediaTrack*") or r.GetTrackGUID(row.t)~=row.guid then return end
  local t=row.t
  if maybeSaved(t) then return alert("This track has old meters. Choose Review saved FX from the menu.") end
  local ti=indexOf(t,target)
  if target and (not ti or parallel(t,ti) or parallel(t,ti+1)) or parallel(t,0) then
    return alert("Select a serial FX or the full chain. Parallel branches cannot be isolated.")
  end
  local a=object(row);a.target=target
  local ok,err=pcall(function()
    install()
    local sel=r.TrackFX_GetChainVisible(t)
    local selected=sel>=0 and r.TrackFX_GetFXGUID(t,sel)
    mutate(proj,"patch34 Pre/Post - monitor "..(target and "FX" or "chain"),function()
      wr(0,0);removeOwn(active);active=nil
      if row.idx<0 or not showMaster then stopMix() end
      local success,msg=pcall(function()
        local i=target and indexOf(t,target) or 0
        if target and (r.TrackFX_GetFXGUID(t,i)~=target or parallel(t,i) or parallel(t,i+1)) then
          error("FX routing changed. Select the target again.",0)
        end
        a.first=addTap(a,0,i)
        a.last=addTap(a,1,target and (i+2) or r.TrackFX_GetCount(t))
        local visible=indexOf(t,selected)
        if visible then r.TrackFX_SetNamedConfigParm(t,visible,"chain_sel",tostring(visible)) end
      end)
      if not success then removeOwn(a);stopMix();error(msg,0) end
    end)
  end)
  if not ok then if not active then newFrame() end; r.MB(tostring(err),name,0);return end
  active=a;match=false;boost=0;untilwhen=0;seenChange=nil
  wr(10,0);wr(1,a.idx);restart();wr(0,a.key)
  if showMaster and row.idx>=0 then mixOn() end
end
local function bypassed(t,i)
  return not r.TrackFX_GetEnabled(t,i) or r.TrackFX_GetOffline(t,i)
end
local function scan()
  local p=project()
  if p~=proj then clear();proj=p;scroll=0;showMaster=false;seenChange=nil end
  rows={}
  for i=-1,r.CountTracks(p)-1 do
    local t=trAt(p,i)
    local _,s=r.GetTrackName(t)
    local rgb=r.GetTrackColor(t)
    local c=0x516170
    if rgb~=0 then local x,y,z=r.ColorFromNative(rgb); c=x*65536+y*256+z end
    local row={t=t,idx=i,guid=r.GetTrackGUID(t),label=i<0 and "Master" or s,color=c}
    rows[#rows+1]=row
    if active and row.guid==active.guid then active.row=row end
  end
  local change=r.GetProjectStateChangeCount(p)
  if change~=seenChange then seenChange=change;findSaved() end
  local a=active
  if not a then return end
  if not valid(a) then clear();return end
  if a.idx~=a.row.idx then a.idx=a.row.idx; wr(1,a.idx);restart() end
  local t=a.t
  local n=r.TrackFX_GetCount(t)
  local i,j=indexOf(t,a.first),indexOf(t,a.last)
  local ti=indexOf(t,a.target)
  if not i or not j or i>=j or a.target and not ti then
    clear();return alert("Monitored FX or meter removed. Choose a track to reconnect.")
  end
  if parallel(t,i) or parallel(t,i+1) or parallel(t,j) or parallel(t,j+1)
      or ti and (parallel(t,ti) or parallel(t,ti+1)) then
    clear();return alert("Parallel routing changed. Check the FX chain before reconnecting.")
  end
  if i~=(ti and ti-1 or 0) or j~=(ti and ti+1 or n-1) then
    attach(a.row,a.target,true)
    if active==a then clear();alert("Chain changed. Select the track again.") end
    return
  end
  a.list=fxlist(t);a.count=#a.list;a.label="Full FX chain"
  for _,v in ipairs(a.list) do if v.id==a.target then a.label=v.label end end
  a.bypass=r.GetMediaTrackInfo_Value(t,"I_FXEN")==0 or bypassed(t,i) or bypassed(t,j)
  a.fxOff=ti and bypassed(t,ti)
  if master then
    local mt=master.t;local ix=valid(master) and indexOf(mt,master.last)
    if not ix or ix~=r.TrackFX_GetCount(mt)-1 or parallel(mt,ix) then
      mutate(proj,"patch34 Pre/Post - reset master tap",stopMix)
      if ix and showMaster then mixOn() else showMaster=false end
    else master.bypass=r.GetMediaTrackInfo_Value(mt,"I_FXEN")==0 or bypassed(mt,ix) end
  end
end
local function choose(open)
  if not valid(active) then return end
  local a,t=active,active.t
  local list=fxlist(t)
  local items,ids={},{}
  if not open then items[1]=(a.target and "" or "!").."Full FX chain";ids[1]=false end
  for _,v in ipairs(list) do
    local s=v.label:gsub("[|<>!#]"," "):gsub("&","&&")
    if not open then
      if a.target==v.id then s="!"..s end
      if v.blocked then s="#"..s.."  (parallel)" end
    end
    items[#items+1]=s;ids[#items]=v.id
  end
  local id
  if open and a.target then id=a.target
  elseif open and #items==1 then id=ids[1]
  else
    g.x,g.y=g.mouse_x,g.mouse_y
    local item=g.showmenu(table.concat(items,"|"))
    if item<=0 then return end
    id=ids[item]
  end
  if project()~=proj or not valid(a) then return end
  if open then
    local k=indexOf(t,id)
    if k then r.TrackFX_Show(t,k,3) end
  else attach(a.row,id or nil);scan() end
end
-- Selection is read-only. Stage changes briefly so a fast keyboard sweep
-- creates one set of taps at its destination, not a pair on every track.
local following=false
local followState={}
local remembered={}
local rememberedProject=proj
local function setFollow(on)
  following=on
  followState={nextPoll=0}
  untilwhen=0
end
local function chooseSelection(f)
  local n=r.CountSelectedTracks2(proj,true)
  local current,first,added,addedCount={},nil,nil,0
  local function add(t)
    if not t then return end
    current[t]=true
    first=first or t
    if not (f.previous and f.previous[t]) then
      added=t;addedCount=addedCount+1
    end
  end
  if n==1 then
    add(r.GetSelectedTrack2(proj,0,true))
  elseif n>1 then
    if n<=8 then
      for i=0,n-1 do add(r.GetSelectedTrack2(proj,i,true)) end
    else
      for i=-1,r.CountTracks(proj)-1 do
        local t=trAt(proj,i)
        if t and r.IsTrackSelected(t) then add(t) end
      end
    end
  end
  local touched=n>1 and r.GetLastTouchedTrack()
  local last=current[touched] and touched
  -- Prefer a newly added track. For a range use its last touched member,
  -- then keep the previous focus while it remains selected.
  local t=addedCount==1 and added
    or last and (last~=f.touched or addedCount>1) and last
    or current[f.focus] and f.focus or last or first
  f.previous,f.touched,f.focus=current,last,t
  return t
end
local function trackFollow(now)
  if rememberedProject~=proj then
    rememberedProject=proj;remembered={};followState={nextPoll=0}
  end
  if active and valid(active) then remembered[active.guid]=active.target end
  if not following or hold or project()~=proj then return end
  local f=followState
  if now<f.nextPoll then return end
  f.nextPoll=now+.035
  local t=chooseSelection(f)
  local key=t and r.GetTrackGUID(t) or false
  if key~=f.pending then
    f.pending=key
    f.due=now+(f.applied==nil and 0 or .12)
  end
  if f.applied==key or now<f.due then return end
  f.applied=key
  if not t then
    if active or master then clear() end
    return
  end
  scan()
  if not following or project()~=proj then return end
  local row
  for _,v in ipairs(rows) do if v.t==t and v.guid==key then row=v;break end end
  if not row then f.applied=nil;return end
  f.reveal=row.idx
  if active and active.guid==key then return end
  if maybeSaved(t) or parallel(t,0) then
    if active or master then clear() end
    f.blocked=maybeSaved(t) and "Check saved FX on this track" or "Check parallel FX routing"
    return alert(f.blocked)
  end
  local preferred=remembered[key]
  if preferred then
    local i=indexOf(t,preferred)
    if not i or parallel(t,i) or parallel(t,i+1) then preferred=nil end
  end
  f.blocked=nil
  attach(row,preferred)
  if not active or active.guid~=key then
    clear();setFollow(false);alert("Follow stopped. Could not connect to the selected track.")
  else
    scan()
  end
end
local function pairbuf()
  return {hi={},lo={},power={},count=0,{hi={},lo={}},{hi={},lo={}}}
end
local function readLR(buf,k,j)
  buf[1].hi[k],buf[1].lo[k],buf[2].hi[k],buf[2].lo[k]=rd(j),rd(j+1),rd(j+2),rd(j+3)
end
local function alloc(f)
  f.a,f.b,f.last=pairbuf(),pairbuf(),pairbuf()
  f.total=0; f.prev=-1; f.lap=-1
end
local function readPass(buf,base,n)
  for i=buf.count+1,n do
    readLR(buf,i,3000000+base*2+(i-1)*4)
    local j=600000+base+(i-1)*2
    buf.hi[i],buf.lo[i]=rd(j),rd(j+1)
  end
  buf.count=n
end
local function readData()
  local a=active
  if not a or hold or rd(10)~=a.key or rd(49)~=rd(2) or rd(18)~=mode then return end
  local seq=rd(50)
  if frame.seq==seq then return end
  local h={}
  for i=11,49 do h[i]=rd(i) end
  h[53]=rd(53)
  if rd(50)~=seq or rd(10)~=a.key or h[13]<1 then return end
  local f=frame
  if f.epoch~=h[11] or not f.a or f.total>h[14] then
    alloc(f); f.epoch=h[11]; zoom=1;pan=0
  end
  f.seq=seq; f.h=h; f.stamp=r.time_precise()
  f.compare=mode==1 and h[26]==1
  f.step=h[13]/h[12]
  if f.compare then
    f.n=math.max(1,h[33]); f.seconds=h[32]/h[12]
    f.pos=h[29]==1 and min(f.n,h[34]) or 0
    readPass(f.a,h[35],f.n)
    if f.prev~=h[28] then
      f.last.count=0
      if h[27]==1 then readPass(f.last,h[36],f.n) end
      f.prev=h[28]
    end
    if f.lap~=h[48] then f.b.count=0;f.lap=h[48] end
    readPass(f.b,h[37],f.pos)
  else
    local first=max(f.total,h[14]-65536)
    for i=first,h[14]-1 do
      local k=i%65536+1; local addr=100000+6*(k-1)
      f.a.hi[k],f.a.lo[k],f.b.hi[k],f.b.lo[k]=rd(addr),rd(addr+1),rd(addr+2),rd(addr+3)
      readLR(f.a,k,2000000+(k-1)*8);readLR(f.b,k,2000004+(k-1)*8)
      f.a.power[k],f.b.power[k]=rd(addr+4),rd(addr+5)
    end
    f.total=h[14]
  end
end
local function prepare(f)
  if not f.h then return end
  local h=f.h
  if not hold or not f.stop then
    f.stop=f.total;mf.stop=mf.total;mf.visible=mf.loud
    if mode==0 and master and not master.bypass and mf.time and f.total>0 and not active.bypass and
       abs(mf.stamp-f.stamp)<.3 then
      -- Anticipative track processing can deliver a future block before the
      -- master. End both graphs at the earlier project time, allowing wraps.
      local dt=h[53]-mf.time
      if r.GetSetRepeat(-1)==1 then
        local l,b=r.GetSet_LoopTimeRange(false,true,0,0,false)
        local duration=b-l
        if duration>.05 and abs(dt)>duration*.5 then dt=dt-duration*floor(dt/duration+.5) end
      end
      if abs(dt)<2 then
        f.stop=max(0,f.total-floor(max(0,dt)/f.step+.5))
        mf.stop=max(0,mf.total-floor(max(0,-dt)/mf.step+.5))
        if mf.stop<mf.total then
          local n=floor(mf.stop/20)
          local j=1310000+3*(n%512)
          if n>0 and rd(j+1)==n*20 and rd(j+2)==mf.epoch then mf.visible=rd(j) end
        end
      end
    end
  end
  if f.compare then
    f.la={h[38],h[39],h[40]};f.lb=h[27]==1 and {h[41],h[42],h[43]} or {}
    f.pa=h[46]; f.pb=h[27]==1 and h[47] or 0
    f.ea=h[44]; f.eb=h[27]==1 and h[45] or 0
  else
    f.n=clamp(floor(spans[span]/f.step+0.5),1,65536); f.seconds=spans[span]
    if not hold or not f.la then
      f.la={h[20],h[21],h[22]};f.lb={h[23],h[24],h[25]}
      if f.stop<f.total then
        local n=floor(f.stop/20)
        local j=1300000+8*(n%512)
        if n>0 and rd(j+6)==n*20 and rd(j+7)==f.epoch then
          f.la={rd(j),rd(j+1),rd(j+2)}; f.lb={rd(j+3),rd(j+4),rd(j+5)}
        elseif n==0 then f.la={};f.lb={} end
      end
    end
    if f.stats~=f.stop or f.statspan~=span or f.statsEpoch~=f.epoch then
      local pa,pb,ea,eb=0,0,0,0
      local x,y=f.a,f.b
      for j=max(f.stop-f.n,f.total-65536,0),f.stop-1 do
        local k=j%65536+1
        pa=max(pa,x.hi[k],-x.lo[k]);pb=max(pb,y.hi[k],-y.lo[k])
        ea=ea+x.power[k]; eb=eb+y.power[k]
      end
      f.pa,f.pb,f.ea,f.eb=pa,pb,ea,eb
      f.stats,f.statspan,f.statsEpoch=f.stop,span,f.epoch
    end
  end
  f.trim=match and min(f.ea,f.eb)>1e-12 and clamp(10*math.log(f.ea/f.eb,10),-24,24) or 0
end
local function extrema(f,i,j,ch)
  local ah,al,bh,bl=0,0,0,0
  local a,b,last=f.a,f.b,f.last
  if ch then a,b,last=a[ch],b[ch],last[ch] end
  if f.compare then
    for k=i+1,j do
      ah=max(ah,a.hi[k]);al=min(al,a.lo[k])
      local current=k<=f.pos
      local y=current and b or last
      if k<=(current and f.b.count or f.last.count) then bh=max(bh,y.hi[k]);bl=min(bl,y.lo[k]) end
    end
  else
    local first=f.stop-f.n
    for z=max(0,f.total-65536,first+i),first+j-1 do
      local k=z%65536+1
      ah=max(ah,a.hi[k]);al=min(al,a.lo[k]);bh=max(bh,b.hi[k]);bl=min(bl,b.lo[k])
    end
  end
  return ah,al,bh,bl
end

-- Master is an independent real-time history, never a third sample-aligned tap.
local function readMix()
  if not master or hold or rd(1000000)~=master.key or rd(1000007)~=rd(52) then return end
  local seq=rd(1000008)
  if mf.seq==seq then return end
  local epoch,n,step=rd(1000001),rd(1000002),rd(1000003)
  local loud,time=rd(1000004),rd(1000009)
  if step<=0 or seq~=rd(1000008) or rd(1000000)~=master.key then return end
  if mf.epoch~=epoch or mf.total>n then mf=pairbuf();mf.epoch=epoch;mf.total=0 end
  local m=mf
  for i=max(m.total,n-65536),n-1 do
    local j=i%65536
    readLR(m,j+1,4000000+4*j)
    m.hi[j+1]=rd(1100000+2*j);m.lo[j+1]=rd(1100001+2*j)
  end
  m.total=n;m.step=step;m.loud=loud;m.time=time;m.seq=seq;m.stamp=r.time_precise()
end
local bg,side,panel,field,grid=0x161c22,0x1b232b,0x242e37,0x0e151a,0x253039
local ink,dim,quiet,mint,lav,gold=0xeaf0f3,0xa5b6c3,0x70818f,0x62e5be,0xb8a4f2,0xffc07c
local W,H,U,mx,my,click,down,wheel,prevDown,drag,fonts,lastScan
local function rgb(c,a) g.set((c>>16)/255,((c>>8)&255)/255,(c&255)/255,a or 1) end
local function unit(x) return floor(x*U+.5) end
local function rect(x,y,w,h,c,alpha)
  rgb(c,alpha);g.rect(unit(x),unit(y),max(1,unit(x+w)-unit(x)),max(1,unit(y+h)-unit(y)),true)
end
local function txt(x,y,s,c,font,align)
  g.setfont(font or 1)
  local w,h=g.measurestr(s)
  g.x=unit(x)-floor(w*(align or 0));g.y=unit(y)-floor(h/2)
  rgb(c);g.drawstr(s)
end
local function fit(s,w,font)
  g.setfont(font or 1)
  if g.measurestr(s)<=unit(w) then return s end
  local n=utf8.len(s) or 0
  local lo,hi=0,n
  while lo<hi do
    local k=(lo+hi+1)//2
    if g.measurestr(s:sub(1,utf8.offset(s,k+1)-1).."...")<=unit(w) then lo=k else hi=k-1 end
  end
  return (lo>0 and s:sub(1,utf8.offset(s,lo+1)-1) or "").."..."
end
local function hit(x,y,w,h) return mx>=x and mx<x+w and my>=y and my<y+h end
local function button(x,y,w,s,on,enabled)
  local hover=enabled~=false and hit(x,y,w,28)
  rect(x,y,w,28,on and mint or hover and 0x3a4a55 or 0x2a3540)
  txt(x+w/2,y+14,s,enabled==false and quiet or on and field or ink,2,.5)
  return hover and click
end
local function line(x,y,w,c) rect(x,y,w,1,c or grid) end
local amber=0xf1be7a
local tip
local function help(x,y,w,s)
  if hit(x,y,w,28) then tip=s end
end
local function arrow(x,y)
  rgb(dim);g.triangle(unit(x-4),unit(y-2),unit(x+4),unit(y-2),unit(x),unit(y+2))
end
local compact=saved("hideList",0)==1
local stereoTrack=saved("stereoTrack",0)==1
local stereoBus=saved("stereoBus",1)==1
local rightClick,oldRight
local dockState=floor(saved("dock",0))&0xff01
local function flipDock()
  dockState=(floor(g.dock(-1))&0xff01)~1
  save("dock",dockState)
  g.dock(dockState)
  click=false
end
local function dockLabel() return dockState&1==1 and "Undock" or "Dock" end
local function isStereo()
  if active and active.idx<0 then return stereoBus end
  return stereoTrack
end
local function flipStereo()
  if active and active.idx<0 then stereoBus=not stereoBus else stereoTrack=not stereoTrack end
end
local function followToggle()
  setFollow(not following)
  if following then trackFollow(r.time_precise()) end
end
local function unselect()
  setFollow(false);clear();showMaster=false;scan()
end
local function review()
  cleanSaved();scan()
  if following and followState.blocked then setFollow(true) end
end
local function showList()
  compact=false
  if active then followState.reveal=active.idx end
end
local function sidebar(sw)
  local start=40
  local bottom=H>=163 and 38 or 4
  local reviewRow=#stale>0 and H>=211
  if reviewRow then bottom=bottom+32 end
  local limit=H-bottom
  local rh=H>=475 and 33 or H>=255 and 26 or 22
  local cnt=max(1,floor((limit-start)/rh)-1)
  rect(0,36,sw,H-36,side);rect(sw-1,36,1,H-36,0x33414b)
  if followState.reveal then
    local idx=followState.reveal
    followState.reveal=nil
    if idx>=0 then scroll=clamp(scroll,idx-cnt+1,idx) end
  end
  if wheel~=0 and hit(0,start,sw,limit-start) then scroll=scroll-(wheel>0 and 1 or -1)*3 end
  scroll=clamp(scroll,0,max(0,#rows-1-cnt))
  local picked=false
  for j=0,cnt do
    local row=rows[j==0 and 1 or 1+j+scroll]
    if row then
      local y=start+j*rh
      local sel=active and active.guid==row.guid
      local over=hit(0,y,sw,rh)
      if sel or over then rect(8,y,sw-16,rh-2,sel and 0x25443f or 0x27333d) end
      if sel then rect(8,y,3,rh-2,mint) end
      rect(12,y+rh/2-6,3,12,j==0 and amber or row.color)
      txt(22,y+rh/2,j==0 and "M" or fmt("%02d",row.idx+1),sel and mint or dim,4)
      txt(49,y+rh/2,fit(row.label,sw-61-(j==0 and master and sw>=157 and 39 or 0),sel and 2 or 1),sel and mint or ink,sel and 2 or 1)
      if j==0 and master and sw>=157 then txt(sw-14,y+rh/2,"LIVE",amber,4,1) end
      if over then
        picked=true; tip="Monitor "..row.label.."   /   Adds temporary input and output FX"
        if following and not sel then tip="Monitor "..row.label.." manually and turn off Follow selection." end
        if click and not sel then setFollow(false);attach(row);scan();lastScan=r.time_precise() end
      end
    end
  end
  if #rows-1>cnt then
    local q=cnt/(#rows-1);rect(sw-5,start+rh+scroll*rh*q,3,cnt*rh*q,quiet)
  end
  if reviewRow and button(8,H-68,sw-16,fmt("Review saved FX (%d)",#stale)) then review() end
  local blank=not picked and hit(0,start,sw,limit-start)
  if (bottom>=38 and button(8,H-34,sw-16,"Clear selection",false,active~=nil)) or (active and click and blank) then
    unselect()
  end
  if active and (blank or (bottom>=38 and hit(8,H-34,sw-16,28))) then tip="Remove temporary meters from the track and master." end
end
local function state()
  if not active and following then return followState.blocked or "Waiting for REAPER selection",dim end
  if not active then return "Monitoring off",dim end
  if active.bypass then return "FX chain or meter bypassed",gold end
  if hold then return following and "Frozen   /   Follow paused" or "Frozen   /   Display paused",gold end
  if (r.GetPlayState()&1)==0 then return "Stopped   /   Space to play",dim end
  if mode==1 then
    if rd(9)==0 or rd(8)<=rd(7) then return "Set a loop and enable repeat",gold end
    if rd(8)-rd(7)<.05 or rd(8)-rd(7)>30 then return "Set loop length to 0.05 - 30 seconds",gold end
  end
  local h=frame.h
  if not h or r.time_precise()-frame.stamp>1 then return "Waiting for audio",gold end
  if mode==1 then
    if h[30]==1 then return "Waiting for loop start",gold end
    if h[31]==1 then return "Loop exceeds 30 seconds",gold end
    if not frame.compare then return "Capturing the first full pass as A",mint end
    return fmt("A ready   /   %.2f s   /   Adjust FX for B",frame.seconds),mint
  end
  if h[15]==0 then return ({"Waiting for input","Check block size","Check latency"})[h[17]] or "Waiting",gold end
  if active.fxOff then return "Selected FX bypassed or offline",gold end
  if active.count==0 then return "No FX   /   Both signals should match",dim end
  return "Live",mint
end
local function num(v) return v and v>-199 and fmt("%.1f",v) or "--" end
local function pk(v) return v and v>1e-7 and fmt("%+.1f",db(v)) or "--" end
local function lab(first)
  if mode==1 then return first and "A  Reference" or "B  Output" end
  return first and "Before" or "After"
end
local function meters(x,y,w,f)
  local cmp=mode==1
  local a,b=f.la or {},f.lb or {}
  local ready=not cmp or f.compare
  local bd=not cmp or f.compare and f.h[27]==1
  local function val(arr,k,valid)
    if not valid then return "--" end
    if cmp and f.seconds and f.seconds<(k==2 and 3 or .4) then return k==2 and "Needs 3 s" or "Needs 400 ms" end
    return num(arr[k])
  end
  local k=cmp and 3 or 1
  local diff=bd and (a[k] or -200)>-199 and (b[k] or -200)>-199 and fmt("%+.1f",b[k]-a[k]) or "--"
  local eh=details and 106 or 70
  rect(x,y,w,eh,panel)
  local rgt=x+w
  local col=(w-104)/3
  local suffix=cmp and "I" or "M"
  for i=0,1 do
    local bx=x+14+i*col
    local color=i==0 and lav or mint
    local l=cmp and (i==0 and "A   Reference" or bd and fmt("B   Last full pass  #%d",f.h[28]) or "B   Waiting for full pass") or lab(i==0)
    txt(bx,y+18,l,color,2)
    local v=i==0 and a or b
    local loud=val(v,k,(i==0 and ready) or (i==1 and bd))
    local p=i==0 and f.pa or f.pb
    local value=fmt("%s dBFS    %s",pk(p),loud)
    if not loud:match("Needs") then value=value.." LUFS-"..suffix end
    txt(bx,y+44,fit(value,col-17,1),ink,1)
    rect(bx+col-14,y+12,1,43,0x3c4852)
  end
  txt(x+14+col*2,y+18,cmp and "B - A   /   Integrated" or "After - Before   /   400 ms",dim,4)
  txt(x+14+col*2,y+44,diff.." LU",ink,3)
  if button(rgt-92,y+18,80,details and "Less" or "Details",details) then details=not details end
  if details and eh==106 then
    line(x+12,y+64,w-24,0x3c4852)
    local function pair(q) return val(a,q,ready).." / "..val(b,q,bd) end
    local t=cmp and ("Max M   "..pair(1).."      Max S   "..pair(2).."      LUFS   /   Completed passes")
      or fmt("S   %s     I   %s    LUFS   /   Run %.1f s     /   PDC %d samples",pair(2),pair(3),f.step and (f.stop or f.total)*f.step or 0,f.h and f.h[16] or 0)
    txt(x+14,y+85,fit(t,w-25,1),dim,1)
  end
end
-- Pin columns to the captured audio, not the refresh time. A scroll only
-- translates complete columns. The partially visible ends use the exact
-- bounds so single-bin transients can't fall between the old and new view.
local colA,colB,ah,al,bh,bl={},{},{},{},{},{}
local function columns(n,base,p,z,width)
  local step=n/(z*width)
  local l=floor(p*n)
  local r=min(n,math.ceil((p+1/z)*n-1e-8))
  local start=floor((base+p*n)/step+.5)
  local i=l
  for u=0,width-1 do
    local nexti=u==width-1 and r or clamp(floor((start+u+1)*step+1e-7)-base,l,r)
    colA[u],colB[u]=min(i,r-1),min(r,max(i+1,nexti))
    i=nexti
  end
  return step>=1
end
-- A low-contrast full envelope always reaches the actual extremes.
-- Add a denser core only inside it. No markers on individual samples.
local function wave(x,y,k,hi,lo,gain,limit,color,alpha,soft)
  local up=min(limit,floor(hi[k]*gain+.5))
  local dn=min(limit,floor(-lo[k]*gain+.5))
  if up+dn==0 then return end
  if soft then
    rgb(color,.46*alpha)
    g.rect(x,y-up,1,up+dn+1)
    up=min(up,floor((hi[k-1]+2*hi[k]+hi[k+1])*.25*gain+.5))
    dn=min(dn,floor(-(lo[k-1]+2*lo[k]+lo[k+1])*.25*gain+.5))
    rgb(color,.54*alpha/(1-.46*alpha))
  else rgb(color,alpha) end
  g.rect(x,y-up,1,up+dn+1)
end
local function plot(x,y,w,h,f,small)
  rect(x,y,w,h,field)
  local can=active and not active.bypass and f.n and (f.total>0 or f.compare)
  local over=hit(x,y,w,h)
  if over and wheel~=0 and can then
    local u=(mx-x)/w;local old=zoom
    zoom=clamp(zoom*(wheel>0 and 1.5 or 1/1.5),1,max(1,f.n/60))
    pan=pan+u/old-u/zoom
  end
  if over and click then drag={mx,pan} end
  if not down then drag=nil end
  if drag then pan=drag[2]+(drag[1]-mx)/(w*zoom) end
  pan=clamp(pan,0,1-1/zoom)
  local stereo=isStereo()
  local channels=stereo and 2 or 1
  local divided=split and (mode==0 or f.compare)
  local lanes=channels*(divided and 2 or 1)
  local pitch=h/lanes
  local am=pitch*.445
  local sec=f.seconds or spans[span]
  local dur=sec/zoom
  local t0=sec*(pan-(f.compare and 0 or 1))
  local ideal=dur/clamp(w/84,2,14)
  local base=10^floor(math.log(ideal,10))
  local q=ideal/base
  local inc=base*(q<1.45 and 1 or q<3.35 and 2 or q<7.25 and 5 or 10)
  local function stamp(xx,t,align)
    if abs(t)<1e-8 then t=0 end
    local label=inc<.1 and fmt(inc<.001 and "%.2f ms" or "%.1f ms",t*1000) or fmt("%.2f s",t)
    txt(xx,y+h+11,label,dim,4,align)
  end
  for j=math.ceil(t0/inc-1e-8),floor((t0+dur)/inc+1e-8) do
    local dx=w*(j*inc-t0)/dur
    rect(x+dx,y,1,h,grid,.75)
    if not small and dx>67 and dx<w-67 then stamp(x+dx,j*inc,.5) end
  end
  if not small then stamp(x,t0,0);stamp(x+w,t0+dur,1) end
  for lane=1,lanes do
    local cy=y+pitch*(lane-.5)
    local d=am/2
    while d>7 do line(x,cy-d,w,0x1a262e);line(x,cy+d,w,0x1a262e);d=d/2 end
    line(x,cy,w,0x384855)
    if lane>1 then line(x,cy-pitch/2,w,lane==channels+1 and 0x45545e or 0x253039) end
  end
  local hint
  if not can then
    local headline=not active and (following and (followState.blocked or "Select a track in REAPER") or "Select a track") or active.bypass and "Track FX are bypassed" or "Start playback"
    local help=not active and (following and (followState.blocked and "Review saved FX or choose another track." or "Pre/Post follows your selection in the project.") or "Choose a track here or turn on Follow selection.") or
      mode==1 and "Enable repeat. The first complete output pass becomes A." or "Press Space to see both signals."
    if h>=14 then txt(x+w/2,y+h/2-(h>90 and 14 or 0),fit(headline,w-12,h>60 and 3 or 2),ink,h>60 and 3 or 2,.5) end
    if h>90 and w>335 then txt(x+w/2,y+h/2+14,fit(help,w-12,1),dim,1,.5) end
    if not active and h>133 and w>430 then txt(x+w/2,y+h/2+42,"Clear selection removes the temporary meters before saving.",dim,4,.5) end
    return
  end
  local gain=10^(boost/20)
  local out=gain*10^(f.trim/20)
  local bp=unit(w)
  local soft=columns(f.n,f.compare and 0 or f.stop-f.n,pan,zoom,bp)
  local xa=unit(x)
  local lim=max(1,unit(am));local ha,hb=lim*gain,lim*out
  local cursor=floor(g.mouse_x)-xa
  local channelUnder=clamp(floor((my-y)/pitch),0,lanes-1)%channels+1
  for ch=1,channels do
    local ya=unit(y+pitch*(ch-.5))
    local yb=divided and unit(y+pitch*(channels+ch-.5)) or ya
    for k=0,bp-1 do
      ah[k],al[k],bh[k],bl[k]=extrema(f,colA[k],colB[k],stereo and ch or nil)
    end
    for ix=0,bp-1 do
      local i=colA[ix]
      local hi,lo,bhi,blo=ah[ix],al[ix],bh[ix],bl[ix]
      local soften=soft and ix>0 and ix<bp-1
      wave(xa+ix,ya,ix,ah,al,ha,lim,lav,divided and .86 or .63,soften)
      wave(xa+ix,yb,ix,bh,bl,hb,lim,mint,f.compare and i>=f.pos and .37 or divided and .88 or .84,soften)
      if hi*ha>lim or -lo*ha>lim then rgb(gold);g.rect(xa+ix,ya-lim,1,unit(2)) end
      if bhi*hb>lim or -blo*hb>lim then rgb(gold);g.rect(xa+ix,yb+lim-1,1,unit(2)) end
      if ix==cursor and over and ch==channelUnder then
        local v,z=max(hi,-lo),max(bhi,-blo)
        local t=sec*(i/f.n-(f.compare and 0 or 1))
        hint=fmt("%s%.1f ms    %s  %s    %s  %s",stereo and (ch==1 and "L   " or "R   ") or "",t*1000,f.compare and "A" or mode==1 and "..." or "IN",pk(v),f.compare and "B" or "OUT",pk(z))
        if min(v,z)>1e-7 then hint=hint..fmt("    Peak diff  %+.1f dB",db(z/v)) end
      end
    end
  end
  if f.compare then
    local head=(f.pos/f.n-pan)*zoom
    if head>=0 and head<=1 then rect(x+w*head,y,1,h,gold) end
  end
  if over then rect(mx,y,1,h,ink,.48) end
  local function badge(xx,yy,str,col)
    g.setfont(4);local ww=g.measurestr(str)/U+12
    rect(xx,yy,ww,16,field,.91);txt(xx+6,yy+8,str,col,4)
    return ww
  end
  if pitch>=15 then
    for ch=1,channels do
      local yy=y+(ch-1)*pitch+min(4,max(0,(pitch-16)/2))
      local tag=stereo and (ch==1 and "L" or "R") or ""
      local prefix=stereo and tag.."   " or ""
      local offset=0
      local tiny=pitch<40 or w<300
      if mode==0 or f.compare then
        offset=badge(x+3,yy,prefix..(tiny and (mode==0 and "IN" or "A") or lab(true)),lav)+1
      end
      local caption=mode==1 and not f.compare and "Capturing A" or tiny and (mode==0 and "OUT" or "B") or lab(false)
      if match and ch==1 then caption=caption..fmt("   View %+.1f dB",f.trim) end
      badge(x+3+(divided and 0 or offset),yy+(divided and h*.5 or 0),(divided or offset==0) and prefix..caption or caption,mint)
    end
  end
  return hint
end
local function strip(x,y,w,h)
  local m=mf
  rect(x,y,w,h,field);line(x,y,w,0x405058)
  local sec=mode==1 and 5 or spans[span]
  local zf=mode==1 and 1 or zoom; local p=mode==1 and 0 or pan
  local n=m.step and min(65536,floor(sec/m.step+.5))
  local stop=m.stop or m.total
  local ok=not master.bypass and m.total and (hold or r.GetPlayState()&1==0 or r.time_precise()-m.stamp<=1)
  local header=h>=52 and 22 or 0
  local count=stereoBus and 2 or 1
  local peak=0
  local bw=unit(w)
  local xx=unit(x)
  local soft=ok and columns(n,stop-n,p,zf,bw)
  for ch=1,count do
    local pitch=(h-header)/count
    local cy=unit(y+header+pitch*(ch-.5))
    local amp=max(1,unit(pitch*.44))
    rgb(0x384855);g.rect(xx,cy,bw,1)
    if ok then
      local b=stereoBus and m[ch] or m
      for u=0,bw-1 do
        local lo,hi=0,0
        local i,j=colA[u],colB[u]
        for z=max(0,m.total-65536,stop-n+i),stop-n+j-1 do
          local k=z%65536+1;lo=min(lo,b.lo[k]);hi=max(hi,b.hi[k])
        end
        peak=max(peak,-lo,hi)
        ah[u],al[u]=hi,lo
      end
      for u=0,bw-1 do
        wave(xx+u,cy,u,ah,al,amp,amp,amber,.87,soft and u>0 and u<bw-1)
      end
    end
    if pitch>=15 and (stereoBus or header==0) then
      local ty=y+header+(ch-1)*pitch+min(3,(pitch-15)/2)
      local label=(header==0 and "MIX  " or "")..(stereoBus and (ch==1 and "L" or "R") or "")
      rect(x+3,ty,header==0 and 48 or 20,15,field,.87)
      txt(x+9,ty+7,label,amber,4)
    end
  end
  if header>0 then
    local left=stereoBus and "MASTER   L/R" or "MASTER   BOTH"
    if w>=475 then left=left.."    /    AFTER FX" end
    if w>=610 then left=left..fmt("      %s  %.2f s",hold and "Frozen" or "Live",sec/zf) end
    txt(x+9,y+12,left,amber,4)
    if hit(x,y,w,header) then
      tip="Click to toggle separate L/R waveforms for the master."
      if click then stereoBus=not stereoBus end
    end
    local t=not ok and (master.bypass and "Bypassed" or "Waiting") or w>=335 and
      fmt("Peak   %s dBFS      %s LUFS-M",pk(peak),num(m.visible or m.loud)) or num(m.visible or m.loud).." LUFS-M"
    if w>=205 then txt(x+w-10,y+12,t,dim,4,1) end
  end
end
local function popupTracks()
  local names={}
  for i,v in ipairs(rows) do
    local label=v.label:gsub("[|<>!#]"," "):gsub("&","&&")
    names[i]=(active and active.guid==v.guid and "!" or "")..(i==1 and "Master" or fmt("%02d   %s",i-1,label))
  end
  g.x=g.mouse_x;g.y=g.mouse_y
  local k=g.showmenu(table.concat(names,"|"))
  local row=rows[k]
  if row and project()==proj then setFollow(false);attach(row);scan() end
end
local function listFits() return W>=300 and H>=100 end
local function toggleList()
  if not listFits() then popupTracks()
  elseif compact then showList() else compact=true end
end
local function historyMenu()
  local options={}
  for i,v in ipairs(spans) do options[i]=(i==span and "!" or "")..fmt("%g s",v) end
  g.x=g.mouse_x;g.y=g.mouse_y
  local n=g.showmenu(table.concat(options,"|"))
  if n>0 then span=n;zoom=1;pan=0 end
end
local function resetView()
  zoom=1;pan=0;boost=0;match=false
end
local function moreMenu()
  local items,actions={},{}
  local function item(label,fn,check,enabled)
    items[#items+1]=(enabled==false and "#" or check and "!" or "")..label
    actions[#actions+1]=fn
  end
  local has=active~=nil
  local fx=has and (active.count or 0)>0
  item("Choose track...",popupTracks)
  item("Follow selection",followToggle,following)
  item("Show track list",toggleList,not compact and listFits(),listFits())
  item(dockLabel().." window",flipDock)
  item("Choose FX...",function() choose(false) end,false,fx)
  item("Open FX",function() choose(true) end,false,fx)
  item("Master strip",toggleMix,master~=nil,has and active.idx>=0)
  item("Stereo track",function() stereoTrack=not stereoTrack end,stereoTrack)
  item("Stereo master",function() stereoBus=not stereoBus end,stereoBus)
  item("Before / After",function() if mode~=0 then mode=0;match=false;restart() end end,mode==0)
  item("Compare passes",function() if mode~=1 then mode=1;match=false;restart() end end,mode==1)
  item("Use last B as A",function() wr(4,rd(4)+1) end,false,mode==1 and frame.compare and frame.h[27]==1 and not hold or false)
  item("Split",function() split=true end,split)
  item("Overlay",function() split=false end,not split)
  item("Match view",function() match=not match end,match,has)
  item(hold and "Resume" or "Freeze",function() hold=not hold end,hold,frame.h~=nil)
  item(fmt("History   %g s...",spans[span]),historyMenu,false,mode==0)
  item("Increase display gain",function() boost=boost+6 end,false,boost<36)
  item("Decrease display gain",function() boost=boost-6 end,false,boost>0)
  item("Reset view",resetView)
  item(mode==1 and "Clear A / B" or "Reset meters",restart,false,has)
  if #stale>0 then item("Review saved FX...",review) end
  item("Clear selection",unselect,false,has)
  g.x=g.mouse_x;g.y=g.mouse_y
  local i=g.showmenu(table.concat(items,"|"))
  click=false
  if actions[i] and project()==proj then actions[i]() end
end
local function thinButton(x,y,w,s,lit,enabled)
  local hover=enabled~=false and hit(x,y,w,24)
  rect(x,y,w,24,lit and mint or hover and 0x405360 or 0x28343e)
  txt(x+w/2,y+12,fit(s,w-6,2),enabled==false and quiet or lit and field or ink,2,.5)
  return hover and click
end
local function zoomStep(factor)
  if not frame.n then return end
  local old=zoom
  zoom=clamp(zoom*factor,1,max(1,frame.n/60))
  -- Stay on the newest audio in Live. In Compare keep the centre.
  local anchor=mode==0 and 1 or .5
  pan=clamp(pan+anchor/old-anchor/zoom,0,1-1/zoom)
end
local function history(x,y,w)
  if mode==0 then
    local s=fmt(w>=110 and "History   %g s   " or "%g s   ",spans[span])
    if thinButton(x,y,w,s,false) then historyMenu() end
    arrow(x+w-12,y+12)
    help(x,y,w,"History in seconds. Changing it resets horizontal zoom.")
  else
    local ok=not hold and frame.compare and frame.h[27]==1 or false
    if thinButton(x,y,w,w>=110 and "Use B as A" or "B to A",false,ok) then wr(4,rd(4)+1) end
  end
end
local function adjust(x,y,time)
  local v=time and zoom or boost
  local enabled=not time or frame.n~=nil
  local hi=time and max(1,(frame.n or 0)/60) or 36
  if thinButton(x,y,24,"-",false,enabled and v>(time and 1 or 0)) then
    if time then zoomStep(1/1.5) else boost=boost-6 end
  end
  local s=time and fmt("%.2gx",zoom) or fmt("+%d dB",boost)
  if time and zoom>=10 then s=fmt("%.0fx",zoom) end
  if thinButton(x+26,y,54,s,false) then
    if time then zoom=1;pan=0 else boost=0 end
  end
  if thinButton(x+82,y,24,"+",false,enabled and v<hi) then
    if time then zoomStep(1.5) else boost=boost+6 end
  end
  help(x,y,106,time and "Time zoom. Click the value to reset. Drag the graph to pan." or "Display gain in 6 dB steps. Click the value to reset. Audio is unchanged.")
end
local function topbar()
  rect(0,0,W,36,side)
  local has=active~=nil
  local fx=has and (active.count or 0)>0
  local shown=listFits() and not compact
  if thinButton(8,6,85,"Tracks",shown) then toggleList() end
  help(8,6,85,listFits() and "Show or hide the track list." or "Choose a track.")
  if W>=173 and thinButton(98,6,74,dockLabel(),false) then flipDock() end
  help(98,6,74,"Switch between REAPER's docker and a floating window.")
  local rgt=W-8
  if W>=214 then
    if thinButton(rgt-30,6,30,"...",false) then moreMenu() end
    rgt=rgt-35
  end
  local x=178
  if W>=292 then
    local fw=W>=775 and 137 or 63
    if thinButton(x,6,fw,fw>100 and "Follow selection" or "Follow",following) then followToggle() end
    help(x,6,fw,"Follow the selected track in REAPER. Freeze pauses following.")
    x=x+fw+9
  end
  if H<145 and W>=390 then
    local hw=W>=610 and 116 or 76
    history(x,6,hw);x=x+hw+6
    if rgt-x>=220 then adjust(x,6,true);x=x+112 end
    if rgt-x>=108 then adjust(x,6,false);x=x+112 end
  elseif H>=145 then
    if W>=472 then
      if thinButton(rgt-78,6,78,master and "Master" or "+ Master",master~=nil,has and active.idx>=0) then toggleMix() end
      help(rgt-78,6,78,"Show the master output below the track.")
      rgt=rgt-83
    end
    if W>=770 then
      if thinButton(rgt-73,6,73,"Open FX",false,fx) then choose(true) end
      rgt=rgt-78
    end
    if W>=625 then
      local w=clamp(floor(W*.20),126,230)
      if thinButton(rgt-w,6,w,has and active.label or "Full FX chain",false,fx) then choose(false) end
      help(rgt-w,6,w,"Compare the full FX chain or one effect.")
      rgt=rgt-w-7
    end
  end
  if H<70 and rgt-x>100 then
    if rgt-x>240 then
      txt(x,18,fit(has and active.row.label or "patch34 Pre/Post",97,2),ink,2)
      x=x+105
    end
    return x,rgt-x
  end
  if rgt-x>38 then txt(x,18,fit(has and active.row.label or following and "Select in REAPER" or "patch34 Pre/Post",rgt-x-4,5),ink,5) end
end
local function modes(x,y,w)
  local function modeButton(xx,ww,title,i)
    if thinButton(xx,y,ww,title,mode==i) and mode~=i then mode=i;match=false;restart() end
  end
  local e=x+w
  if w>=550 then
    modeButton(x,109,"Before / After",0)
    modeButton(x+111,128,"Compare passes",1)
  elseif w>=339 then
    modeButton(x,53,"Live",0)
    modeButton(x+55,68,"Passes",1)
  end
  if w>=142 then
    if thinButton(e-70,y,70,hold and "Resume" or "Freeze",hold,frame.h~=nil) then hold=not hold end
    e=e-75
  end
  if w>=650 then
    if thinButton(e-92,y,92,"Match view",match,active~=nil) then match=not match end
    help(e-92,y,92,"Match waveform RMS on screen. Audio and meters are unchanged.")
    e=e-97
  end
  if w>=470 then
    if thinButton(e-129,y,53,"Split",split) then split=true end
    if thinButton(e-74,y,74,"Overlay",not split) then split=false end
    e=e-134
  elseif w>=220 then
    if thinButton(e-70,y,70,split and "Split" or "Overlay",false) then split=not split end
    e=e-75
  end
  if w>=66 then
    if thinButton(e-65,y,65,"Stereo",isStereo()) then flipStereo() end
    help(e-65,y,65,"Separate L and R. LUFS still measures the pair.")
  end
end
local function scales(x,y,w)
  local hw=w>=351 and 116 or 74
  history(x,y,hw)
  local pos=x+hw+6
  if w>=306 then adjust(pos,y,true);pos=pos+112 end
  if x+w-pos>=106 then adjust(pos,y,false);pos=pos+112 end
  if w>=450 then
    if thinButton(pos,y,86,"Reset view",false) then resetView() end
    pos=pos+92
  end
  if x+w-pos>55 then
    local s,c=state()
    txt(x+w-3,y+12,fit(s,x+w-pos-6,4),c,4,1)
  end
end
local function stats(x,w,y,hint)
  local q=mode==1 and 3 or 1
  local a=frame.la and frame.la[q];local b=frame.lb and frame.lb[q]
  local diff=a and b and min(a,b)>-199 and fmt("%+.1f LU",b-a) or "-- LU"
  local key=mode==0 and "LUFS-M" or "LUFS-I"
  if untilwhen>r.time_precise() or hint then
    txt(x,y,fit(untilwhen>r.time_precise() and notice or hint,w,4),dim,4)
  elseif w>=552 then
    local function stat(xx,s,p,l,c)
      txt(xx,y,fmt("%s    %s dBFS    %s %s",s,pk(p),num(l),key),c,4)
    end
    stat(x,mode==0 and "Before" or "A",frame.pa,a,lav)
    stat(x+w*.42,mode==0 and "After" or "B",frame.pb,b,mint)
    txt(x+w,y,diff,ink,2,1)
  elseif w<215 then
    txt(x,y,fit(fmt("%s   %s / %s",key,num(a),num(b)),w-3,4),dim,4)
  else
    txt(x,y,fit(fmt("%s    %s  /  %s",key,num(a),num(b)),w-76,4),dim,4)
    txt(x+w,y,diff,ink,2,1)
  end
end
local function layout()
  if rightClick then moreMenu() end
  local inline,iw=topbar()
  local sw=0
  if listFits() and not compact then
    sw=W<460 and clamp(floor(W*.34),118,155) or clamp(floor(W*.20),165,266)
    sidebar(sw)
  end
  local x=sw+9
  local w=W-x-9
  local top=39
  if H>=201 then
    if w<339 and H>=320 then
      txt(x+1,top+11,fit(active and active.row.label or "patch34 Pre/Post",w-4,2),ink,2)
      top=top+24
    end
    modes(x,top,w);top=top+30
  end
  if H>=145 then
    if w<306 and H>=280 then
      history(x,top,min(118,w))
      if w>=202 then
        if thinButton(x+w-77,top,77,"Reset view",false) then resetView() end
      end
      top=top+29
      adjust(x,top,true)
      if w<222 then top=top+29;adjust(x,top,false) else adjust(x+112,top,false) end
    else scales(x,top,w) end
    top=top+30
  end
  if active and valid(active) then
    if mode==1 then loopBounds() end
    readData();readMix();prepare(frame)
  end
  if inline then
    if H>=12 then plot(inline,1,iw,H-2,frame,true) end
    return
  end
  if H<55 or w<24 then return end
  local full=H>=515 and w>=677
  local bottom=full and (details and 160 or 124) or H>=175 and 27 or 3
  local axis=H>=261 and w>=255
  local gap=axis and 23 or 0
  local available=H-top-gap-bottom
  local mh=master and floor(available*(isStereo() and split and .34 or .39)) or 0
  local ph=available-mh-(master and 3 or 0)
  local hint=plot(x,top,w,ph,frame,not axis)
  if master then strip(x,top+ph+gap+3,w,mh) end
  if full then
    meters(x,H-bottom,w,frame)
    local y=H-41
    if button(W-132,y,123,mode==1 and "Clear A / B" or "Reset meters",false,active~=nil) then restart() end
    local s=tip or hint or (mode==1 and "Compare the selected output across complete passes." or "Wheel to zoom   /   Drag to pan   /   Space to play or stop")
    if untilwhen>r.time_precise() then s=notice end
    txt(x,y+14,fit(s,w-140,1),untilwhen>r.time_precise() and gold or dim,1)
  elseif bottom>3 then stats(x,w,H-14,hint) end
end
local function draw()
  local now=r.time_precise()
  if not lastScan or now-lastScan>.3 or project()~=proj then lastScan=now;scan() end
  local key=g.getchar()
  if key<0 or key==27 then return end
  if key==32 and r.GetPlayState()&4==0 then r.Main_OnCommand(40044,0) end
  if (key==19 or ((key==83 or key==115) and g.mouse_cap&4~=0)) and g.mouse_cap&56==0 then
    r.Main_SaveProject(proj,false)
  end
  trackFollow(now)
  local ds=floor(g.dock(-1))&0xff01
  if ds~=dockState then dockState=ds;save("dock",ds) end
  if g.w<1 or g.h<1 then r.defer(draw);return end
  local scale=mac and max(1,g.ext_retina) or 1
  U=scale
  if fonts~=U then
    fonts=U
    for i,v in ipairs{{15,0},{14,98},{19,98},{13,0},{16,98}} do g.setfont(i,"Arial",unit(v[1]),v[2]) end
  end
  W,H=g.w/U,g.h/U
  mx,my=g.mouse_x/U,g.mouse_y/U
  down=g.mouse_cap&1==1;click=down and not prevDown;prevDown=down
  local right=g.mouse_cap&2==2;rightClick=right and not oldRight;oldRight=right
  wheel=g.mouse_wheel;g.mouse_wheel=0;tip=nil
  rect(0,0,W,H,bg)
  layout()
  g.update()
  r.defer(draw)
end
if not r.GetTouchedOrFocusedFX then return r.MB("This script requires REAPER 7.",name,0) end
if r.set_action_options then r.set_action_options(1|4) end
r.gmem_attach(space)
local token=r.genGuid()
if r.GetExtState(config,"running")~="" then return r.MB("Pre/Post or Loop Scope 0.7 is already open.",name,0) end
r.SetExtState(config,"running",token,false)
r.atexit(function()
  if r.GetExtState(config,"running")~=token then return end
  r.DeleteExtState(config,"running",false)
  wr(0,0);wr(51,0)
  local ok,msg=pcall(clear)
  if not ok then r.ShowConsoleMsg(name.." cleanup: "..tostring(msg).."\n") end
  save("dock",dockState)
  save("hideList",compact and 1 or 0)
  save("stereoTrack",stereoTrack and 1 or 0);save("stereoBus",stereoBus and 1 or 0)
  save("split",split and 1 or 0);save("span",span)
  g.quit()
end)
g.ext_retina=1
g.init(name.."  /  0.7.2",1120,624,dockState,110,110)
g.clear=0x221c16
draw()
