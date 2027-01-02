--[[ Other addons' bombs, vehicles and weapons. Most explosions come through util.BlastDamage and most guns through FireBullets, and
     those are looked after where they belong (sv_damage, sh_bullets). Here is everything that goes its own way.

     For addon makers:
       MB.Blast(pos, reach, attacker)                                  an explosion, nobody is hurt by it
       MB.ToolHit(kind, pos, normal, dir, radius, depth, ply, power)   a blow; kind is one of MB.Kinds: "pick", "sledge", "shovel"...
       MB.Cut({ kind = "blast", pos =, dir =, r =, depth =, attacker = })   one hole, straight away
       ent.mbNoBlast = true                                            this thing never breaks the map when it goes off
       hook "MapBreakerCanCut" (cut): return false to forbid a hole;  hook "MapBreakerCut" (cut, solids, attacker): one was made ]]

function MB.IsCar(e)
	if e.mbCar == nil then
		local c = e:GetClass()
		e.mbCar = (e:IsVehicle() and not c:find("pod", 1, true) or e.LVS or e.LFS or e.IsSimfphyscar or e.IsGlideVehicle or e.isWacAircraft or e.IsSWVehicle
			or c:find("^lvs_") or c:find("^lunasflight") or c:find("simfphys") or c:find("^glide_") or c:find("^wac_") or c:find("^sent_sakarias_car") or c:find("^gtav_") or c == "acf_baseplate") and true or false
		if e.mbCar and e:IsVehicle() and IsValid(e:GetParent()) then e.mbCar = false end -- only the seat
	end
	return e.mbCar
end

---- Explosions that only give themselves away ----

--[[ Some bombs deal out their damage by hand, some only play an effect. Each such sign is noted, and if a moment later no proper
     explosion was heard of from there, it counts as one. ]]
local signs, made, since = {}, 0, 0
local function sign(pos, r, att)
	if MB.Quiet or MB.InBlast or #signs >= 24 or not MB.cvBlasts:GetBool() or not MB.Allowed() then return end
	if pos:LengthSqr() < 1 then return end -- an effect that forgot to say where
	for _, s in ipairs(signs) do
		if s.pos:DistToSqr(pos) < 170 * 170 then s.r = math.max(s.r, r) s.att = IsValid(s.att) and s.att or att return end
	end
	signs[#signs + 1] = { pos = Vector(pos), r = r, att = att, at = CurTime() + 0.06 }
end
hook.Add("Tick", "mb_signs", function()
	if not signs[1] then return end
	local now = CurTime()
	while signs[1] and signs[1].at <= now do
		local s = table.remove(signs, 1)
		if now - since > 1 then since, made = now, 0 end
		if made < 8 then -- a machine gun with exploding bullets must not bring the game to its knees
			if MB.Foreign(s.pos, s.r, s.att, nil, nil, 170) then made = made + 1 end
		end
	end
end)

MB.UtilEffect = MB.UtilEffect or util.Effect
local bangs = {}
function util.Effect(name, data, ...)
	local b = bangs[name]
	if b == nil and isstring(name) then
		local n = name:lower()
		b = (n:find("explo", 1, true) or n:find("megabomb", 1, true) or n:find("detonat", 1, true)) and not n:find("water", 1, true) and not n:find("^ac[ef]_") and true or false
		bangs[name] = b
	end
	if b and data then sign(data:GetOrigin(), 60) end
	return MB.UtilEffect(name, data, ...)
end

hook.Add("EntityTakeDamage", "mb_signs", function(_, d)
	if MB.InBlast or MB.Quiet or not d:IsExplosionDamage() then return end
	local inf = d:GetInflictor()
	if not IsValid(inf) or inf.mbNoBlast or inf.mbBlew or inf:IsPlayer() or inf:IsWeapon() or inf:IsNPC() or inf:IsNextBot() or MB.IsCar(inf) then return end
	if inf:GetClass():find("shockwave", 1, true) then return end -- travels on for seconds; was counted when it began
	sign(inf:WorldSpaceCenter(), math.Clamp(math.sqrt(math.max(d:GetDamage(), 0)) * 7, 40, 130), d:GetAttacker())
end)

-- Scripted bombs note on themselves that they went off.
local function wentOff(e)
	return e.Exploded == true or e.exploded == true or e.HasExploded == true or e.Detonated == true or e.detonated == true or e.IsDetonated == true
end
local function num(...)
	for _, v in ipairs({ ... }) do if isnumber(v) and v > 0 then return v end end
end
hook.Add("EntityRemoved", "mb_signs", function(e, full)
	if full or MB.Clearing() or e.mbNoBlast or e.mbBlew or not e:IsScripted() or not wentOff(e) or e:GetClass():sub(1, 3) == "mb_" then return end
	local r = num(e.ExplosionRadius or false, e.BlastRadius or false, e.ExplodeRadius or false, e.Radius or false) or 250
	local dmg = num(e.ExplosionDamage or false, e.BlastDamage or false, e.ExplodeDamage or false, e.Damage or false) or 120
	sign(e:WorldSpaceCenter(), MB.BlastSize(r, dmg), IsValid(e.GBOWNER) and e.GBOWNER or IsValid(e.HBOWNER) and e.HBOWNER or e:GetOwner())
end)

-- GBombs, HBombs and their relatives: the blast is a thing of its own, a wave that grows.
hook.Add("OnEntityCreated", "mb_signs", function(e)
	timer.Simple(0, function()
		if not IsValid(e) or not e:IsScripted() or not e:GetClass():find("shockwave_ent", 1, true) then return end
		local far = tonumber(e.MAX_RANGE)
		if far and far >= 60 then sign(e:GetPos(), MB.BlastSize(far, far * 0.6), IsValid(e.GBOWNER) and e.GBOWNER or e.HBOWNER) end
	end)
end)

---- LVS: guns of planes, tanks and ships have bullets of their own ----

-- What a shell does that doesn't explode.
function MB.ShellHit(pos, n, dir, dmg, att)
	local cat = MB.CatAt(pos, dir)
	if not cat or cat == "sky" then return end
	if dmg < 250 then MB.BulletHit(pos, n, dir, math.min(dmg, 200), cat, dmg >= 60 and "heavy" or dmg >= 20 and "rifle" or "bullet") return end
	if not MB.cvBullets:GetBool() then return end
	local r = math.Clamp(8 + math.sqrt(dmg) * 0.6, 14, 50)
	MB.Cut({ kind = "breach", pos = pos, dir = dir, r = r, depth = r * 2, attacker = att })
end

function MB.WrapLVS()
	local L = LVS
	if not istable(L) or not isfunction(L.FireBullet) or L.mbFire then return end
	L.mbFire = L.FireBullet
	function L:FireBullet(data)
		if not istable(data) or not MB.Allowed() then return L.mbFire(self, data) end
		local d = {}
		for k, v in pairs(data) do d[k] = v end -- guns use the same table for every shot
		local before = data.Callback
		function d.Callback(att, tr, dmg, ...)
			local a
			if before then a = before(att, tr, dmg, ...) end
			if tr.HitWorld and not tr.HitSky and (data.SplashDamage or 0) < 20 then -- an exploding one is heard of anyway
				local pos, n, hurt = tr.HitPos, tr.HitNormal, dmg:GetDamage()
				local dir = tr.Normal
				if not dir or dir:LengthSqr() < 0.5 then dir = (tr.HitPos - tr.StartPos):GetNormalized() end
				local q = pos + dir * 0.3
				if not MB.GoneAt(q.x, q.y, q.z, 0.15) then timer.Simple(0, function() MB.ShellHit(pos, n, dir, hurt, att) end)
				elseif (data.mbOn or 0) < 4 then -- there is a hole here that the bullet doesn't know of
					local out, m = MB.Through(pos, dir, 20000)
					if m then timer.Simple(0, function() MB.ShellHit(out, m, dir, hurt, att) end) else
						timer.Simple(0, function()
							local e = {}
							for k, v in pairs(data) do e[k] = v end
							e.Src, e.Dir, e.Spread, e.SrcEntity, e.mbOn = out, dir, vector_origin, nil, (data.mbOn or 0) + 1
							L:FireBullet(e)
						end)
					end
				end
			end
			return a
		end
		return L.mbFire(self, d)
	end
end
hook.Add("InitPostEntity", "mb_lvs", MB.WrapLVS)
timer.Simple(5, MB.WrapLVS)
if istable(LVS) then MB.WrapLVS() end

---- Crowbars, axes, hammers and swords of other packs ----

local melee = { melee = true, melee2 = true, knife = true }
local names = { { "fist", false }, { "hand", false }, { "sledge", "sledge", 0.55, 12, 9 }, { "hammer", "sledge", 0.45, 10, 8 }, { "pickaxe", "pick", 0.6, 9, 9 }, { "shovel", "shovel", 0.5, 10, 9 }, { "spade", "shovel", 0.5, 10, 9 },
	{ "axe", "pick", 0.4, 8, 7 }, { "crowbar", "pick", 0.3, 7, 5 }, { "knife", "pick", 0.1, 4, 3 }, { "stunstick", "pick", 0.12, 5, 3 } }
local blows = {}
local function blowOf(w)
	local c = w:GetClass()
	local b = blows[c]
	if b ~= nil then return b end
	b = false
	if c:sub(1, 3) ~= "mb_" then
		local low = (c .. " " .. tostring(w.PrintName or "")):lower()
		local hold = (w.GetHoldType and w:GetHoldType() or ""):lower()
		if melee[hold] or c == "weapon_crowbar" or c == "weapon_stunstick" or w.IsMelee == true then
			b = { nil, "pick", 0.22, 6, 5 }
			for _, t in ipairs(names) do if low:find(t[1], 1, true) then b = t[2] and t or false break end end
		end
	end
	blows[c] = b
	return b
end
local function swing(p, w, b)
	if not IsValid(p) or not IsValid(w) or p:GetActiveWeapon() ~= w or not MB.Allowed() or not MB.cvTools:GetBool() then return end
	local src, dir = p:GetShootPos(), p:GetAimVector()
	local tr = util.TraceLine({ start = src, endpos = src + dir * 80, filter = p, mask = MASK_SHOT })
	if tr.HitWorld and not tr.HitSky then MB.ToolHit(b[2], tr.HitPos, tr.HitNormal, dir, b[4], b[5], p, b[3]) end
end
hook.Add("Tick", "mb_melee", function()
	for _, p in player.Iterator() do
		local w = p:GetActiveWeapon()
		local b = IsValid(w) and blowOf(w)
		if b then
			local at = w:GetNextPrimaryFire()
			-- the weapon says when it may strike next: every time that moves on while the button is down, it has struck
			if p.mbSwung == w and at > (p.mbSwungAt or 0) + 0.05 and at > CurTime() and p:KeyDown(IN_ATTACK) and not p:InVehicle() then timer.Simple(0.1, function() swing(p, w, b) end) end
			p.mbSwung, p.mbSwungAt = w, at
		elseif p.mbSwung then p.mbSwung = nil end
	end
end)
