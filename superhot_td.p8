pico-8 cartridge // http://www.pico-8.com
version 42
__lua__
-- superhot_td
-- top-down 2d prototype
-- adapted from picohot (superhot team)

-- tuning constants
dlt        = 1/60
min_g_dlt  = dlt/30
p_max_v    = 7
b_speed    = 10
gun_ammo   = 6
trail_rate = 1.5
trail_life = 0.4
e_speed    = 4
throw_speed= 14
scale      = 8

-- vectors (2d, trimmed from picohot)
vmt = {}
function vec(x,y) return setmetatable({x=x,y=y},vmt) end
function vec0() return vec(0,0) end
function vec_cl(v) return vec(v.x,v.y) end
function vmt.__add(a,b)
 if type(b)=="number" then return vec(a.x+b,a.y+b) end
 return vec(a.x+b.x,a.y+b.y)
end
function vmt.__sub(a,b)
 if type(b)=="number" then return vec(a.x-b,a.y-b) end
 return vec(a.x-b.x,a.y-b.y)
end
function vmt.__mul(a,b)
 if type(b)=="number" then return vec(a.x*b,a.y*b) end
 return vec(a.x*b.x,a.y*b.y)
end
function vmt.__div(a,b)
 if type(b)=="number" then return vec(a.x/b,a.y/b) end
 return vec(a.x/b.x,a.y/b.y)
end
function vmt.__len(v) return sqrt(v.x*v.x+v.y*v.y) end
function nrm(v)
 local l=#v
 return l==0 and vec0() or v/l
end
function lerp(a,b,t) return a+(b-a)*t end
function rndr(lo,hi) return rnd(hi-lo)+lo end
function rndd() return nrm(vec(rndr(-1,1),rndr(-1,1))) end
function dist(a,b) return #(a-b) end

-- world state (reset() reinitializes all of these)
function reset()
 bts={}     -- bullets
 prtcs={}   -- particles
 its={}     -- items on the floor (or thrown)
 es={}      -- enemies
 walls={}   -- aabb rects {x1,y1,x2,y2}
 p_alv=true
 p_p=vec(8,8)
 p_vx=0
 p_vy=0
 p_aim=vec(0,-1)
 p_i=nil    -- held item
 p_n_i=nil  -- nearby pickup (if empty-handed)
 g_dlt=dlt
end

function _init()
 reset()
 spawn_arena()
end

function _update60()
 if not p_alv then
  g_dlt=min_g_dlt
  if btnp(5) then reset() spawn_arena() end
  return
 end
 p_update()
 es_update()
 bts_update()
 its_update()
 prts_update()
 g_dlt=min_g_dlt
end

function _draw()
 draw_arena()
 draw_ui()
end

-- time-scaling boost (picohot's move_time, unchanged)
function move_time(v)
 g_dlt=g_dlt+min(dlt*v,dlt)
end

-- walls (aabb). r expands the rect outward (player/enemy radius).
function in_wall(p,r)
 r=r or 0
 for w in all(walls) do
  if p.x>w[1]-r and p.x<w[3]+r and p.y>w[2]-r and p.y<w[4]+r then
   return true
  end
 end
 return false
end

-- segment vs single aabb, slab method
function seg_vs_rect(ax,ay,bx,by,x1,y1,x2,y2)
 local t0,t1=0,1
 local dx,dy=bx-ax,by-ay
 if dx==0 then
  if ax<x1 or ax>x2 then return false end
 else
  local n,f=(x1-ax)/dx,(x2-ax)/dx
  if n>f then n,f=f,n end
  t0=max(t0,n) t1=min(t1,f)
  if t0>t1 then return false end
 end
 if dy==0 then
  if ay<y1 or ay>y2 then return false end
 else
  local n,f=(y1-ay)/dy,(y2-ay)/dy
  if n>f then n,f=f,n end
  t0=max(t0,n) t1=min(t1,f)
  if t0>t1 then return false end
 end
 return true
end

function seg_hits_wall(a,b)
 for w in all(walls) do
  if seg_vs_rect(a.x,a.y,b.x,b.y,w[1],w[2],w[3],w[4]) then
   return true
  end
 end
 return false
end

-- player
function p_update()
 local inp=vec0()
 if btn(0) then inp.x=-1
 elseif btn(1) then inp.x=1 end
 if btn(2) then inp.y=-1
 elseif btn(3) then inp.y=1 end

 -- aim follows last non-zero input
 if inp.x~=0 or inp.y~=0 then
  p_aim=nrm(inp)
 end

 -- normalize and scale (matches picohot)
 inp=nrm(inp)*p_max_v

 -- lerp velocity toward target (smooth start/stop)
 p_vx=lerp(p_vx,inp.x,dlt*10)
 p_vy=lerp(p_vy,inp.y,dlt*10)

 -- per-axis movement with wall slide
 local ox=p_p.x
 p_p.x=p_p.x+p_vx*dlt
 if in_wall(p_p,0.4) then p_p.x=ox p_vx=0 end
 local oy=p_p.y
 p_p.y=p_p.y+p_vy*dlt
 if in_wall(p_p,0.4) then p_p.y=oy p_vy=0 end

 -- time boost from movement (single magnitude call, see plan)
 move_time(#vec(p_vx,p_vy)/p_max_v)

 -- nearby pickup detection (only when empty-handed)
 p_n_i=nil
 if not p_i then
  for i in all(its) do
   if not i.thr and dist(p_p,i.p)<0.8 then
    p_n_i=i
    break
   end
  end
 end

 if btnp(4) then p_action_b() end
 if btnp(5) then p_action_a() end
end

-- x: shoot (no-op if no gun or empty)
function p_action_a()
 if p_i and p_i.is_gun and p_i.ammo>0 then
  p_sht(p_i)
 end
end

-- o: throw held item, or grab nearby pickup
function p_action_b()
 if p_i then
  p_throw()
 elseif p_n_i then
  p_grab()
 end
end

function p_sht(g)
 g.ammo=g.ammo-1
 w_sp_b(vec_cl(p_p),vec_cl(p_aim),0)
 move_time(0.3)
 -- todo sfx 30 shot
end

function p_throw()
 local i=p_i
 i.p=vec_cl(p_p)+p_aim*0.3
 i.v=p_aim*throw_speed
 i.thr=true
 i.dmg=true
 add(its,i)
 p_i=nil
 move_time(0.2)
 -- todo sfx 16 throw
end

function p_grab()
 p_i=p_n_i
 del(its,p_i)
 p_n_i=nil
 move_time(0.1)
 -- todo sfx 18 grab
end

function p_kill()
 if not p_alv then return end
 p_alv=false
 for i=0,7 do
  w_prtc(vec_cl(p_p),rndd()*2,rndr(0.4,0.9),8)
 end
 -- todo sfx 31 death
end

-- bullets
function w_sp_b(p,d,id)
 add(bts,{p=vec_cl(p),d=vec_cl(d),id=id})
end

function bts_update()
 for b in all(bts) do
  local old=vec_cl(b.p)
  b.p=b.p+b.d*b_speed*g_dlt

  -- trail particle behind bullet
  if rnd()<trail_rate*g_dlt*60 then
   w_prtc(b.p-b.d*0.25,vec0(),trail_life,7)
  end

  if seg_hits_wall(old,b.p) then
   del(bts,b)
  elseif b.id==0 then
   for e in all(es) do
    if dist(e.p,b.p)<0.4 then
     e_kill(e)
     del(bts,b)
     break
    end
   end
  elseif p_alv and dist(p_p,b.p)<0.4 then
   p_kill()
   del(bts,b)
  end
 end
end

-- particles
function w_prtc(p,v,l,c)
 if #prtcs<20 then
  add(prtcs,{p=vec_cl(p),v=vec_cl(v),l=l,l0=l,c=c})
 end
end

function prts_update()
 for p in all(prtcs) do
  p.l=p.l-g_dlt
  if p.l<=0 then
   del(prtcs,p)
  else
   p.p=p.p+p.v*g_dlt
   p.v=p.v-p.v*0.1*g_dlt
  end
 end
end

-- items
function i_sp(x,y,kind)
 local i={
  p=vec(x,y),
  v=vec0(),
  thr=false,
  dmg=false,
  is_gun=false,
  ammo=0
 }
 if kind=="gun" then
  i.is_gun=true
  i.ammo=gun_ammo
 end
 add(its,i)
 return i
end

function its_update()
 for i in all(its) do
  if i.thr then
   local old=vec_cl(i.p)
   i.p=i.p+i.v*g_dlt
   if seg_hits_wall(old,i.p) then
    i_del(i)
   elseif i.dmg then
    for e in all(es) do
     if dist(e.p,i.p)<0.5 then
      e_kill(e)
      i_del(i)
      break
     end
    end
   end
  end
 end
end

function i_del(i)
 for k=0,4 do
  w_prtc(i.p,rndd(),rndr(0.3,0.6),6)
 end
 del(its,i)
 -- todo sfx 20 item break
end

-- enemies
function e_sp(x,y)
 local e={
  p=vec(x,y),
  gt_c=rnd(0.5),
  shoot_cd=rndr(0.9,1.1),
  it=nil
 }
 e_give_it(e,i_sp(x,y,"gun"))
 add(es,e)
end

function e_give_it(e,i)
 e.it=i
 del(its,i)
end

function e_can_sht(e)
 return not seg_hits_wall(e.p,p_p)
end

function e_sht(e)
 local d=nrm(p_p-e.p)
 -- small spread
 d=nrm(d+vec(rndr(-0.06,0.06),rndr(-0.06,0.06)))
 w_sp_b(vec_cl(e.p),d,1)
 -- todo sfx 30 enemy shot
end

function e_kill(e)
 for i=0,6 do
  w_prtc(vec_cl(e.p),rndd()*1.5,rndr(0.4,0.9),8)
 end
 -- drop gun where they fell
 if e.it then
  e.it.p=vec_cl(e.p)
  e.it.v=vec0()
  e.it.thr=false
  e.it.dmg=false
  e.it.ammo=gun_ammo
  add(its,e.it)
  e.it=nil
 end
 del(es,e)
 -- todo sfx 10 enemy death
end

function es_update()
 for e in all(es) do
  e.gt_c=e.gt_c+g_dlt
  if e_can_sht(e) then
   if e.gt_c>e.shoot_cd then
    e_sht(e)
    e.gt_c=0
    e.shoot_cd=rndr(0.9,1.1)
   end
  else
   -- lost los: chase player
   local d=nrm(p_p-e.p)
   local ox,oy=e.p.x,e.p.y
   e.p.x=e.p.x+d.x*e_speed*g_dlt
   if in_wall(e.p,0.4) then e.p.x=ox end
   e.p.y=e.p.y+d.y*e_speed*g_dlt
   if in_wall(e.p,0.4) then e.p.y=oy end
   e.gt_c=0
  end
 end
end

-- arena
function spawn_arena()
 walls={
  {0,0,16,0.5},
  {0,15.5,16,16},
  {0,0,0.5,16},
  {15.5,0,16,16},
  {4,5,6,7},
  {10,9,12,11},
  {7,2.5,9,3.5},
  {2,10,3.5,11.5}
 }
 e_sp(3,3)
 e_sp(13,3)
 e_sp(3,13)
 e_sp(13,13)
 i_sp(8,4,"gun")
 i_sp(8,12,"gun")
end

-- render
function draw_arena()
 cls(1)

 -- floor grid (subtle, for orientation)
 for y=2,14,2 do
  line(8,y*scale,120,y*scale,0)
 end
 for x=2,14,2 do
  line(x*scale,8,x*scale,120,0)
 end

 -- walls
 for w in all(walls) do
  rectfill(w[1]*scale,w[2]*scale,w[3]*scale-1,w[4]*scale-1,6)
  rect(w[1]*scale,w[2]*scale,w[3]*scale-1,w[4]*scale-1,5)
 end

 -- items on floor
 for i in all(its) do
  if not i.thr then
   if i.is_gun then
    circfill(i.p.x*scale,i.p.y*scale,2,10)
    pset(i.p.x*scale,i.p.y*scale,9)
   end
  end
 end

 -- particles
 for p in all(prtcs) do
  local f=p.l/p.l0
  local c=p.c
  if c==7 then
   if f<0.3 then c=5
   elseif f<0.6 then c=6 end
  elseif c==8 then
   if f<0.4 then c=2 end
  end
  pset(p.p.x*scale,p.p.y*scale,c)
 end

 -- thrown items
 for i in all(its) do
  if i.thr then
   circfill(i.p.x*scale,i.p.y*scale,2,9)
  end
 end

 -- enemies
 for e in all(es) do
  local ex,ey=e.p.x*scale,e.p.y*scale
  circfill(ex,ey,3,8)
  circ(ex,ey,3,2)
  -- aim line toward player
  local d=nrm(p_p-e.p)
  line(ex,ey,ex+d.x*5,ey+d.y*5,2)
 end

 -- bullets
 for b in all(bts) do
  local bx,by=b.p.x*scale,b.p.y*scale
  local c=b.id==0 and 7 or 8
  circfill(bx,by,1,c)
 end

 -- player
 if p_alv then
  local px,py=p_p.x*scale,p_p.y*scale
  circfill(px,py,3,12)
  circ(px,py,3,1)
  line(px,py,px+p_aim.x*5,py+p_aim.y*5,7)
 end
end

function draw_ui()
 -- ammo readout, bottom left
 local s="no gun"
 if p_i and p_i.is_gun then
  s=p_i.ammo.."/"..gun_ammo
  if p_i.ammo==0 then s="0/"..gun_ammo.." 🅾️throw" end
 end
 rectfill(0,120,40,127,0)
 print(s,2,122,p_i and (p_i.ammo>0 and 7 or 9) or 5)

 -- pickup prompt
 if p_n_i then
  local m="🅾️ grab"
  rectfill(64-#m*2-1,114,64+#m*2,121,0)
  print(m,64-#m*2,116,7)
 end

 -- time-scale bar, top right
 local r=g_dlt/dlt
 local tw=flr(30*min(r,1))
 rectfill(95,2,125,4,1)
 local c=r<0.2 and 8 or r<0.5 and 9 or 7
 if tw>0 then rectfill(95,2,95+tw,4,c) end
 print("time",95,7,5)

 if not p_alv then
  rectfill(0,57,127,71,0)
  rect(0,57,127,71,8)
  print("you died",48,60,8)
  print("❎ to restart",38,66,7)
 else
  -- glyphs are 8px wide vs 4px ascii; right-align by hand
  print("❎shoot 🅾️grab/throw",47,122,5)
 end
end
__gfx__
__label__
__map__
__sfx__
__music__
