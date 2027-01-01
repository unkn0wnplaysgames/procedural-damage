--[[ Keeps props and ragdolls out of what is left of the map, without the engine's help. At a hole they ignore the map as it came;
     points all over each of their bodies are looked up in ours, and those inside something are pushed out.
     Ragdolls have a body for every limb, each is looked after. The ragdolls of dead NPCs exist only on each player's own
     computer, so this runs there as well. ]]
local abs, min, max, huge = math.abs, math.min, math.max, math.huge

-- All the bodies a thing is made of.
function MB.Bodies(e)
	local n = e:IsRagdoll() and e:GetPhysicsObjectCount() or 1
	if n <= 1 then
		local ph = e:GetPhysicsObject()
		return IsValid(ph) and { ph } or {}
	end
	local out = {}
	for i = 0, n - 1 do
		local ph = e:GetPhysicsObjectNum(i)
		if IsValid(ph) then out[#out + 1] = ph end
	end
	return out
end

-- The box round the real body of a thing. What the engine keeps for it is the box of its model, and our pieces only borrow one.
local function grow(lo, hi, own, a, b)
	local m, x, y, z = own:LocalToWorld((a + b) * 0.5), own:LocalToWorld(Vector(b.x - a.x, 0, 0)), own:LocalToWorld(Vector(0, b.y - a.y, 0)), own:LocalToWorld(Vector(0, 0, b.z - a.z))
	local o = own:LocalToWorld(Vector())
	local sx = (abs(x.x - o.x) + abs(y.x - o.x) + abs(z.x - o.x)) * 0.5
	local sy = (abs(x.y - o.y) + abs(y.y - o.y) + abs(z.y - o.y)) * 0.5
	local sz = (abs(x.z - o.z) + abs(y.z - o.z) + abs(z.z - o.z)) * 0.5
	lo.x, lo.y, lo.z = min(lo.x, m.x - sx), min(lo.y, m.y - sy), min(lo.z, m.z - sz)
	hi.x, hi.y, hi.z = max(hi.x, m.x + sx), max(hi.y, m.y + sy), max(hi.z, m.z + sz)
end
function MB.BodyBox(e, all)
	all = all or MB.Bodies(e)
	local lo, hi = Vector(huge, huge, huge), Vector(-huge, -huge, -huge)
	for _, ph in ipairs(all) do
		local a, b = ph:GetAABB()
		if a and b then grow(lo, hi, #all > 1 and ph or e, a, b) end
	end
	if lo.x > hi.x then return e:WorldSpaceAABB() end
	return lo, hi
end

-- The pieces of map round a thing, remembered until it has moved on or there is a new hole.
local ROOM = 40
local function around(e, lo, hi)
	local k = e.mbRound
	if k and k.cuts == #MB.Cuts and k.world == MB.World and lo.x > k.ax and lo.y > k.ay and lo.z > k.az and hi.x < k.bx and hi.y < k.by and hi.z < k.bz then return k end
	k = { cuts = #MB.Cuts, world = MB.World, ax = lo.x - ROOM, ay = lo.y - ROOM, az = lo.z - ROOM, bx = hi.x + ROOM, by = hi.y + ROOM, bz = hi.z + ROOM }
	local n = 0
	for _, b in ipairs(MB.BrushesIn(MB.World, { k.ax - 30, k.ay - 30, k.az - 30 }, { k.bx + 30, k.by + 30, k.bz + 30 })) do
		local P = MB.Pieces(b)
		for i = 1, #P do
			local p = P[i]
			local c, d = p.mn, p.mx
			if c[1] < k.bx + 30 and d[1] > k.ax - 30 and c[2] < k.by + 30 and d[2] > k.ay - 30 and c[3] < k.bz + 30 and d[3] > k.az - 30 then n = n + 1 k[n] = p end
		end
	end
	e.mbRound = k
	return k
end

local function within(p, x, y, z)
	local a, b = p.mn, p.mx
	if x < a[1] or x > b[1] or y < a[2] or y > b[2] or z < a[3] or z > b[3] then return false end
	for i = 1, #p do
		local f = p[i]
		if f[1] * x + f[2] * y + f[3] * z > f[4] then return false end
	end
	return true
end
local nothing = {} -- the solid outside of the map, where there is no piece to speak of
local function filled(L, x, y, z)
	for i = 1, #L do if within(L[i], x, y, z) then return L[i] end end
	return MB.LeafSolid(MB.World, x, y, z) and not MB.GoneAt(x, y, z, 0.1) and nothing or nil
end

local axes = { { 1, 0, 0 }, { -1, 0, 0 }, { 0, 1, 0 }, { 0, -1, 0 }, { 0, 0, 1 }, { 0, 0, -1 } }
-- The shortest way out for a point inside of something; of two alike the one towards the middle of its own body.
local function wayOut(L, p, x, y, z, mx, my, mz)
	local best, bx, by, bz = huge, 0, 0, 0
	local function try(nx, ny, nz, d)
		local cost = d * (nx * (mx - x) + ny * (my - y) + nz * (mz - z) > 0 and 1 or 3) + 0.2
		if cost < best and d < 26 and not filled(L, x + nx * d, y + ny * d, z + nz * d) then best, bx, by, bz = cost, nx * d, ny * d, nz * d end
	end
	for i = 1, #p do
		local f = p[i]
		try(f[1], f[2], f[3], f[4] - (f[1] * x + f[2] * y + f[3] * z) + 0.05)
	end
	if best > 6 then for d = 2, 24, 3 do
		for i = 1, 6 do local a = axes[i] try(a[1], a[2], a[3], d) end
		if best < d + 3 then break end
	end end
	if best < huge then return bx, by, bz end
end

-- Where a body is looked at, from -1 to 1. A prop has points on all its sides, a limb fewer.
local many, few = {}, {}
for x = -1, 1 do for y = -1, 1 do for z = -1, 1 do
	local n = abs(x) + abs(y) + abs(z)
	if n > 0 then many[#many + 1] = { x, y, z } end
	if n == 3 then few[#few + 1] = { x * 0.8, y * 0.8, z * 0.8 } elseif n == 1 then few[#few + 1] = { x, y, z } end
end end end

local function keepOut(e, own, ph, i, K, dt, limb)
	local a, b = ph:GetAABB()
	if not a then return end
	local o, mid = own:LocalToWorld(Vector()), own:LocalToWorld((a + b) * 0.5)
	local hx, hy, hz = (b.x - a.x) * 0.5, (b.y - a.y) * 0.5, (b.z - a.z) * 0.5
	local X, Y, Z = own:LocalToWorld(Vector(hx, 0, 0)) - o, own:LocalToWorld(Vector(0, hy, 0)) - o, own:LocalToWorld(Vector(0, 0, hz)) - o
	local v = ph:GetVelocity()
	local ax, ay, az = v.x * dt, v.y * dt, v.z * dt
	local rx, ry, rz = abs(X.x) + abs(Y.x) + abs(Z.x) + abs(ax) + 1, abs(X.y) + abs(Y.y) + abs(Z.y) + abs(ay) + 1, abs(X.z) + abs(Y.z) + abs(Z.z) + abs(az) + 1
	-- what this body can touch
	local L, n = {}, 0
	local mx, my, mz = mid.x, mid.y, mid.z
	for j = 1, #K do
		local p = K[j]
		local c, d = p.mn, p.mx
		if c[1] < mx + rx + 26 and d[1] > mx - rx - 26 and c[2] < my + ry + 26 and d[2] > my - ry - 26 and c[3] < mz + rz + 26 and d[3] > mz - rz - 26 then n = n + 1 L[n] = p end
	end
	local changed = false
	-- a quick limb must not get through a thin wall between two looks
	if limb and v:LengthSqr() > 150 * 150 then
		K.list = K.list or { { pieces = K } }
		local f, nx, ny, nz, stuck = MB.Sweep(mx, my, mz, mx + ax * 1.5, my + ay * 1.5, mz + az * 1.5, 0, 0, 0, 0, 0, 0, K.list)
		if f < 1 and not stuck then
			local into = v.x * nx + v.y * ny + v.z * nz
			if into < 0 then
				v = Vector(v.x - nx * into * 1.15, v.y - ny * into * 1.15, v.z - nz * into * 1.15)
				ax, ay, az, changed = v.x * dt, v.y * dt, v.z * dt, true
			end
		end
	end
	local S = limb and few or many
	local px, py, pz, deep, hits, tx, ty, tz = 0, 0, 0, 0, 0, 0, 0, 0
	for j = 1, #S do
		local s = S[j]
		local x = mx + X.x * s[1] + Y.x * s[2] + Z.x * s[3] + ax
		local y = my + X.y * s[1] + Y.y * s[2] + Z.y * s[3] + ay
		local z = mz + X.z * s[1] + Y.z * s[2] + Z.z * s[3] + az
		local p = filled(L, x, y, z)
		if p then
			local ox, oy, oz = wayOut(L, p, x, y, z, mx, my, mz)
			if ox then
				local d = math.sqrt(ox * ox + oy * oy + oz * oz)
				ox, oy, oz = ox / d, oy / d, oz / d
				hits = hits + 1
				px, py, pz, deep = px + ox, py + oy, pz + oz, max(deep, d)
				local qx, qy, qz = x - mx, y - my, z - mz
				tx, ty, tz = tx + qy * oz - qz * oy, ty + qz * ox - qx * oz, tz + qx * oy - qy * ox
			end
		end
	end
	if hits == 0 then
		if changed then ph:SetVelocityInstantaneous(v) end
		return
	end
	local out = Vector(px, py, pz):GetNormalized()
	if out:LengthSqr() < 0.5 then out = Vector(0, 0, 1) end
	local into = v:Dot(out)
	if into < 0 then v = v - out * into * (into < -120 and (limb and 1.1 or 1.25) or 1) end
	local side = v - out * v:Dot(out)
	v = v - side * min(dt * 6, 0.5) -- rubs along it
	if deep > 1.5 then v = v + out * max(min(deep * (limb and 9 or 5), limb and 110 or 60) - v:Dot(out), 0) end
	ph:SetVelocityInstantaneous(v)
	local spin = ph:GetAngleVelocity() * (1 - min(dt * (limb and 8 or 5), 0.5))
	if not limb then -- the joints turn limbs by themselves
		local size = max((b - a):Length() * 0.5, 4)
		spin = spin + ph:WorldToLocalVector(Vector(tx, ty, tz) * (1 / hits / size) * min(abs(into) + 10, 80) / size * 57.3 * 0.4)
	end
	ph:SetAngleVelocityInstantaneous(spin)
	return out.z > 0.7 and v:Length() < 14 and spin:Length() < (limb and 60 or 25), v:Length() < (limb and 20 or 14)
end

-- Got under the ground after all: back to where it was last all right. Returns true if it had to be.
function MB.BringBack(e)
	local back = e.mbFreePos
	if not back or MB.World == nil then return false end
	local lo, hi = MB.BodyBox(e)
	local x, y, z = (lo.x + hi.x) * 0.5, (lo.y + hi.y) * 0.5, (lo.z + hi.z) * 0.5
	if not MB.SolidAt(x, y, z) and not (MB.LeafSolid(MB.World, x, y, z) and not MB.GoneAt(x, y, z, 0.1)) then return false end
	if e:GetPos():DistToSqr(back) > 400 * 400 then return false end
	e:SetPos(back)
	local ph = e:GetPhysicsObject()
	if IsValid(ph) then ph:SetVelocityInstantaneous(Vector()) ph:SetAngleVelocityInstantaneous(Vector()) end
	e.mbSunk = nil
	return true
end

-- Once a tick for each thing at a hole.
function MB.KeepOut(e, dt)
	local all = MB.Bodies(e)
	local awake
	for i = 1, #all do if not all[i]:IsAsleep() and all[i]:IsMotionEnabled() then awake = true break end end
	if not awake then return end
	local lo, hi = MB.BodyBox(e, all)
	local K = around(e, lo, hi)
	local limb = #all > 1
	local held, calm = 0, 0
	local sunk, fx, fy, fz, free = nil, 0, 0, 0, 0
	for i = 1, #all do
		local ph = all[i]
		if ph:IsMotionEnabled() then
			local own = limb and ph or e
			local rests, slow = keepOut(e, own, ph, i, K, dt, limb)
			local a, b = ph:GetAABB()
			if a then
				local m = own:LocalToWorld((a + b) * 0.5)
				if filled(K, m.x, m.y, m.z) then sunk = sunk or {} sunk[#sunk + 1] = { ph, m, min(b.x - a.x, b.y - a.y, b.z - a.z) * 0.5 }
				else
					fx, fy, fz, free = fx + m.x, fy + m.y, fz + m.z, free + 1
					if not limb then e.mbFreeAt, e.mbFreePos = m, e:GetPos() end
				end
			end
			if rests then held = held + 1 end
			if slow or limb and ph:GetVelocity():LengthSqr() < 20 * 20 then calm = calm + 1 end
		end
	end
	-- Something that got right inside a wall all the same comes back to where the rest of it is, or where it was last all right.
	e.mbSunk = sunk and (e.mbSunk or 0) + dt or nil
	if not limb and (e.mbSunk or 0) > 0.35 and MB.BringBack(e) then return end
	if sunk then
		local home = free > 0 and Vector(fx / free, fy / free, fz / free) or e.mbFreeAt
		if home then
			for _, s in ipairs(sunk) do
				local m = s[2]
				local to = home - m
				local far = to:Length()
				local ox, oy, oz = wayOut(K, filled(K, m.x, m.y, m.z) or nothing, m.x, m.y, m.z, home.x, home.y, home.z)
				if ox and ox * ox + oy * oy + oz * oz < 12 * 12 then -- hardly in: the short way
					local out = Vector(ox, oy, oz)
					local d = out:Length()
					out = out / d
					local v = s[1]:GetVelocity()
					s[1]:SetVelocityInstantaneous(v + out * max(min((d + s[3]) * 14, 200) - v:Dot(out), 0))
				elseif far > 1 and far < 300 then s[1]:SetVelocityInstantaneous(to * (min(far * 8, 260) / far)) end
			end
			calm = 0
		end
	end
	-- lies still: let it sleep, all of it at once
	local rest
	if sunk then rest = false elseif limb then rest = held >= 2 and calm == #all else rest = held == 1 end
	e.mbRest = rest and (e.mbRest or 0) + dt or nil
	if (e.mbRest or 0) > 0.6 then
		e.mbRest = nil
		for i = 1, #all do all[i]:Sleep() end
	end
end

if SERVER then return end

---- Ragdolls that only exist on this computer ----

local dolls, when = {}, 0
hook.Add("CreateClientsideRagdoll", "mb_dolls", function(_, doll)
	if not IsValid(doll) then return end
	doll:SetCustomCollisionCheck(true)
	dolls[#dolls + 1] = doll
end)
hook.Add("ShouldCollide", "mb_dolls", function(a, b)
	if a.mbNear and b:IsWorld() or b.mbNear and a:IsWorld() then return false end
end)
hook.Add("Think", "mb_dolls", function()
	if #dolls == 0 then return end
	local W = MB.World
	local now, dt = CurTime(), FrameTime()
	if dt <= 0 then return end
	local look = now >= when
	if look then when = now + 0.03 end
	for i = #dolls, 1, -1 do
		local e = dolls[i]
		if not IsValid(e) then table.remove(dolls, i)
		elseif W and W.goneCount and (W.goneCount > 0 or e.mbNear) then
			if look then
				local lo, hi = MB.BodyBox(e)
				local v = e:GetVelocity() * 0.07
				local hole = MB.GoneInBox(lo.x - 20 + min(v.x, 0), lo.y - 20 + min(v.y, 0), lo.z - 20 + min(v.z, 0), hi.x + 20 + max(v.x, 0), hi.y + 20 + max(v.y, 0), hi.z + 20 + max(v.z, 0))
				if hole then e.mbNearAt = now end
				local on = hole or e.mbNear and now - (e.mbNearAt or 0) < 1.5 or nil
				if on ~= e.mbNear then
					e.mbNear = on
					e:CollisionRulesChanged()
					for _, ph in ipairs(MB.Bodies(e)) do ph:Wake() end
				end
			end
			if e.mbNear then MB.KeepOut(e, min(dt, 0.04)) end
		end
	end
end)
