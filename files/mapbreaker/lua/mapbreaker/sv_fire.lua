--[[ Fire. It sits on surfaces as a number of burning spots. Each spreads over the wall, up it fastest, and eats into what it sits on;
     the holes it leaves are ordinary ones, so what it has weakened cracks and comes down like anything else. ]]
util.AddNetworkString("mb_fire")
util.AddNetworkString("mb_fireout")
local max, min, rand = math.max, math.min, math.Rand

-- What has been in the fire for long has lost most of its strength: 1 is sound, 0.15 is about to go (sv_stress asks).
local char, CELL = {}, 112
local function cell(x, y, z) return math.floor(x / CELL) * 67108864 + math.floor(y / CELL) * 8192 + math.floor(z / CELL) end
function MB.Charred(x, y, z)
	local h = char[cell(x, y, z)]
	return h and math.max(1 / (1 + h / 22), 0.15) or 1
end

-- How well each material burns. Stone doesn't, but what is in a building does, and the heat cracks the walls.
local burns = { wood = 1, plaster = 0.8, tile = 0.4, brick = 0.45, concrete = 0.4 }
MB.Burns = burns

local spots, count, nextId = {}, 0, 0 -- id -> spot
local order = {} -- the same, one after the other
local ash = {} -- where it has burnt already, by place
local GAP = 46 -- distance between two spots
local eaten = {} -- where it burnt through last
local fallen, downAt = {}, 0 -- which walls gave way, and when
local turn, biteAt, hurtAt, lookAt = 0, 0, 0, 0

local function key(p) return math.floor(p.x / GAP + 0.5) .. " " .. math.floor(p.y / GAP + 0.5) .. " " .. math.floor(p.z / GAP + 0.5) end
local function trace(a, b) return util.TraceLine({ start = a, endpos = b, mask = MASK_SOLID_BRUSHONLY }) end

local function write(s)
	net.WriteUInt(s.id, 16)
	net.WriteVector(s.pos) net.WriteNormal(s.n)
	net.WriteFloat(s.born) net.WriteFloat(s.die)
	net.WriteFloat(s.size)
	net.WriteBool(s.cat == "wood")
end
function MB.SendFires(ply)
	for _, s in ipairs(order) do net.Start("mb_fire") write(s) net.Send(ply) end
end

local function out(s)
	if not spots[s.id] then return end
	spots[s.id] = nil
	for i, o in ipairs(order) do if o == s then table.remove(order, i) break end end
	count = count - 1
	net.Start("mb_fireout") net.WriteUInt(s.id, 16) net.Broadcast()
end
function MB.ForgetFire() char, ash, eaten, fallen = {}, {}, {}, {} end -- everything is whole again
function MB.Fires() return order end
function MB.DouseFires(pos, r)
	for i = #order, 1, -1 do
		local s = order[i]
		if not pos or s.pos:DistToSqr(pos) < r * r then out(s) end
	end
	if not pos then ash, eaten = {}, {} end
end

-- Streets and the ground outside don't burn, floors of a building do.
local function ground(pos, n, cat)
	if n.z < 0.7 or cat == "wood" then return false end
	for d = 6, 54, 12 do if not MB.SolidAt(pos.x, pos.y, pos.z - d) then return false end end
	local up = trace(pos + n * 4, pos + Vector(0, 0, 600))
	return not up.Hit or up.HitSky
end

--[[ Sets a surface on fire. o: liquid = burning fuel, which burns on anything for a while; att = who did it; size (1 is normal);
     left = how many times it may spread from here (through wood it always does). ]]
function MB.Ignite(pos, n, o)
	o = o or {}
	if not MB.cvFire:GetBool() or not MB.Allowed() or count >= MB.cvMaxFires:GetInt() then return end
	local cat = MB.CatAt(pos, -n)
	if not cat or cat == "sky" then return end
	local b = burns[cat]
	if b and ground(pos, n, cat) then b = nil end
	if not b and not o.liquid then return end
	local k, now = key(pos), CurTime()
	if (ash[k] or 0) > now and not o.liquid then return end
	for _, s in ipairs(order) do if s.pos:DistToSqr(pos) < (GAP * 0.8) ^ 2 and s.n:Dot(n) > 0.3 then return end end
	if bit.band(util.PointContents(pos + n * 2), CONTENTS_WATER) ~= 0 then return end
	if hook.Run("MapBreakerCanBurn", pos, n, cat, o.att) == false then return end
	nextId = nextId % 65535 + 1
	local life = b and rand(26, 40) * (cat == "wood" and 1.25 or 1) or rand(9, 15)
	local s = { id = nextId, pos = pos, n = n, cat = cat, burn = b or 0, size = (o.size or 1) * rand(0.8, 1.2), born = now, die = now + life, att = o.att, heat = 0, left = o.left or 25, spread = now + rand(2.5, 5), seat = now + 1 }
	spots[s.id], order[#order + 1] = s, s
	count = count + 1
	ash[k] = s.die + 50
	net.Start("mb_fire") write(s) net.Broadcast()
	return s
end

-- Burning fuel splashes over everything round a place.
function MB.Splash(pos, n, att, r)
	r = r or 90
	local from = pos + n * 10
	MB.Ignite(pos, n, { liquid = true, att = att, size = 1.3 })
	for i = 1, 11 do
		local d = VectorRand()
		d = d + n * 0.15 - Vector(0, 0, 0.45)
		d:Normalize()
		local tr = trace(from, from + d * r * rand(0.6, 1.1))
		if tr.HitWorld and not tr.StartSolid and not tr.HitSky then MB.Ignite(tr.HitPos, tr.HitNormal, { liquid = true, att = att }) end
	end
end

local function axes(n)
	local u = n:Cross(math.abs(n.z) < 0.9 and vector_up or Vector(1, 0, 0))
	u:Normalize()
	return u, u:Cross(n)
end

-- One more spot next to this one: along the wall, round a corner, or onto whatever is in the way.
local function spread(s)
	if s.left <= 0 then return end
	local o = { att = s.att, left = s.cat == "wood" and s.left or s.left - 1 }
	local u, v = axes(s.n)
	local a = rand(0, 6.283)
	local d = u * math.cos(a) + v * math.sin(a)
	if d.z < -0.3 and math.random() < 0.7 then d = d * -1 end -- flames climb
	local from, far = s.pos + s.n * 10, GAP * rand(1, 1.5)
	local tr = trace(from, from + d * far)
	if tr.StartSolid or tr.HitSky then return end
	if tr.HitWorld then return MB.Ignite(tr.HitPos, tr.HitNormal, o) end
	local to = from + d * far
	tr = trace(to, to - s.n * 26)
	if tr.HitWorld and not tr.StartSolid and not tr.HitSky then return MB.Ignite(tr.HitPos, tr.HitNormal, o) end
	-- hot air under a ceiling, or the other side of a hole
	if math.random() < 0.5 then
		tr = trace(from, from + (s.n + VectorRand() * 0.8 + Vector(0, 0, 0.5)) * 130)
		if tr.HitWorld and not tr.StartSolid and not tr.HitSky then return MB.Ignite(tr.HitPos, tr.HitNormal, o) end
	end
end

-- What it sat on is gone: it sits down on what is behind, or falls with it. False when there is nothing left to burn.
local function seat(s)
	local p = s.pos - s.n * 1.5
	if MB.SolidAt(p.x, p.y, p.z, 0.5) then return true end
	local tr = trace(s.pos + s.n * 4, s.pos - s.n * 30)
	if not tr.HitWorld or tr.StartSolid or tr.HitSky then tr = trace(s.pos + s.n * 6, s.pos + s.n * 6 - Vector(0, 0, 500)) end
	if not tr.HitWorld or tr.StartSolid or tr.HitSky then return false end
	for _, o in ipairs(order) do if o ~= s and o.pos:DistToSqr(tr.HitPos) < (GAP * 0.5) ^ 2 then return false end end
	local cat = MB.CatAt(tr.HitPos, -tr.HitNormal)
	if not cat then return false end
	s.pos, s.n, s.cat = tr.HitPos, tr.HitNormal, cat
	s.burn = not ground(s.pos, s.n, cat) and burns[cat] or 0
	net.Start("mb_fire") write(s) net.Broadcast()
	return true
end

-- The hottest spot burns through what it sits on. One at a time over the whole map, and only when nothing else is being broken.
local function bite(now)
	if MB.Waiting() > 0 or #MB.Cuts > MB.cvMax:GetInt() * 0.7 then return end
	-- it eats on where it has been eating already, and low down, where the building stands on it
	local best, most = nil, 0
	for _, s in ipairs(order) do
		if s.heat > 9 then
			local v = s.heat - (s.bites or 0) * 4
			for _, b in ipairs(eaten) do
				if b:DistToSqr(s.pos) < 120 * 120 then v = v + 7 + math.Clamp((b.z - s.pos.z) / 20, -3, 3) break end
			end
			if v > most then best, most = s, v end
		end
	end
	if not best then return end
	table.insert(eaten, 1, best.pos)
	eaten[9] = nil
	biteAt = now + 0.9
	best.heat = 0
	best.bites = (best.bites or 0) + 1
	local q = best.pos - best.n * 4
	local r = rand(26, 38) * (0.7 + 0.5 * best.burn) * min(1 / MB.Charred(q.x, q.y, q.z) ^ 0.5, 2.2) -- the longer it has burnt here, the more goes at once
	MB.Cut({ kind = "burn", pos = best.pos, dir = -best.n, r = r, depth = r * 0.8, attacker = IsValid(best.att) and best.att or nil, pass = 99 })
	if best.bites >= 2 and best.cat ~= "wood" then best.die = min(best.die, now + 6) end
end

-- Walls and floors that have been in it too long give way.
local function buckle(now)
	downAt = now + 3.5
	if not MB.cvCollapse:GetBool() or MB.Waiting() > 0 then return end
	for _ = 1, 6 do
		local s = order[math.random(#order)]
		local p = s.pos - s.n * 4
		if s.burn > 0 and now - s.born > 10 and MB.Charred(p.x, p.y, p.z) < 0.34 then
			local _, b = MB.CatAt(s.pos, -s.n)
			if b and (fallen[b] or 0) < now then
				fallen[b] = now + 25
				if MB.BurnDown(b, s.pos, IsValid(s.att) and s.att or nil) then downAt = now + rand(6, 10) return end
			end
		end
	end
end

local function hurt()
	for _, p in player.Iterator() do
		if p:Alive() and p:GetMoveType() ~= MOVETYPE_NOCLIP then
			local a = p:WorldSpaceCenter()
			for _, s in ipairs(order) do
				if CurTime() - s.born > 1 and a:DistToSqr(s.pos + s.n * 14) < 48 * 48 and not trace(a, s.pos + s.n * 6).Hit then
					local d = DamageInfo()
					d:SetDamage(4) d:SetDamageType(DMG_BURN) d:SetDamagePosition(s.pos)
					d:SetAttacker(IsValid(s.att) and s.att or game.GetWorld()) d:SetInflictor(game.GetWorld())
					p:TakeDamageInfo(d)
					break
				end
			end
		end
	end
	-- wooden things standing in it catch fire, a few at a time
	local s = order[math.random(#order)]
	for _, e in ipairs(s and ents.FindInSphere(s.pos + s.n * 16, 40) or {}) do
		if e:GetClass():find("^prop_physics") and not MB.Living(e) and not e:IsOnFire() and e:GetMaterialType() == MAT_WOOD then e:Ignite(rand(12, 20), 0) break end
	end
end

-- Anything burning sets what it touches alight: props, people, the fires of a map, other addons' fires.
local sides = { Vector(0, 0, -1), Vector(0, 0, 1), Vector(1, 0, 0), Vector(-1, 0, 0), Vector(0, 1, 0), Vector(0, -1, 0) }
local function others()
	local n = 0
	for _, c in ipairs({ "entityflame", "env_fire", "vfire" }) do
		for _, e in ipairs(ents.FindByClass(c)) do
			n = n + 1
			if n > 24 then return end
			local par = e:GetParent()
			if math.random() < 0.14 and not (c == "env_fire" and e:GetInternalVariable("m_bEnabled") == false) and not (IsValid(par) and MB.Living(par)) then
				local at = IsValid(par) and par:WorldSpaceCenter() or e:GetPos() + Vector(0, 0, 8)
				local d = sides[math.random(6)]
				local tr = trace(at, at + d * ((IsValid(par) and par:BoundingRadius() or 8) + 22))
				if tr.HitWorld and not tr.StartSolid and not tr.HitSky then MB.Ignite(tr.HitPos, tr.HitNormal, { left = 8 }) end
			end
		end
	end
end

hook.Add("Think", "mb_fire", function()
	local now = CurTime()
	if lookAt < now and MB.cvFire:GetBool() and MB.Allowed() then lookAt = now + 1 others() end
	if count == 0 then return end
	if not MB.cvFire:GetBool() or not MB.cvOn:GetBool() then MB.DouseFires() return end
	-- one spot per tick is plenty
	turn = turn % #order + 1
	local s = order[turn]
	local dt = min(now - (s.seen or now), 3)
	s.seen = now
	if now > s.die then out(s) return end
	if s.seat < now then
		s.seat = now + 1
		if not seat(s) then out(s) return end
	end
	s.heat = s.heat + dt * (0.5 + s.burn) * rand(0.7, 1.1)
	if s.burn == 0 then s.heat = 0 else
		local p = s.pos - s.n * 4
		local c = cell(p.x, p.y, p.z)
		char[c] = (char[c] or 0) + dt * (0.5 + s.burn * 0.6)
	end
	if s.spread < now and now < s.die - 4 then
		s.spread = now + rand(2.2, 4.5) / (0.35 + s.burn) / MB.cvFireSpeed:GetFloat()
		spread(s)
	end
	if biteAt < now then bite(now) end
	if downAt < now then buckle(now) end
	if #order > 0 and hurtAt < now then hurtAt = now + 0.5 hurt() end
end)

-- Explosions leave fires behind.
hook.Add("MapBreakerCut", "mb_fire", function(cut, _, att)
	if cut.kind ~= "blast" or cut.r < 20 or not MB.cvFire:GetBool() or not MB.cvFireBlasts:GetBool() then return end
	local pos, n = Vector(cut.x, cut.y, cut.z), Vector(-cut.dx, -cut.dy, -cut.dz)
	local u, v = axes(n)
	local a = rand(0, 6.283)
	timer.Simple(rand(0.1, 0.5), function()
		for i = 0, 1 do
			local from = pos + (u * math.cos(a + i * 3) + v * math.sin(a + i * 3)) * cut.r * 1.35 + n * 8
			local tr = trace(from, from - n * 24)
			if tr.HitWorld and not tr.StartSolid and not tr.HitSky then
				local cat = MB.CatAt(tr.HitPos, -tr.HitNormal)
				if math.random() < (burns[cat] or 0) ^ 2 * 0.6 then MB.Ignite(tr.HitPos, tr.HitNormal, { att = att, left = 4 }) end
			end
		end
	end)
end)

hook.Add("PostCleanupMap", "mb_fire", function() MB.DouseFires() end)
concommand.Add("mb_fire_out", function(ply)
	if IsValid(ply) and not ply:IsAdmin() then return end
	MB.DouseFires()
end)
