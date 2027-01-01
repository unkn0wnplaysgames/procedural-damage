-- Decides when and where the map breaks.
util.AddNetworkString("mb_cut")
util.AddNetworkString("mb_chip")

local function q(v, s) return math.Round(v * s) / s end
local queue = {}

MB.Quiet = false
function MB.Allowed() return MB.World and MB.Ready and MB.cvOn:GetBool() end

-- Somebody swings or blows something up and nothing breaks: say why, now and then.
function MB.WhyNot(ply, tool)
	local why
	if MB.Failed then why = "This map can't be broken: its file couldn't be read. Try another map."
	elseif not MB.World or not MB.Ready then why = "Still getting this map ready, try again in a moment."
	elseif not MB.cvOn:GetBool() then why = "Map destruction is switched off. Turn it on under Utilities > Procedural Damage > Server."
	elseif tool and not MB.cvTools:GetBool() then why = "Hand tools are switched off. Turn them on under Utilities > Procedural Damage > Server."
	elseif #MB.Cuts + #queue >= MB.cvMax:GetInt() then why = "The map has as many holes as the settings allow. Repair it, or raise \"Most holes\"." end
	if not why then return end
	if IsValid(ply) and ply:IsPlayer() and (ply.mbToldAt or 0) < CurTime() then
		ply.mbToldAt = CurTime() + 12
		ply:ChatPrint("[Procedural Damage] " .. why)
	end
	return why
end

-- How far it is to the other side of a wall, if that is near and out in the open.
local function through(pos, dir, most)
	for d = 2, most, 2 do
		local x, y, z = pos.x + dir.x * d, pos.y + dir.y * d, pos.z + dir.z * d
		if not MB.SolidAt(x, y, z) then
			if MB.LeafSolid(MB.World, x, y, z) and not MB.GoneAt(x, y, z, 0.1) then return nil, d end
			return d
		end
	end
end

-- Should the game ever stall again, data/mapbreaker_slow.txt says what was being done.
local notes = 0
function MB.Slow(what, spent)
	notes = notes + 1
	if notes > 200 then return end
	file.Append("mapbreaker_slow.txt", os.date("%d %b %H:%M:%S ") .. game.GetMap() .. " " .. what .. (spent and " " .. math.floor(spent * 1000) .. " ms" or "") .. ", holes " .. #MB.Cuts .. ", waiting " .. #queue .. "\n")
end

--[[ Make a hole. o = { kind, pos, dir (into the wall), r, depth, attacker }. ]]
function MB.Cut(o)
	if not MB.Allowed() or #MB.Cuts + #queue >= MB.cvMax:GetInt() then return end
	if hook.Run("MapBreakerCanCut", o) == false then return end
	local dir, nextWall = o.dir:GetNormalized(), nil
	if dir:LengthSqr() < 0.5 then dir = Vector(0, 0, -1) end
	local exact = o.kind == "snap" or o.kind == "laser" or o.kind == "fail"
	local k = (MB.IsBullet[o.kind] or exact) and 1 or MB.cvPower:GetFloat()
	local deep = o.depth * k * (exact and 1 or MB.cvDepth:GetFloat())
	if not MB.IsBullet[o.kind] and not exact then -- nearly through? Then all the way, and wide enough to be of use
		local cat = MB.CatAt(o.pos, dir)
		local fit = cat and cat ~= "dirt" and MB.Fit(o.kind, cat)
		if fit then
			local th = through(o.pos, dir, math.min(deep * fit.d * 1.6, 110))
			if th then
				deep = math.max(deep, (th + 3) / 0.72 / fit.d)
				-- what is left of the blow hits the next wall
				local pass = o.pass or 0
				if pass < MB.cvWalls:GetInt() then
					local gap = (o.kind == "blast" or o.kind == "breach" or o.kind == "smash") and math.Clamp(o.r * k * 7, 200, 450) or 110
					local from = o.pos + dir * (th + 1)
					local tr = util.TraceLine({ start = from, endpos = from + dir * gap, mask = MASK_SOLID_BRUSHONLY })
					if tr.HitWorld and not tr.StartSolid and not tr.HitSky then
						local left = 0.92 - 0.35 * tr.HitPos:Distance(from) / gap
						nextWall = { kind = o.kind, pos = tr.HitPos, dir = dir, r = o.r * left, depth = o.depth * left, attacker = o.attacker, pass = pass + 1 }
					end
				end
			end
		end
	end
	queue[#queue + 1] = {
		x = q(o.pos.x, 8), y = q(o.pos.y, 8), z = q(o.pos.z, 8), dx = q(dir.x, 1024), dy = q(dir.y, 1024), dz = q(dir.z, 1024),
		r = q(math.Clamp(o.r * k, 2, 260), 8), depth = q(math.Clamp(deep, 3, 320), 8), seed = o.seed or math.random(1, 2 ^ 30), kind = o.kind, att = o.attacker }
	if nextWall then MB.Cut(nextWall) end
end

--[[ A laser cut along a straight line from a to b on a surface with normal n: a thin slot right through the wall. ]]
-- How deep a line has to go to get through. True as well if it can't: solid all the way down.
MB.LaserBack = 40
function MB.LaserDeep(a, b, n)
	local dir, deep, solid = -n, 0, false
	if not MB.World then return MB.LaserBack, false end
	local count = math.max(math.ceil(a:Distance(b) / 4), 2) -- the ends often lie in slots that are there already
	for i = 0, count do
		local open, void = through(LerpVector(i / count, a, b), dir, 300)
		deep = math.max(deep, open or void or MB.LaserBack)
		if not open and not void then solid = true end
	end
	return deep, solid
end
function MB.LaserCut(a, b, n, att, deep, wait)
	if MB.WhyNot(att, true) then return end
	local dir = -n
	dir = Vector(q(dir.x, 1024), q(dir.y, 1024), q(dir.z, 1024))
	local along, mid = b - a, (a + b) * 0.5
	local len = along:Length()
	deep = deep or MB.LaserDeep(a, b, n)
	local ux, uy, uz, vx, vy, vz = MB.CSG.Basis(dir.x, dir.y, dir.z)
	local ang = math.atan2(along.x * vx + along.y * vy + along.z * vz, along.x * ux + along.y * uy + along.z * uz) % (2 * math.pi)
	MB.Cut({ kind = "laser", pos = mid, dir = dir, r = len / 2 + 1, depth = deep + 8, seed = math.floor(ang * 1e6) + (wait and MB.LaserWait or 0), attacker = att })
end

-- A whole part comes loose: list = { x, y, z, volume of each solid, one after the other }, last = what held it longest.
function MB.DropPart(list, last, att, burnt)
	local lo, hi = { math.huge, math.huge, math.huge }, { -math.huge, -math.huge, -math.huge }
	for i = 1, #list, 4 do for k = 1, 3 do lo[k], hi[k] = math.min(lo[k], list[i + k - 1]), math.max(hi[k], list[i + k - 1]) end end
	local r = math.Clamp(math.max(hi[1] - lo[1], hi[2] - lo[2], hi[3] - lo[3]) / 2, 8, 200)
	queue[#queue + 1] = { x = q((lo[1] + hi[1]) / 2, 8), y = q((lo[2] + hi[2]) / 2, 8), z = q((lo[3] + hi[3]) / 2, 8), dx = 0, dy = 0, dz = -1, r = q(r, 8), depth = q(r, 8),
		seed = math.random(1, 2 ^ 30), kind = "drop", list = list, last = last, att = att, burnt = burnt }
end
function MB.Waiting() return #queue end

-- One or a few holes per tick keeps the server smooth however much is going off.
-- When the game falls behind it runs several ticks in a row, so the pause after a piece of work is in real time:
-- however much goes off at once, the game keeps most of every second for itself.
local free, age = 0, 0
local births = {} -- pieces that came loose and have no body yet
local function bear(budget)
	local t = SysTime()
	while births[1] do
		local d = births[1]
		d.tries = (d.tries or 0) + 1
		local wait
		ProtectedCall(function() wait = MB.SpawnChunk(d[1], d[2], d.tries > 25 or budget == math.huge) == true end) -- one that fails doesn't take the others with it
		if wait then return end
		table.remove(births, 1)
		if SysTime() - t > budget then return end
	end
end
hook.Add("Tick", "mb_queue", function()
	if #queue == 0 and #births == 0 and not MB.Cutting() or not MB.World then return end
	local t = SysTime()
	if births[1] and not MB.Cutting() then
		bear(0.004)
		if births[1] then return end
	end
	if t < free then return end
	while (MB.Cutting() or #queue > 0) and SysTime() - t < 0.006 do
		if MB.Cutting() then
			age = age + 1
			if not MB.CutStep(math.min(0.005 + age * 0.0005, 0.01)) then break end
			continue
		end
		local cut = table.remove(queue, 1)
		local att = cut.att
		cut.att = nil
		age = 0
		local before = #MB.Drops
		MB.CutStart(cut, function(broken, changed, lo, hi)
		if changed then MB.NativeSet(changed) end
		if broken and (next(broken) or cut.kind == "snap" or cut.ends) then
			net.Start("mb_cut")
			net.WriteUInt(#MB.Cuts, 14)
			MB.WriteCut(cut)
			net.Broadcast()
			if cut.kind ~= "snap" and lo then MB.CollisionsChanged(changed, lo, hi) end
			for i = before + 1, #MB.Drops do births[#births + 1] = { MB.Drops[i], att } end
			bear(0.003)
			hook.Run("MapBreakerCut", cut, broken, att)
		else
			MB.Cuts[#MB.Cuts] = nil
		end
		end)
	end
	local spent = SysTime() - t
	free = SysTime() + (MB.Cutting() and 0.008 or math.Clamp(spent * 2.5, 0.01, 0.4))
	if spent > 0.05 then MB.Slow("cut", spent) end
end)

function MB.WriteCut(c)
	net.WriteFloat(c.x) net.WriteFloat(c.y) net.WriteFloat(c.z)
	net.WriteFloat(c.dx) net.WriteFloat(c.dy) net.WriteFloat(c.dz)
	net.WriteFloat(c.r) net.WriteFloat(c.depth)
	net.WriteUInt(c.seed, 31) net.WriteUInt(MB.KindID[c.kind], 5)
	if c.kind == "drop" then
		net.WriteUInt(#c.list / 4, 11)
		for i = 1, #c.list do net.WriteFloat(c.list[i]) end
	end
end

local function chip(pos, n, cat, size)
	net.Start("mb_chip", true)
	net.WriteVector(pos) net.WriteNormal(n) net.WriteString(cat) net.WriteUInt(math.Clamp(size, 1, 15), 4)
	net.SendPVS(pos)
end
MB.Chip = chip

-- Damage adds up in small patches of wall
local wear = {}
local function wearAt(pos, size, add)
	local k = math.floor(pos.x / size) .. "," .. math.floor(pos.y / size) .. "," .. math.floor(pos.z / size) .. "," .. size
	wear[k] = (wear[k] or 0) + add
	return wear[k], k
end

--[[ gun: "bullet", "rifle", "heavy" or "shot". th: how thick the wall is here, when the bullet comes out of the other side. ]]
function MB.BulletHit(pos, n, dir, dmg, cat, gun, th)
	if not MB.cvBullets:GetBool() or not MB.Allowed() then return end
	gun = gun or "bullet"
	local G, hp = MB.Guns[gun], MB.Mats[cat].hp
	if hp == math.huge then return end
	local w, k = wearAt(pos, gun == "shot" and 26 or 18, dmg)
	if w < hp * G.hp then return end
	wear[k] = nil
	local fit = MB.Fit(gun, cat)
	local big = math.Clamp(math.sqrt(dmg / G.ref), 0.75, 1.8)
	local r, depth = G.r * big, G.d * big
	local slant = -dir:Dot(n)
	if gun ~= "shot" and slant < 0.3 and cat ~= "glass" then -- skims along the surface: a long, shallow scrape
		MB.Cut({ kind = "gouge", pos = pos, dir = ((dir + n * slant):GetNormalized() - n * 0.07):GetNormalized(), r = r * 0.8, depth = math.Clamp(depth * 1.4, 10, 26) })
		return
	end
	if th and th < 26 then depth = math.max(depth, (th + 2) / 0.8 / fit.d) end -- a clean way through
	MB.Cut({ kind = gun, pos = pos, dir = gun == "shot" and -n or (dir - n * 0.25):GetNormalized(), r = r, depth = depth })
	-- it comes out wider than it went in
	if th and th > 5 and gun ~= "shot" and cat ~= "dirt" then MB.Cut({ kind = "exit", pos = pos + dir * th, dir = -dir, r = r * 1.5, depth = math.min(r * 1.5, th * 0.6) }) end
end

--[[ One swing or push of a hand tool. Tough stuff takes several. Returns the material and whether it did anything. ]]
function MB.ToolHit(kind, pos, n, dir, r, depth, att, strength)
	if MB.WhyNot(att, true) then return end
	local cat = MB.CatAt(pos, dir) or MB.CatAt(pos, -n)
	if not cat then return end
	local m = MB.Kinds[kind][cat] or 0
	if m < 0.2 then chip(pos, n, cat, 1) return cat, false end
	chip(pos, n, cat, 4)
	local w, k = wearAt(pos, 32, (strength or 1) * m)
	if w >= 0.95 then
		wear[k] = nil
		MB.Cut({ kind = kind, pos = pos, dir = (dir - n * 1.5):GetNormalized(), r = r, depth = depth, attacker = att })
	end
	return cat, true
end

--[[ A blow on a bare bar, pipe or stud. Steel takes a few, copper and plastic hardly one. ]]
local bars, barPower = {}, { laser = 1.3, sledge = 0.5, torch = 1.3, drill = 0.5, pick = 0.45, shovel = 0.2, bullet = 1, rifle = 1, heavy = 1.4, shot = 1 }
function MB.BarHit(bar, kind, strength, dir, att)
	if not MB.Allowed() then return end
	if MB.IsBullet[kind] and not MB.cvBullets:GetBool() or not MB.IsBullet[kind] and not MB.cvTools:GetBool() then return end
	local wood = bar.kind.mat == "stud"
	bars[bar.key] = (bars[bar.key] or 0) + strength * (barPower[kind] or 0.4)
	chip(bar.pos, -dir, wood and "wood" or "metal", 4)
	if bars[bar.key] < bar.kind.tough then return end
	bars[bar.key] = nil
	MB.Cut({ kind = "snap", pos = bar.pos, dir = dir, r = 5, depth = 5, attacker = att })
end

local pushers = { func_door = true, func_door_rotating = true, prop_door_rotating = true, func_breakable = true, func_breakable_surf = true, func_brush = true, func_wall = true, func_wall_toggle = true, func_lod = true, func_physbox = true, func_movelinear = true, func_tracktrain = false }

-- Doors and other moving bits of the map aren't part of it, so they are blown off whole.
local function blastEnts(pos, r, dir, att)
	for _, e in ipairs(ents.FindInSphere(pos, r)) do
		local c = e:GetClass()
		if MB.IsPane(e) then
			if not e.mbShattered then local p = e:NearestPoint(pos) MB.BreakPane(e, p, (p - pos):GetNormalized(), 2) end
		elseif pushers[c] then
			local mid = e:NearestPoint(pos)
			local power = 1 - mid:Distance(pos) / r
			if c == "func_breakable" or c == "func_breakable_surf" or c == "func_physbox" then
				e:Fire("Break")
			elseif c == "prop_door_rotating" and power > 0.1 and not e.mbGone then
				e.mbGone = true
				local d = ents.Create("prop_physics")
				d:SetModel(e:GetModel()) d:SetPos(e:GetPos()) d:SetAngles(e:GetAngles()) d:SetSkin(e:GetSkin() or 0)
				e:Fire("Open")
				e:SetNoDraw(true) e:SetNotSolid(true)
				d:Spawn()
				local ph = d:GetPhysicsObject()
				if IsValid(ph) then ph:SetVelocity(((d:WorldSpaceCenter() - pos):GetNormalized() + dir * 0.5) * 500 * (0.4 + power)) ph:AddAngleVelocity(VectorRand() * 200) end
				SafeRemoveEntityDelayed(d, 60)
			elseif power > 0.35 and not e.mbGone and e:GetSolid() ~= SOLID_NONE and not e:IsEFlagSet(EFL_KEEP_ON_RECREATE_ENTITIES) then
				local s = e:OBBMaxs() - e:OBBMins()
				if math.max(s.x, s.y, s.z) < r * 4 then
					e.mbGone = true
					e:SetNoDraw(true) e:SetNotSolid(true)
					chip(mid, -dir, "metal", 15)
				end
			end
		end
	end
end

-- Surfaces round an explosion. Each one that is close enough gets its own hole.
local around = {}
for i = 0, 25 do
	local z = 1 - 2 * (i + 0.5) / 26
	local a, r = i * 2.39996, math.sqrt(1 - z * z)
	around[i + 1] = Vector(math.cos(a) * r, math.sin(a) * r, z)
end

--[[ An explosion. r: reach in units. kind: "blast" or "breach". Doesn't hurt anybody, that's up to you.
     wide, deep: what the charge is like. Slow powder heaves wide and shallow, plastic explosive and shaped charges bite deep. ]]
function MB.Blast(pos, r, att, kind, wide, deep)
	if not MB.Allowed() then return end
	kind = kind or "blast"
	blastEnts(pos, r * 1.5, vector_origin, att)
	wide, deep = wide or 1, deep or 0.95
	MB.PropBlast(pos, r, kind, att, deep)
	local hits = {}
	for _, d in ipairs(around) do
		local tr = util.TraceLine({ start = pos, endpos = pos + d * r * 0.8, mask = MASK_SOLID_BRUSHONLY })
		if tr.HitWorld and not tr.StartSolid and not tr.HitSky then hits[#hits + 1] = { tr.HitPos:Distance(pos), tr.HitPos, tr.HitNormal } end
	end
	table.sort(hits, function(a, b) return a[1] < b[1] end)
	local seen = {}
	for _, h in ipairs(hits) do
		-- nearest point of that surface, once per surface
		local n = h[3]
		local d = (pos - h[2]):Dot(n)
		local new = d > -1
		for _, s in ipairs(seen) do if s[1]:Dot(n) > 0.8 and math.abs(s[2] - n:Dot(h[2])) < 14 then new = false break end end
		if new and #seen < 6 then
			seen[#seen + 1] = { n, n:Dot(h[2]) }
			local at = pos - n * d
			local c = util.TraceLine({ start = pos, endpos = at - n * 4, mask = MASK_SOLID_BRUSHONLY })
			if c.HitWorld and not c.StartSolid then at = c.HitPos else at = h[2] end
			local f = math.Clamp(1 - math.max(d, 0) / (r * 0.95), 0, 1)
			local size = r * 0.62 * math.sqrt(f) * (#seen > 1 and 0.75 or 1)
			-- right up against the wall it goes deep, from a distance it only strips the surface
			local touch = 0.35 + 0.8 * math.Clamp(1 - math.max(d - 6, 0) / (r * 0.4), 0, 1)
			if size > 8 then MB.Cut({ kind = kind, pos = at, dir = -n, r = size * wide, depth = size * deep * touch * (n.z > 0.7 and 0.75 or 1), attacker = att }) end
		end
	end
	-- bars that were bare already fly off
	local near = r * 0.5
	if MB.GoneInBox(pos.x - near, pos.y - near, pos.z - near, pos.x + near, pos.y + near, pos.z + near) then MB.Cut({ kind = "snap", pos = pos, dir = vector_up, r = near, depth = near, attacker = att }) end
	if #hits == 0 then -- buried, or stuck in a wall
		MB.Cut({ kind = kind, pos = pos, dir = Vector(0, 0, -1), r = r * 0.55, depth = r * 0.5, attacker = att })
	end
end

function MB.Explode(pos, r, dmg, att, inf, kind, wide, deep)
	MB.Quiet = true -- so none of this is taken for a second explosion
	local e = EffectData()
	e:SetOrigin(pos) e:SetScale(1) e:SetMagnitude(1) e:SetRadius(r)
	util.Effect(r > 110 and "HelicopterMegaBomb" or "Explosion", e, true, true)
	if r > 110 then util.Effect("Explosion", e, true, true) end
	util.ScreenShake(pos, r > 110 and 14 or 8, 40, 1.4, r * 9)
	sound.Play("ambient/explosions/explode_" .. math.random(1, 9) .. ".wav", pos, r > 110 and 120 or 105, math.random(90, 105))
	util.BlastDamage(IsValid(inf) and inf or game.GetWorld(), IsValid(att) and att or game.GetWorld(), pos, r * 2, dmg)
	MB.Quiet = false
	MB.WhyNot(att)
	MB.Blast(pos, r, att, kind, wide, deep)
end

-- Our own explosives and tools leave NPCs, ragdolls and turrets alone (mb_hurt_npcs 1 changes that).
hook.Add("EntityTakeDamage", "mb_spare", function(e, d)
	if not MB.Quiet or MB.cvNPC:GetBool() then return end
	if MB.Living(e) then return true end
end)

---- Everybody else's explosions ----

local lastBlast = {}
local function foreign(pos, r, att, wide, deep, near)
	if MB.Quiet or not MB.cvBlasts:GetBool() or not MB.Allowed() then return end
	local now = CurTime()
	for i = #lastBlast, 1, -1 do -- one bang often reports itself in several ways
		local ago = now - lastBlast[i][1]
		if ago > 0.5 then table.remove(lastBlast, i)
		elseif lastBlast[i][2]:DistToSqr(pos) < (near or 60) ^ 2 and (near or ago < 0.15) then return end
	end
	lastBlast[#lastBlast + 1] = { now, pos }
	MB.Blast(pos, math.Clamp(r, 30, 320), att, nil, wide, deep)
	return true
end
MB.Foreign = foreign

-- How big a hole goes with the damage and reach somebody gave his explosion. Bunker busters and the like get what they deserve.
function MB.BlastSize(r, dmg)
	local size = math.Clamp(r * 0.45, 40, 90) * math.Clamp(math.sqrt(dmg / 100), 0.5, 2.6)
	if r > 600 and dmg > 300 then size = math.max(size, math.Clamp(r * 0.2, 150, 320) * math.Clamp(math.sqrt(dmg / 1500), 0.5, 1)) end
	return size
end
MB.InBlast = false

MB.BlastDamage = MB.BlastDamage or util.BlastDamage
function util.BlastDamage(inf, att, pos, r, dmg, ...)
	if dmg and dmg >= 20 then
		foreign(pos, MB.BlastSize(r, dmg), att)
		if IsValid(inf) then inf.mbBlew = true end
	end
	local was = MB.InBlast
	MB.InBlast = true
	local ok, a = pcall(MB.BlastDamage, inf, att, pos, r, dmg, ...)
	MB.InBlast = was
	if not ok then error(a, 2) end
	return a
end
MB.BlastDamageInfo = MB.BlastDamageInfo or util.BlastDamageInfo
function util.BlastDamageInfo(info, pos, r, ...)
	local dmg = info:GetDamage()
	if dmg >= 20 then
		foreign(pos, MB.BlastSize(r, dmg), info:GetAttacker())
		local inf = info:GetInflictor()
		if IsValid(inf) then inf.mbBlew = true end
	end
	local was = MB.InBlast
	MB.InBlast = true
	local ok, a = pcall(MB.BlastDamageInfo, info, pos, r, ...)
	MB.InBlast = was
	if not ok then error(a, 2) end
	return a
end

local bombs = { npc_grenade_frag = 85, grenade_ar2 = 70, rpg_missile = 100, npc_satchel = 100, npc_tripmine = 100, grenade_helicopter = 110, crossbow_bolt = false, npc_grenade_bugbait = false, combine_mine = 80, grenade_hand = 85, npc_contactgrenade = 70 }
-- hand grenades mostly throw splinters, rockets punch a narrow deep hole
local styles = { npc_grenade_frag = { 0.9, 0.5 }, grenade_hand = { 0.9, 0.5 }, npc_contactgrenade = { 0.9, 0.5 }, grenade_ar2 = { 0.8, 0.7 }, rpg_missile = { 0.7, 1.35 }, npc_satchel = { 1, 1 }, npc_tripmine = { 0.9, 1 } }
local clearing = false
hook.Add("PreCleanupMap", "mb_clear", function() clearing = true end)
function MB.Clearing() return clearing end
hook.Add("ShutDown", "mb_clear", function() clearing = true end)
hook.Add("EntityRemoved", "mb_bombs", function(e, full)
	local r = bombs[e:GetClass()]
	if not r or clearing or full then return end
	-- removed with undo or the remover tool isn't an explosion: those have the entity's effect or nobody near it dying
	if e.mbNoBlast then return end
	local s = styles[e:GetClass()] or {}
	foreign(e:WorldSpaceCenter(), r, e:GetOwner(), s[1], s[2])
end)
hook.Add("CanUndo", "mb_bombs", function(_, u) for _, e in pairs(u.Entities or {}) do if IsValid(e) then e.mbNoBlast = true end end end)
hook.Add("CanTool", "mb_bombs", function(_, tr, tool) if tool == "remover" and IsValid(tr.Entity) then tr.Entity.mbNoBlast = true end end)
hook.Add("AcceptInput", "mb_bombs", function(e, input)
	if e:GetClass() == "env_explosion" and input:lower() == "explode" then
		local kv = e:GetKeyValues()
		foreign(e:GetPos(), math.Clamp(math.sqrt(tonumber(kv.iMagnitude or kv.imagnitude) or 100) * 8, 30, 260), e:GetOwner())
	end
end)
hook.Add("PropBreak", "mb_bombs", function(ply, prop)
	if not IsValid(prop) then return end
	local dmg = prop:GetInternalVariable("m_explodeDamage") or 0
	if dmg > 0 then foreign(prop:WorldSpaceCenter(), math.Clamp(math.sqrt(dmg) * 9, 60, 200), ply) end
end)

---- Heavy things at speed ----

local function crash(e, data)
	if not MB.cvProps:GetBool() or not MB.Allowed() then return end
	local hit = data.HitEntity
	if IsValid(hit) and not hit.mbShattered and MB.IsPane(hit) then
		local speed, mass, at, vel = data.Speed, IsValid(data.PhysObject) and data.PhysObject:GetMass() or 1, data.HitPos, data.OurOldVelocity:GetNormalized()
		timer.Simple(0, function() if IsValid(hit) then MB.PaneCrash(hit, speed, mass, at, vel) end end)
		return
	end
	if not hit:IsWorld() and not hit.mbSolid then return end -- our copies of the walls count as well
	local ph = data.PhysObject
	if not IsValid(ph) then return end
	local car = MB.IsCar(e)
	local mass = math.min(ph:GetMass(), car and 20000 or 5000)
	local into = math.abs(data.OurOldVelocity:Dot(data.HitNormal))
	local punch = mass * into
	-- vehicles get through at town speed; but landing hard on their wheels is no crash
	local floor = data.HitNormal.z < -0.6
	if into < (car and (floor and 700 or 260) or 380) or punch < (car and 90000 or 130000) or CurTime() < (e.mbCrash or 0) then return end
	e.mbCrash = CurTime() + 0.12
	local size = math.Clamp((punch / 130000) ^ 0.4 * 22, 18, math.max(e:BoundingRadius() * 1.25, 24))
	-- as wide as the thing itself, as deep as its speed drives it
	local body = math.Clamp(e:BoundingRadius(), 10, 160)
	local wide = math.min(size, body * 1.15)
	local mid
	if car then -- as big as its front, so that all of it gets through, and not just the corner that hit first
		local s = e:OBBMaxs() - e:OBBMins()
		local t = { s.x, s.y, s.z }
		table.sort(t)
		size = size * 1.6
		wide = math.min(size, math.Clamp(t[2] * 0.6, 34, 150))
		mid = e:WorldSpaceCenter()
	end
	local deep = math.Clamp(size * (size / wide) * 0.7 * math.Clamp(into / 700, 0.7, 2), 8, wide * 2.2)
	local pos, n, vel, ang = data.HitPos, data.HitNormal, data.OurOldVelocity, data.OurOldAngularVelocity
	timer.Simple(0, function() -- never change the world from inside a collision
		if mid and n.z > -0.6 then
			local tr = util.TraceLine({ start = mid, endpos = mid + n * (body + 60), mask = MASK_SOLID_BRUSHONLY })
			if tr.HitWorld and not tr.StartSolid and not tr.HitSky and tr.HitNormal:Dot(n) < -0.7 then pos = LerpVector(0.75, pos, tr.HitPos) pos = pos - n * (pos - tr.HitPos):Dot(n) end
		end
		local cat = MB.CatAt(pos, n)
		if not cat or (MB.Kinds.smash[cat] or 0) < 0.2 then return end
		-- if it's through, it keeps most of its speed
		MB.Cut({ kind = "smash", pos = pos, dir = n, r = wide, depth = deep })
		if IsValid(e) and IsValid(ph) and n.z > -0.6 then ph:SetVelocity(vel * (car and 0.85 or 0.7)) ph:SetAngleVelocity(ang * 0.6) end
	end)
end
hook.Add("OnEntityCreated", "mb_crash", function(e)
	timer.Simple(0, function()
		if not IsValid(e) or e.mbWatch or e:IsPlayer() or e:IsNPC() or e:IsWeapon() or e:GetClass() == "mb_solid" or e:GetClass() == "mb_chunk" then return end
		if e:GetMoveType() == MOVETYPE_VPHYSICS or e:IsVehicle() then
			e.mbWatch = true
			e:AddCallback("PhysicsCollide", crash)
		elseif e:IsScripted() then -- some vehicles and bombs only get their body later
			timer.Simple(1, function()
				if IsValid(e) and not e.mbWatch and e:GetMoveType() == MOVETYPE_VPHYSICS then e.mbWatch = true e:AddCallback("PhysicsCollide", crash) end
			end)
		end
	end)
end)

function MB.Repair(pos, r)
	MB.FinishCut()
	bear(math.huge)
	MB.MendPanes(pos, r)
	MB.DouseFires(pos, r)
	MB.ForgetFire()
	local keep = {}
	for _, c in ipairs(MB.Cuts) do
		if pos and Vector(c.x, c.y, c.z):DistToSqr(pos) > r * r then keep[#keep + 1] = c end
	end
	if #keep == #MB.Cuts then return false end
	queue, wear, bars = {}, {}, {}
	local before = {}
	for i, d in ipairs(MB.Drops) do MB.DropCenter(d) before[i] = d end
	MB.Reset()
	MB.ClearSolids()
	MB.ClearStress()
	local W = MB.World
	local all = {}
	for _, c in ipairs(keep) do local _, changed = MB.ApplyCut(c) for b in pairs(changed or {}) do all[b] = true end end
	MB.NativeSet(all)
	for _, d in ipairs(MB.KeepChunks(before)) do MB.SpawnChunk(d) end
	MB.SendAll()
	timer.Simple(0, function() -- nobody should end up inside of a mended wall
		for _, p in player.Iterator() do
			local a, b = p:GetHull()
			local at = p:GetPos()
			local function free(v) return not util.TraceHull({ start = v, endpos = v, mins = a, maxs = b, filter = p, mask = MASK_PLAYERSOLID }).StartSolid end
			if p:Alive() and p:GetMoveType() == MOVETYPE_WALK and not p:InVehicle() and not free(at) then
				local done
				for d = 24, 400, 24 do
					for i = 0, 7 do
						local v = at + Vector(math.cos(i * 0.785) * d, math.sin(i * 0.785) * d, 4)
						if util.IsInWorld(v) and free(v) then p:SetPos(v) done = true break end
					end
					if done then break end
				end
				if not done then local s = hook.Run("PlayerSelectSpawn", p) if IsValid(s) then p:SetPos(s:GetPos()) end end
			end
		end
	end)
	return true
end

hook.Add("PostCleanupMap", "mb_clear", function()
	clearing = false
	queue, wear, bars = {}, {}, {}
	if #MB.Cuts > 0 then MB.ClearSolids() MB.Repair() end
end)

concommand.Add("mb_repair_all", function(ply)
	if IsValid(ply) and not ply:IsAdmin() then return end
	MB.Repair()
end)

function MB.BreakDoor(e, pos, dir)
	if e.mbGone then return end
	if e:GetClass() == "prop_door_rotating" then
		e.mbGone = true
		local d = ents.Create("prop_physics")
		d:SetModel(e:GetModel()) d:SetPos(e:GetPos()) d:SetAngles(e:GetAngles()) d:SetSkin(e:GetSkin() or 0)
		e:Fire("Unlock") e:Fire("Open") e:SetNoDraw(true) e:SetNotSolid(true)
		d:Spawn()
		local ph = d:GetPhysicsObject()
		if IsValid(ph) then ph:ApplyForceOffset(dir * ph:GetMass() * 260, pos) end
		SafeRemoveEntityDelayed(d, 60)
	else e:Fire("Unlock") e:Fire("Open") end
end
