--[[ ACF and ACE (Armored Combat Framework / Extended): guns, tanks and missiles with ballistics of their own. Nothing of theirs comes through
     FireBullets or BlastDamage, so their own functions are listened to:
       a shell that hits the map leaves a hole as wide as its calibre calls for, as deep as it really gets;
       high explosive tears out a crater by the weight of its filler; the jet of a HEAT round bores a narrow, deep hole;
       what flies into a hole that is there already goes on through it.
     Vehicles built from props keep their props whole: what happens to those is up to ACF's armour. ]]
local min, max, sqrt, Clamp = math.min, math.max, math.sqrt, math.Clamp
local INCH = 2.54 -- centimetres

-- So many a second and no more; autocannons would otherwise bury the game in holes.
local function limiter(rate, most)
	local have, at = most, 0
	return function()
		local now = CurTime()
		have, at = min(most, have + max(now - at, 0) * rate), now
		if have < 1 then return false end
		have = have - 1
		return true
	end
end
local shots, bangs = limiter(14, 10), limiter(6, 5)

-- A solid shot. cal: calibre in cm, energy in kJ, dig: how deep it gets (units), th: how thick the wall was, if it went through, glance: it bounced off
function MB.Shell(pos, n, dir, cal, energy, dig, th, glance, att)
	if not MB.Allowed() or not MB.cvBullets:GetBool() then return end
	local cat = MB.CatAt(pos, dir) or MB.CatAt(pos, -n)
	if not cat or cat == "sky" then return end
	if cal < 1.5 then -- machine guns wear a wall down like all others do
		MB.BulletHit(pos, n, dir, Clamp(14 + sqrt(max(energy, 0)) * 11, 15, 120), cat, cal < 1 and "rifle" or "heavy", th)
		return
	end
	if MB.Waiting() > 24 or not shots() then return end
	local r = Clamp(3 + cal * 1.9, 5, 42)
	if glance then
		local slant = -dir:Dot(n)
		MB.Cut({ kind = "gouge", pos = pos, dir = ((dir + n * slant):GetNormalized() - n * 0.08):GetNormalized(), r = r * 0.6, depth = Clamp(r * 1.6, 10, 50), attacker = att, pass = 99 })
		return
	end
	local deep = th and th + 4 or Clamp(dig * 0.35, r * 0.7, 150)
	local fit = MB.Fit("breach", cat)
	if th and fit then deep = deep / 0.72 / fit.d end
	MB.Cut({ kind = cal < 4 and "heavy" or "breach", pos = pos, dir = (dir - n * 0.15):GetNormalized(), r = r, depth = min(deep, 220), attacker = att, pass = 99 })
	if th and th > 5 and cat ~= "dirt" then -- the far side breaks out wider
		MB.Cut({ kind = "exit", pos = pos + dir * th, dir = -dir, r = min(r * 1.6, 60), depth = min(r * 1.4, th * 0.6), attacker = att })
	end
end

-- Explosions go off right on a surface or just below it. A little way out of it the blast sees the walls round it.
local outs = { Vector(0, 0, 1), Vector(1, 0, 0), Vector(-1, 0, 0), Vector(0, 1, 0), Vector(0, -1, 0), Vector(0, 0, -1) }
local function free(p) return not MB.SolidAt(p.x, p.y, p.z, 0.5) and (not MB.LeafSolid(MB.World, p.x, p.y, p.z) or MB.GoneAt(p.x, p.y, p.z, 0.1)) end
local function surface(pos)
	if free(pos) then
		for _, d in ipairs(outs) do local q = pos - d * 3 if MB.SolidAt(q.x, q.y, q.z) and free(pos + d * 3) then return pos + d * 3, d end end
		return pos
	end
	for _, far in ipairs({ 3, 8, 16 }) do for _, d in ipairs(outs) do if free(pos + d * far) then return pos + d * far, d end end end
	return pos
end
-- kg: weight of the explosive. A hand grenade has about 0.2.
function MB.ShellBlast(pos, kg, att)
	if not kg or kg < 0.003 or not MB.cvBlasts:GetBool() or not MB.Allowed() then return end
	local r = Clamp(72 * (kg / 0.2) ^ (1 / 3), 24, 320)
	local at, n = surface(pos)
	if r < 60 then -- small ones come by the dozen: a single bite out of what they hit
		if MB.Waiting() > 24 or not shots() then return end
		if n then MB.Cut({ kind = "blast", pos = at - n * 3, dir = -n, r = r * 0.5, depth = r * 0.42, attacker = att, pass = 99 }) end
		MB.PropBlast(at, r, "blast", att)
		return
	end
	if bangs() then MB.Foreign(at, r, att) end
end

-- Where something that flies into a hole comes out. Returns the place, and the surface if it hits something in there.
local function onward(pos, dir, far)
	local q = pos + dir * 0.3
	if MB.World.goneCount > 0 and MB.GoneAt(q.x, q.y, q.z, 0.15) then return MB.Through(pos, dir, far) end
end

local function guard(name, f, ...) -- never let our part get in the way of theirs
	local ok, err = pcall(f, ...)
	if not ok then MB.AcfErr = err ErrorNoHaltWithStack("[Procedural Damage] " .. name .. ": " .. tostring(err)) end
end

local function wrapACF(ACF)
	local B, D = ACF.Ballistics, ACF.Damage
	if ACF.mbDone or not istable(B) or not istable(D) or not isfunction(B.OnImpact) or not isfunction(B.PenetrateGround) or not isfunction(D.createExplosion) then return end
	ACF.mbDone = true
	for _, c in ipairs({ "mb_solid", "mb_chunk", "mb_beacon" }) do if istable(ACF.GlobalFilter) then ACF.GlobalFilter[c] = true end end
	local scale = ACF.Scale or 1
	local now, ground, deep = nil, false, 0

	local impact = B.OnImpact
	function B.OnImpact(bullet, tr, ammo, kind, ...)
		if not MB.Allowed() or not tr.HitWorld then return impact(bullet, tr, ammo, kind, ...) end
		local dir = bullet.Flight:GetNormalized()
		local out, n = onward(tr.HitPos, dir, 20000)
		if out and not n and deep < 6 then
			bullet.Pos = out
			if (bullet.NextPos - out):Dot(dir) < 0 then bullet.NextPos = out return end
			deep = deep + 1
			local ok, err = pcall(B.DoBulletsFlight, bullet)
			deep = deep - 1
			if not ok then error(err, 2) end
			return
		elseif n then tr.HitPos, tr.HitNormal = out, n end
		local was = now
		now = bullet
		local ok, err = pcall(impact, bullet, tr, ammo, kind, ...)
		now = was
		if not ok then error(err, 2) end
	end

	local dig = B.PenetrateGround
	function B.PenetrateGround(bullet, tr, ...)
		if not MB.Allowed() then return dig(bullet, tr, ...) end
		local pos, n, flight, mass, reach = Vector(tr.HitPos), Vector(tr.HitNormal), Vector(bullet.Flight), bullet.ProjMass or 1, 20
		if isfunction(B.GetPenetrationSetup) then
			local ok, _, _, rha = pcall(B.GetPenetrationSetup, bullet, tr)
			if ok and isnumber(rha) then reach = rha / 25.4 end
		end
		ground = true
		local ok, res = pcall(dig, bullet, tr, ...)
		ground = false
		if not ok then error(res, 2) end
		guard("ACF shell", function()
			local speed = flight:Length() / scale * 0.0254
			local th = res == "Penetrated" and bullet.Pos:Distance(pos) or nil
			MB.Shell(pos, n, flight:GetNormalized(), bullet.Caliber or bullet.Diameter or 1, 0.5 * mass * speed * speed / 1000, reach, th, res == "Ricochet", bullet.Owner)
		end)
		return res
	end

	local trace, inside = B.DigTrace, false
	if isfunction(trace) then
		function B.DigTrace(from, to, ...)
			if ground or inside or not MB.Allowed() then return trace(from, to, ...) end
			inside = true
			local ok, through, exit = pcall(trace, from, to, ...)
			inside = false
			if not ok then error(through, 2) end
			if MB.cvBlasts:GetBool() and shots() then -- only the jet of a shaped charge asks for this by itself
				guard("ACF jet", function()
					local dir = (to - from):GetNormalized()
					local cal = now and now.Caliber or 8
					local len = through and exit and exit:Distance(from) + 3 or from:Distance(to) * 0.35
					MB.Cut({ kind = "breach", pos = from - dir, dir = dir, r = Clamp(2.5 + cal * 0.55, 4, 13), depth = Clamp(len / 0.72, 8, 200), attacker = now and now.Owner, pass = 99 })
				end)
			end
			return through, exit
		end
	end

	local boom = D.createExplosion
	function D.createExplosion(pos, filler, frag, filter, info, ...)
		guard("ACF blast", function() MB.ShellBlast(Vector(pos), filler, info and info.GetAttacker and info:GetAttacker() or nil) end)
		return boom(pos, filler, frag, filter, info, ...)
	end

	-- Fallen pieces of map are nothing to ACF. Shells chip them on their way.
	hook.Add("ACF_PreBulletFlight", "mb_acf", function(bullet)
		if not MB.Chunks or #MB.Chunks == 0 or not MB.Allowed() or not bullet.NextPos or bullet.IsSpall then return end
		local tr = MB.TraceLine({ start = bullet.Pos, endpos = bullet.NextPos, filter = function(e) return e:GetClass() == "mb_chunk" and e ~= bullet.mbHit end, mask = MASK_SHOT, ignoreworld = true })
		local e = tr.Entity
		if not IsValid(e) then return end
		bullet.mbHit = e
		guard("ACF piece", function()
			local cal, dir = bullet.Caliber or 1, bullet.Flight:GetNormalized()
			if cal < 1.5 then MB.PropBullet(e, tr.HitPos, dir, 40, "heavy")
			elseif MB.cvBullets:GetBool() and shots() then MB.PropCut(e, tr.HitPos, dir, "breach", min(3 + cal * 1.9, e:BoundingRadius() * 0.5), e:BoundingRadius(), bullet.Owner) end
		end)
	end)
	print("[Procedural Damage] ACF found: its shells and explosions break the map")
end

-- ACE, and the old ACF it comes from: T.HE(pos, normal, filler, frag, inflictor, ...) and T.PenetrateGround(bullet, energy, pos, normal)
local busy = false
local function wrapOld(T, he, ground, title)
	local key = "mbDone" .. he
	if T[key] or not isfunction(T[he]) then return end
	T[key] = true
	local boom = T[he]
	T[he] = function(pos, n, filler, frag, att, ...)
		if busy then return boom(pos, n, filler, frag, att, ...) end
		guard(title .. " blast", function() MB.ShellBlast(Vector(pos), filler, IsValid(att) and att or nil) end)
		busy = true
		local ok, err = pcall(boom, pos, n, filler, frag, att, ...)
		busy = false
		if not ok then error(err, 2) end
		return err
	end
	local dig, digging = T[ground], false
	if isfunction(dig) then
		T[ground] = function(bullet, energy, pos, n, ...)
			if digging or not MB.Allowed() then return dig(bullet, energy, pos, n, ...) end
			local flight = Vector(bullet.Flight)
			local dir = flight:GetNormalized()
			local out, inner = onward(pos, dir, 20000)
			if out and not inner then
				bullet.Pos = out
				return { Penetrated = true, Ricochet = false }
			elseif inner then pos, n = out, inner end
			pos, n = Vector(pos), Vector(n)
			digging = true
			local ok, res = pcall(dig, bullet, energy, pos, n, ...)
			digging = false
			if not ok then error(res, 2) end
			guard(title .. " shell", function()
				local cal, kj = bullet.Caliber or 1, istable(energy) and energy.Kinetic or 50
				if istable(res) then
					local jet = bullet.Detonated and bullet.SlugCaliber
					local th = res.Penetrated and bullet.Pos:Distance(pos) or nil
					if jet then
						if MB.cvBlasts:GetBool() and shots() then MB.Cut({ kind = "breach", pos = pos, dir = dir, r = Clamp(2.5 + (bullet.CannonCaliber or cal * 4) * 0.28, 4, 13), depth = Clamp((th or 30) / 0.72 + 4, 8, 200), attacker = bullet.Owner, pass = 99 }) end
					else MB.Shell(pos, n, dir, cal, kj, cal * 12, th, res.Ricochet, bullet.Owner) end
				end
			end)
			return res
		end
	end
	if istable(T.TraceFilter) then for _, c in ipairs({ "mb_solid", "mb_beacon" }) do T.TraceFilter[c] = true end end
	print("[Procedural Damage] " .. title .. " found: its shells and explosions break the map")
end

function MB.WrapACF()
	if istable(ACF) then wrapACF(ACF) end
	if istable(ACE) then wrapOld(ACE, "HE", "PenetrateGround", "ACE") end
	if not (istable(ACF) and ACF.mbDone) then wrapOld(_G, "ACF_HE", "ACF_PenetrateGround", "ACF") end
	MB.HasACF = istable(ACF) and ACF.mbDone or istable(ACE) and ACE.mbDoneHE or _G.mbDoneACF_HE or false
end
hook.Add("InitPostEntity", "mb_acf", MB.WrapACF)
for _, t in ipairs({ 1, 5, 15 }) do timer.Simple(t, MB.WrapACF) end
