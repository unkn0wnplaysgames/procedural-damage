-- Bullets fly through holes, punch through thin walls and chew pieces out of the map.
local busy = false
-- The engine hands the hook a fresh table, so what we know about a bullet of ours travels here.
local carry
local function fire(ent, d)
	carry = d
	ent:FireBullets(d)
	carry = nil
end

local function refire(ply, src, dir, data, dmg, left, gun)
	-- some packs fire with no damage at all and only fill it in when it hits
	if (data.Damage or 5) < 1 and data.mbCallback then dmg, left = 0, math.max(left, 8000) elseif left < 8 or dmg < 1 then return end
	timer.Simple(0, function()
		if not IsValid(ply) then return end
		local d = { Num = 1, Src = src, Dir = dir, Spread = vector_origin, Tracer = 0, Force = data.Force or 1, Damage = dmg, Distance = left, AmmoType = data.AmmoType,
			HullSize = data.HullSize, Attacker = data.Attacker, Inflictor = data.Inflictor, IgnoreEntity = data.IgnoreEntity, Callback = data.mbCallback, mbDeep = (data.mbDeep or 0) + 1, mbGun = gun or data.mbGun }
		fire(ply, d)
	end)
end

local function impact(pos, n, cat)
	local e = EffectData()
	e:SetOrigin(pos) e:SetNormal(n) e:SetMagnitude(1) e:SetScale(1)
	util.Effect(cat == "metal" and "MetalSpark" or "GlassImpact", e, true, true)
end

-- How thick is the map along this line? nil if it doesn't come out in time.
local function thickness(pos, dir, most)
	for d = 1, most, 1 do
		local p = pos + dir * d
		if not MB.SolidAt(p.x, p.y, p.z) then
			local solid = MB.LeafSolid(MB.World, p.x, p.y, p.z)
			if solid and not MB.GoneAt(p.x, p.y, p.z, 0.1) then return end -- outside of the map
			return d
		end
	end
end

local hard = { concrete = true, brick = true, tile = true, metal = true, rock = true }

-- A bullet meets the map: it wears it down, and goes through what is thin enough.
local function strike(ent, pos, n, dir, data, dmg, cat, far, noPass)
	local gun = data.mbGun or MB.GunClass(data.AmmoType, dmg, data.Num)
	local G, th = MB.Guns[gun], nil
	local slant = -dir:Dot(n)
	if MB.cvPen:GetBool() and not (slant < 0.2 and hard[cat]) then
		local most = math.min(MB.Mats[cat].pen * dmg / 10 * G.pen * 1.4, 70)
		th = most >= 1 and thickness(pos, dir, most)
		if th and not noPass then
			local out = pos + dir * (th + 0.5)
			refire(ent, out, dir, data, dmg * (1 - 0.7 * th / most), far - th, gun)
			if SERVER then impact(out, dir, cat) util.Decal("Impact.Concrete", out + dir * 4, out - dir * 4) end
		end
	end
	if SERVER then MB.BulletHit(pos, n, dir, dmg, cat, gun, th or nil) end
end

local function solidHit(ent, pos, n, dir, data, dmg, b, far)
	local cat = MB.Cat(MB.World, b)
	impact(pos, n, cat)
	if dmg < 1 and data.mbCallback then dmg = 30 end -- see refire
	if cat ~= "sky" then strike(ent, pos, n, dir, data, dmg, cat, far) end
end

-- Packs that send their own bullet on through a wall
local function goesOn(ent)
	local w = ent.GetActiveWeapon and ent:GetActiveWeapon() or ent
	return IsValid(w) and (w.ArcCW or w.ARC9 or w.IsTFAWeapon or w.CW20Weapon or w.IsFAS2Weapon) and true or false
end

local fired, known = 0, { at = -1 } -- shots so far; where the ones came from that we have seen this tick
local function remember(src)
	local now = engine.TickCount()
	if known.at ~= now then known = { at = now } end
	known[#known + 1] = Vector(src)
end

local function bullets(ent, data)
	fired = fired + 1
	local W = MB.World
	if not W or not MB.cvOn:GetBool() or busy then return end
	local c = carry
	carry = nil
	if c then data.mbDeep, data.mbGun, data.mbCallback = c.mbDeep, c.mbGun, c.mbCallback end
	if (data.mbDeep or 0) > 8 then return end
	if SERVER and not c and W.goneCount > 0 and MB.cvBullets:GetBool() then
		local src, dir = data.Src, data.Dir:GetNormalized()
		timer.Simple(0, function() -- the shot goes on, but a bar in its way takes a knock
			if MB.World ~= W then return end
			local bar = MB.BarAt(src, dir, 700, 1)
			local dmg = (data.Damage or 5) * (data.Num or 1)
			if bar then MB.BarHit(bar, MB.GunClass(data.AmmoType, data.Damage or 5, data.Num), dmg / 60, dir, ent) end
		end)
	end
	local changed
	-- the gun itself is inside a hole, where the engine would call it stuck in the wall
	if W.goneCount > 0 and MB.GoneAt(data.Src.x, data.Src.y, data.Src.z, 0.1) then
		local num = data.Num or 1
		local ang = data.Dir:Angle()
		local sp = data.Spread or vector_origin
		if num == 1 then
			local dir = (data.Dir + ang:Right() * (math.Rand(-1, 1) * sp.x) + ang:Up() * (math.Rand(-1, 1) * sp.y)):GetNormalized()
			if sp.x + sp.y == 0 then dir = data.Dir:GetNormalized() end
			local far = data.Distance or 56756
			local out, n, b = MB.Through(data.Src, dir, far)
			local e = MB.TraceLine({ start = data.Src, endpos = out, filter = { ent, data.IgnoreEntity }, mask = MASK_SHOT, ignoreworld = true })
			if not e.Hit then
				if n then solidHit(ent, out, n, dir, data, data.Damage or 5, b, far) return false end
				data.Src, data.Dir, data.Spread = out, dir, vector_origin
				changed = true
			end
		else -- shotguns: one at a time
			for _ = 1, num do
				local d = table.Copy(data)
				d.Num, d.Spread, d.mbGun = 1, vector_origin, data.mbGun or MB.GunClass(data.AmmoType, data.Damage or 5, num)
				d.Dir = (data.Dir + ang:Right() * (math.Rand(-1, 1) * sp.x) + ang:Up() * (math.Rand(-1, 1) * sp.y)):GetNormalized()
				timer.Simple(0, function() if IsValid(ent) then fire(ent, d) end end)
			end
			return false
		end
	end
	data.mbGun = data.mbGun or MB.GunClass(data.AmmoType, data.Damage or 5, data.Num)
	local gun = data.mbGun
	local before = data.Callback
	remember(data.Src)
	data.mbCallback = data.mbCallback or before
	data.Callback = function(att, tr, dmginfo)
		local dmg = dmginfo:GetDamage()
		local gone, dir
		if tr.HitWorld and not tr.HitSky and MB.World == W then
			dir = tr.Normal
			if dir:LengthSqr() < 0.5 then dir = (tr.HitPos - tr.StartPos):GetNormalized() end
			local q = tr.HitPos + dir * 0.3
			gone = MB.GoneAt(q.x, q.y, q.z, 0.15)
		end
		-- whoever fired it first: many packs only now say how much damage it does, or send their own bullet through the wall
		local answer, passed
		if before and not gone then
			local n = fired
			answer = before(att, tr, dmginfo)
			passed = fired > n or goesOn(ent)
			dmg = dmginfo:GetDamage()
		end
		if SERVER and IsValid(tr.Entity) and MB.PropBullet then local e, at, d = tr.Entity, tr.HitPos, tr.Normal timer.Simple(0, function() if IsValid(e) then MB.PropBullet(e, at, d, dmg, gun) MB.PaneBullet(e, at, d, dmg) end end) end
		if dir then
			local far = (data.Distance or 56756) - tr.StartPos:Distance(tr.HitPos)
			if gone then
				local out, n, b = MB.Through(tr.HitPos, dir, far)
				local e = MB.TraceLine({ start = tr.HitPos, endpos = out, filter = att, mask = MASK_SHOT, ignoreworld = true })
				if e.Hit then refire(ent, tr.HitPos, dir, data, dmg, 40)
				elseif n then solidHit(ent, out, n, dir, data, dmg, b, far)
				else refire(ent, out, dir, data, dmg, far) end
				return { damage = false, effects = false }
			end
			local cat = MB.CatAt(tr.HitPos, dir)
			if cat and cat ~= "sky" then
				strike(ent, tr.HitPos, tr.HitNormal, dir, data, dmg, cat, far, passed)
			end
		end
		return answer
	end
	return true
end
MB.Bullets = bullets

--[[ The first hook that answers keeps all others from being asked. So ours is asked last, by the gamemode: blood, tracer and armour
     addons get their turn, and never stand in the way of ours. ]]
local function last()
	local g = GAMEMODE
	if not g or g.mbBullets then return end
	g.mbBullets = true
	local old = g.EntityFireBullets
	function g:EntityFireBullets(ent, data, ...)
		local a
		if old then a = old(self, ent, data, ...) end
		if a == false then return false end
		local t = SysTime()
		local b = MB.Bullets(ent, data)
		if MB.Took then MB.Took("bullets", SysTime() - t) end
		if b == nil then return a end
		return b
	end
	hook.Remove("EntityFireBullets", "mb_bullets")
end
if not (GAMEMODE and GAMEMODE.mbBullets) then hook.Add("EntityFireBullets", "mb_bullets", bullets) end
hook.Add("InitPostEntity", "mb_bullets", last)
timer.Simple(5, last) -- should another addon have kept that from us

-- Another addon answered first, so we never saw this shot: then at least where it landed.
hook.Add("PostEntityFireBullets", "mb_bullets", function(ent, data)
	local W, tr = MB.World, data.Trace
	if not W or not tr or not tr.HitWorld or tr.HitSky or not MB.cvOn:GetBool() or not data.Src then return end
	if known.at == engine.TickCount() then for i = 1, #known do if known[i]:DistToSqr(data.Src) < 1 then return end end end
	local dir = tr.Normal
	if not dir or dir:LengthSqr() < 0.5 then dir = (tr.HitPos - tr.StartPos):GetNormalized() end
	local q = tr.HitPos + dir * 0.3
	if MB.GoneAt(q.x, q.y, q.z, 0.15) then return end
	local cat = MB.CatAt(tr.HitPos, dir)
	if cat and cat ~= "sky" then strike(ent, tr.HitPos, tr.HitNormal, dir, data, data.Damage or 5, cat, 0, true) end
end)
