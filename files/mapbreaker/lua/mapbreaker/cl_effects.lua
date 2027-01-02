-- Chunks, dust, sparks and noise.
local CSG = MB.CSG
local cvD = CreateClientConVar("mb_rubble", "180", true, false, "Most bits of rubble lying around", 0, 600)
local rand, min, max, abs = math.Rand, math.min, math.max, math.abs
local gibs = {}

local sounds = {
	concrete = { "physics/concrete/concrete_break2.wav", "physics/concrete/concrete_break3.wav" },
	plaster = { "physics/plaster/ceilingtile_break1.wav", "physics/plaster/ceilingtile_break2.wav" },
	wood = { "physics/wood/wood_box_break1.wav", "physics/wood/wood_box_break2.wav" },
	metal = { "physics/metal/metal_box_break1.wav", "physics/metal/metal_box_break2.wav" },
	glass = { "physics/glass/glass_sheet_break1.wav", "physics/glass/glass_sheet_break2.wav", "physics/glass/glass_sheet_break3.wav" },
	dirt = { "physics/concrete/rock_impact_hard1.wav", "physics/concrete/rock_impact_hard2.wav", "physics/concrete/rock_impact_hard3.wav" },
}
local taps = {
	concrete = { "physics/concrete/concrete_impact_hard1.wav", "physics/concrete/concrete_impact_hard2.wav", "physics/concrete/concrete_impact_hard3.wav" },
	plaster = { "physics/plaster/drywall_impact_hard1.wav", "physics/plaster/drywall_impact_hard2.wav", "physics/plaster/drywall_impact_hard3.wav" },
	wood = { "physics/wood/wood_box_impact_hard1.wav", "physics/wood/wood_box_impact_hard2.wav", "physics/wood/wood_box_impact_hard3.wav" },
	metal = { "physics/metal/metal_solid_impact_hard1.wav", "physics/metal/metal_solid_impact_hard4.wav", "physics/metal/metal_solid_impact_hard5.wav" },
	glass = { "physics/glass/glass_sheet_impact_hard1.wav", "physics/glass/glass_sheet_impact_hard2.wav", "physics/glass/glass_sheet_impact_hard3.wav" },
	dirt = { "player/footsteps/dirt1.wav", "player/footsteps/dirt2.wav", "player/footsteps/dirt3.wav", "player/footsteps/dirt4.wav" },
}
local function pick(t) return t[math.random(#t)] end
local function kindOf(cat) return (MB.Mats[cat] or MB.Mats.concrete).snd end

local function lit(pos)
	local c = render.GetLightColor(pos)
	local k = max(MB.Gamma(c.x), MB.Gamma(c.y), MB.Gamma(c.z), 0.16)
	return min(k, 1)
end

local function dust(pos, dir, size, cat, amount)
	local e = ParticleEmitter(pos)
	if not e then return end
	local c = (MB.Mats[cat] or MB.Mats.concrete).dust
	local k = lit(pos + dir * 12)
	for _ = 1, amount do
		local p = e:Add("particle/smokesprites_000" .. math.random(1, 9), pos + VectorRand() * size * 0.4)
		if p then
			p:SetVelocity(dir * rand(0.4, 3) * size + VectorRand() * size * 1.1)
			p:SetDieTime(rand(1.1, 3.2) * (0.6 + min(size / 60, 1)))
			p:SetStartAlpha(rand(70, 130)) p:SetEndAlpha(0)
			p:SetStartSize(size * rand(0.15, 0.4)) p:SetEndSize(size * rand(0.9, 1.7))
			p:SetRoll(rand(0, 360)) p:SetRollDelta(rand(-0.5, 0.5))
			p:SetAirResistance(130) p:SetGravity(Vector(0, 0, rand(-30, 6)))
			local j = rand(0.85, 1.1) * k
			p:SetColor(min(c[1] * j, 255), min(c[2] * j, 255), min(c[3] * j, 255))
		end
	end
	local fleck = cat == "wood" and "effects/fleck_wood" or cat == "glass" and "effects/fleck_glass" or cat == "tile" and "effects/fleck_tile" or "effects/fleck_cement"
	for _ = 1, amount * 1.5 do
		local p = e:Add(fleck .. math.random(1, 2), pos + VectorRand() * size * 0.3)
		if p then
			p:SetVelocity(dir * rand(60, 260) + VectorRand() * 130)
			p:SetDieTime(rand(0.8, 2)) p:SetStartAlpha(255) p:SetEndAlpha(0)
			p:SetStartSize(rand(0.6, 2.2)) p:SetEndSize(0.4)
			p:SetRoll(rand(0, 360)) p:SetRollDelta(rand(-9, 9))
			p:SetGravity(Vector(0, 0, -600)) p:SetCollide(true) p:SetBounce(0.35)
			local j = 0.8 * k
			p:SetColor(c[1] * j, c[2] * j, c[3] * j)
		end
	end
	e:Finish()
end

local function sparks(pos, dir, n)
	local e = ParticleEmitter(pos)
	if not e then return end
	for _ = 1, n do
		local p = e:Add("effects/spark", pos)
		if p then
			p:SetVelocity(dir * rand(40, 240) + VectorRand() * 150)
			p:SetDieTime(rand(0.25, 0.9)) p:SetStartAlpha(255) p:SetEndAlpha(0)
			p:SetStartSize(rand(0.7, 1.8)) p:SetEndSize(0) p:SetStartLength(rand(3, 9)) p:SetEndLength(1)
			p:SetGravity(Vector(0, 0, -500)) p:SetCollide(true) p:SetBounce(0.5)
			p:SetColor(255, 200, 130)
		end
	end
	e:Finish()
end
MB.Dust, MB.Sparks, MB.Lit = dust, sparks, lit

---- Collapses: heavy things come down ----

-- Slow, soft clouds. ring: how fast it rolls away over the ground.
local function cloud(pos, size, cat, n, ring, long, thick)
	local e = ParticleEmitter(pos)
	if not e then return end
	local c = (MB.Mats[cat] or MB.Mats.concrete).dust
	local k = lit(pos + Vector(0, 0, 14))
	n = math.ceil(n * MB.Ease())
	local turn = rand(0, 6.28)
	for i = 1, n do
		local a = turn + i / n * 6.283 + rand(-0.3, 0.3)
		local out = Vector(math.cos(a), math.sin(a), 0)
		local p = e:Add("particle/smokesprites_000" .. math.random(1, 9), pos + out * size * rand(0.1, 0.5) + Vector(0, 0, rand(0, size * 0.25)))
		if p then
			p:SetVelocity(out * ring * rand(0.5, 1.2) + Vector(0, 0, rand(0.1, 0.45) * max(ring, 30)))
			p:SetDieTime(long * rand(0.6, 1.2))
			p:SetStartAlpha(thick * rand(0.7, 1.2)) p:SetEndAlpha(0)
			p:SetStartSize(size * rand(0.2, 0.4)) p:SetEndSize(min(size * rand(1, 1.8), 260))
			p:SetRoll(rand(0, 360)) p:SetRollDelta(rand(-0.25, 0.25))
			p:SetAirResistance(70) p:SetGravity(Vector(0, 0, rand(-8, 4)))
			p:SetCollide(ring > 0) p:SetBounce(0)
			local j = rand(0.82, 1.08) * k
			p:SetColor(min(c[1] * j, 255), min(c[2] * j, 255), min(c[3] * j, 255))
		end
	end
	e:Finish()
end
local heavy = {
	stone = { "physics/concrete/boulder_impact_hard1.wav", "physics/concrete/boulder_impact_hard2.wav", "physics/concrete/boulder_impact_hard3.wav", "physics/concrete/boulder_impact_hard4.wav" },
	wood = { "physics/wood/wood_crate_break1.wav", "physics/wood/wood_crate_break2.wav", "physics/wood/wood_crate_break3.wav", "physics/wood/wood_plank_break1.wav" },
	metal = { "physics/metal/metal_large_debris1.wav", "physics/metal/metal_large_debris2.wav" },
}
local apart = { stone = { "physics/concrete/concrete_break2.wav", "physics/concrete/concrete_break3.wav", "ambient/machines/wall_crash1.wav" }, wood = { "physics/wood/wood_plank_break2.wav", "physics/wood/wood_plank_break3.wav", "physics/wood/wood_crate_break5.wav" }, metal = heavy.metal }
local slides = { "ambient/levels/dog_v_strider/dvs_rockslide.wav", "ambient/levels/outland/ol01_rock_crash.wav", "ambient/intro/debris01.wav", "ambient/intro/debris02.wav" }
local function stuff(cat) return cat == "wood" and "wood" or cat == "metal" and "metal" or "stone" end

-- Something big hits the ground (the server says so), or breaks up there.
local fell -- the last part of a building that came down
net.Receive("mb_thud", function()
	local pos, size, speed, cat, broke = net.ReadVector(), net.ReadUInt(8), net.ReadUInt(10), net.ReadString(), net.ReadBool()
	local far = pos:Distance(EyePos())
	if far > 5000 or not MB.Mats[cat] then return end
	local k = math.Clamp(speed / 400, 0.3, 1.5)
	local list = heavy[stuff(cat)]
	sound.Play(list[math.random(#list)], pos, math.Clamp(68 + size * 0.5, 70, 98), math.Clamp(122 - size * 0.7, 62, 118) + math.random(-5, 5), math.Clamp(k * (0.35 + size / 50), 0.2, 1))
	if broke then
		local l = apart[stuff(cat)]
		sound.Play(l[math.random(#l)], pos, 88, math.random(78, 96), 1)
	end
	if far < 1800 then util.ScreenShake(pos, math.Clamp(size * k * 0.09, 0.3, 7), 7, 0.35 + size * 0.008, 250 + size * 14) end
	if far > 3500 then return end
	cloud(pos, size * (broke and 1.15 or 0.8), cat, math.Clamp(size / 3, 3, 13) * (broke and 1.3 or 0.7), (40 + size * 1.6) * k, broke and 3.6 or 2, broke and 105 or 70)
	if fell and fell.till > CurTime() and not fell.rolled and far < 4500 and pos:DistToSqr(fell.pos) < (600 + fell.size * 5) ^ 2 then
		-- the first of a big part to hit the ground pushes the dust out in front of it
		fell.rolled = true
		local s = math.Clamp(fell.size * 0.8, 45, 130)
		if fell.cat ~= "metal" then
			cloud(pos, s, fell.cat, 20, 330 + s * 2, 5.5, 95)
			cloud(pos + Vector(0, 0, s * 0.6), s * 1.5, fell.cat, 7, 60, 10, 60)
		end
		sound.Play("ambient/machines/wall_crash1.wav", pos, 100, math.random(62, 74), 1)
		util.ScreenShake(pos, 4 + s * 0.06, 8, 1.3, 900 + s * 12)
	end
	if broke and size > 26 and cat ~= "metal" then cloud(pos + Vector(0, 0, size * 0.5), size * 2, cat, 4, 14, 8, 42) end -- hangs in the air for a while
	if far < 2200 then
		for _ = 1, math.Clamp(size / 4, 2, 12) * (broke and 2 or 0.6) do
			local v = VectorRand() * (60 + 110 * k)
			v.z = math.abs(v.z) * 0.9
			MB.LooseGib(pos + VectorRand() * size * 0.25 + Vector(0, 0, 3), MB.GibSize(math.Clamp(size * 0.09, 1, 4)), cat, v)
		end
	end
end)

-- A whole part of a building begins to go.
net.Receive("mb_fall", function()
	local pos, size, cat = net.ReadVector(), net.ReadFloat(), net.ReadString()
	local far = pos:Distance(EyePos())
	if far > 6000 or not MB.Mats[cat] then return end
	local k = math.Clamp(size / 60, 0.25, 1)
	if size > 28 then fell = { pos = pos, size = size, cat = cat, till = CurTime() + 6 } end
	if cat ~= "metal" and far < 4500 then cloud(pos, min(size, 110), cat, 5 + 5 * k, 0, 2.6, 75) end -- bursts out of the cracks as it lets go
	if stuff(cat) == "stone" then sound.Play(slides[math.random(#slides)], pos, 78 + 18 * k, math.random(84, 100), 0.45 + 0.5 * k)
	else sound.Play(heavy[stuff(cat)][1], pos, 92, math.random(62, 78), 1) end
	if size > 30 then sound.Play("ambient/levels/caves/rumble" .. math.random(1, 3) .. ".wav", pos, 90, math.random(85, 105), 0.5 + 0.4 * k) end
	if far < 2200 then util.ScreenShake(pos, 1 + 3 * k, 12, 1.6, 500 + 900 * k) end
end)

-- On the way down a slab trails dust and crumbs.
function MB.Falling(e)
	local d, now = e.mbDrop, CurTime()
	if not d or d.vol < 6000 or now < (e.mbTrailAt or 0) then return end
	local p, was = e:GetPos(), e.mbWas
	local dt = now - (e.mbWasAt or now)
	e.mbWas, e.mbWasAt, e.mbTrailAt = p, now, now + 0.09 / MB.Ease()
	if not was or dt <= 0 or dt > 0.5 or was.z - p.z < 110 * dt or not e.mbLo or p:DistToSqr(EyePos()) > 2600 * 2600 then return end
	local lo, hi = e.mbLo, e.mbHi
	local at = e:LocalToWorld(Vector(rand(lo.x, hi.x), rand(lo.y, hi.y), rand(lo.z, hi.z)))
	local size = min(d.vol ^ (1 / 3), 70)
	if d.cat ~= "metal" then cloud(at, size * 0.55, d.cat, 2, 0, 1.9, 60) end
	if math.random() < 0.6 then MB.LooseGib(at, MB.GibSize(1.8), d.cat, (p - was) * (0.6 / dt) + VectorRand() * 25) end
end

---- Rubble: real pieces of the wall, thrown about ----

-- A handful of shapes per material is made once and shared, in many sizes.
local shapes = {}
local function shapeOf(cat)
	local t = shapes[cat]
	if not t then t = {} shapes[cat] = t end
	local i = math.random(7)
	if not t[i] then
		local m = MB.InsideFor(cat)
		local tint = m.tint or { 1, 1, 1 }
		local C = Color(255 * tint[1], 255 * tint[2], 255 * tint[3])
		local R, T = MB.Shape.Rubble(cat, i), {}
		for k = 1, #R, 3 do
			for j, v in ipairs({ R[k], R[k + 1], R[k + 2] }) do T[k + j - 1] = { pos = Vector(v[1], v[2], v[3]), normal = Vector(v[4], v[5], v[6]), u = v[7], v = v[8], color = C } end
			local p, q, r = T[k], T[k + 1], T[k + 2]
			if (q.pos - p.pos):Cross(r.pos - p.pos):Dot(p.normal) > 0 then T[k + 1], T[k + 2] = r, q end -- the engine wants them clockwise
		end
		local me = Mesh(m.flash)
		me:BuildFromTriangles(T)
		t[i] = { mesh = me, mat = m.flash }
	end
	return t[i]
end

local flat = { plaster = 0.35, tile = 0.25, wood = 0.2, metal = 0.16, glass = 0.12, brick = 0.55 }
local function addGib(pos, size, cat, vel, glow)
	local most = cvD:GetInt() * MB.Ease()
	if most == 0 or size < 0.25 then return end
	while #gibs >= most do table.remove(gibs, 1) end
	local sh = shapeOf(cat)
	gibs[#gibs + 1] = { mesh = sh.mesh, mat = sh.mat, pos = pos, ang = Angle(rand(0, 360), rand(0, 360), rand(0, 360)), vel = vel, spin = Angle(rand(-420, 420), rand(-420, 420), rand(-420, 420)), size = size,
		sx = rand(0.85, 1.15) * size, sy = rand(0.8, 1.2) * size, sz = rand(0.8, 1.2) * size, rest = max(size * (flat[cat] or 0.6), 0.2), die = CurTime() + rand(40, 75) * (size < 1.2 and 0.5 or 1), cat = cat, glow = glow }
end

-- Mostly crumbs, some fist-sized lumps, now and then a bigger one.
local function sizeOf(most)
	local k = math.random()
	return max(0.35, most * (0.1 + 0.9 * k * k * k))
end

-- Fills the place of a solid that broke with rubble and sends it flying.
local function burst(piece, cat, from, dir, speed, count, most, glow)
	local x, y, z = CSG.Center(piece)
	local c = Vector(x, y, z)
	for _ = 1, count do
		local p = c
		for _ = 1, 4 do
			local q = Vector(rand(piece.mn[1], piece.mx[1]), rand(piece.mn[2], piece.mx[2]), rand(piece.mn[3], piece.mx[3]))
			if CSG.Contains(piece, q.x, q.y, q.z, 0) then p = q break end
		end
		local s = sizeOf(most)
		local out = p - from
		out:Normalize()
		local v = speed * rand(0.35, 1.15) * (1.25 - 0.5 * s / most) -- small bits fly farthest
		addGib(p, s, cat, (dir * rand(0.3, 1) + out * 0.45 + VectorRand() * 0.45) * v + Vector(0, 0, rand(10, 80)), glow)
	end
end

local last = 0
hook.Add("Think", "mb_gibs", function()
	local now = CurTime()
	local dt = min(now - last, 0.05)
	last = now
	if dt <= 0 or #gibs == 0 or not MB.World or not MB.World.cats then return end
	for i = #gibs, 1, -1 do
		local g = gibs[i]
		if now > g.die then table.remove(gibs, i)
		elseif not g.still then
			g.vel.z = g.vel.z - 600 * dt
			local a, b = g.pos, g.pos + g.vel * dt
			local len = g.vel:Length() * dt
			local d = len > 0.001 and (b - a) / len or Vector(0, 0, -1)
			local e = b + d * g.rest
			local f, nx, ny, nz, stuck = MB.Sweep(a.x, a.y, a.z, e.x, e.y, e.z)
			if f < 1 and not stuck then
				local n = Vector(nx, ny, nz)
				local into = g.vel:Dot(n)
				g.pos = a + (e - a) * f - d * g.rest * 0.98
				if into < 0 then
					if into < -160 and (g.tap or 0) < now and g.size > 1.6 and (g.taps or 0) < 3 then
						g.taps = (g.taps or 0) + 1
						g.tap = now + 0.25
						sound.Play(pick(taps[kindOf(g.cat)]), g.pos, 65, math.Clamp(135 - g.size * 5, 90, 130) + math.random(-8, 8), min(-into / 900, 0.45))
					end
					g.vel = (g.vel - n * into * 1.32) * 0.68
					g.spin = g.spin * 0.6
				end
				g.hits = (g.hits or 0) + 1
				if g.vel:Length() < 32 and nz > 0.5 or g.hits > 60 then
					g.still = true
					if g.rod then g.ang = Angle(0, g.ang.y, 0) end -- lies flat, with its bend along the ground and not down into it
				end
			else g.pos = b end
			g.ang = g.ang + g.spin * dt
			if g.pos.z < -40000 then g.die = 0 end
			g.lightAt = 0
		end
	end
end)

function MB.WakeGibs(lo, hi)
	for _, g in ipairs(gibs) do
		if g.still and g.pos.x > lo[1] - 20 and g.pos.x < hi[1] + 20 and g.pos.y > lo[2] - 20 and g.pos.y < hi[2] + 20 and g.pos.z > lo[3] - 20 and g.pos.z < hi[3] + 30 then g.still, g.hits = false, 0 end
	end
end

---- Broken pipes and cables ----

local leaks = {}
local function startLeaks()
	for _, l in ipairs(MB.Leaks) do
		if l.kind == "water" then MB.AddSpring(l) else
			if #leaks >= 8 then table.remove(leaks, 1) end
			l.die, l.next = CurTime() + rand(5, 14), 0
			leaks[#leaks + 1] = l
		end
	end
	MB.Leaks = {}
end
hook.Add("Think", "mb_leaks", function() -- torn cables; the water is in cl_water
	if #leaks == 0 then return end
	local now, eye = CurTime(), EyePos()
	for i = #leaks, 1, -1 do
		local l = leaks[i]
		if now > l.die then table.remove(leaks, i)
		elseif now > l.next and l.pos:DistToSqr(eye) < 2200 * 2200 then
			l.next = now + rand(0.25, 1.8)
			sparks(l.pos, (l.dir + l.out):GetNormalized(), math.random(6, 16))
			sound.Play("ambient/energy/spark" .. math.random(1, 6) .. ".wav", l.pos, 68, math.random(95, 110), 0.6)
			-- lights things, not walls: the engine would light its own walls but not the ones we paint
			local d = DynamicLight(9200 + i)
			if d then d.pos, d.r, d.g, d.b, d.brightness, d.Decay, d.Size, d.DieTime, d.noworld = l.pos + l.out * 4, 150, 190, 255, 2, 2500, 140, now + 0.15, true end
		end
	end
end)

---- Lengths of bar and pipe that were knocked out ----

local rodMesh = {}
local function rod(K)
	local m = MB.InnerMat(K.mat)
	local t = rodMesh[K]
	if not t then
		local T, n, tint = {}, K.sides, K.tint or { 1, 1, 1 }
		local C = Color(255 * tint[1], 255 * tint[2], 255 * tint[3])
		local function add(a, b, c, nx)
			if (b.pos - a.pos):Cross(c.pos - a.pos):Dot(nx) > 0 then b, c = c, b end -- the engine wants them clockwise
			local k = #T
			T[k + 1], T[k + 2], T[k + 3] = a, b, c
		end
		local function v(x, i, jag) -- x: -1 to 1 along it, a little bent
			local g = i / n * 2 * math.pi + (n == 4 and math.pi / 4 or 0)
			local y, z = math.cos(g), math.sin(g)
			local w = n == 4 and 1.4142 or 1
			return { pos = Vector(x + (jag and (i % 3 - 1) * 0.03 or 0), y * w + (1 - x * x) * (n == 4 and 0 or 2.2), z * w), normal = Vector(0, y, z), u = i / n, v = x * 1.4, color = C }
		end
		for s = 0, 5 do
			local x0, x1 = -1 + s / 3, -1 + (s + 1) / 3
			for i = 0, n - 1 do
				local a, b, c, d = v(x0, i, s == 0), v(x0, (i + 1) % n, s == 0), v(x1, (i + 1) % n, s == 5), v(x1, i, s == 5)
				b.u, c.u = (i + 1) / n, (i + 1) / n
				add(a, b, c, a.normal + b.normal) add(a, c, d, a.normal + b.normal)
			end
		end
		for _, x in ipairs({ -1, 1 }) do for i = 1, n - 2 do
			local a, b, c = v(x, 0, true), v(x, i, true), v(x, i + 1, true)
			local o = Vector(x, 0, 0)
			a.normal, b.normal, c.normal = o, o, o
			add(a, b, c, o)
		end end
		local me = Mesh(m.flash)
		me:BuildFromTriangles(T)
		t = { mesh = me, mat = m.flash }
		rodMesh[K] = t
	end
	return t
end
-- A laser cuts bars off clean, they stay in the piece they belong to.
local function sawn(p)
	for _, c in ipairs(MB.Cuts) do
		if c.kind == "laser" and (c.x - p.x) ^ 2 + (c.y - p.y) ^ 2 + (c.z - p.z) ^ 2 < (max(c.r, c.depth) + 12) ^ 2 then return true end
	end
	return false
end
local function throwRods(cut)
	local n = 0
	for _, r in ipairs(MB.Rods) do
		n = n + 1
		if n > 12 then break end
		if not sawn(r.pos) then
		local K = r.kind
		local power = (cut.kind == "blast" or cut.kind == "breach") and rand(180, 420) or rand(50, 110)
		local before = #gibs
		addGib(r.pos, 2, K.mat == "stud" and "wood" or "metal", (r.push * rand(-0.4, 1) + VectorRand() * 0.6) * power + Vector(0, 0, rand(20, 90)))
		local g = gibs[#gibs]
		if g and g.pos == r.pos then
			local t = rod(K)
			g.mesh, g.mat, g.rod = t.mesh, t.mat, true
			g.sx, g.sy, g.sz = r.len / 2, K.r, K.t or K.r
			g.rest, g.ang, g.size = K.r + 0.05, r.dir:Angle(), max(r.len * 0.25, 2)
			g.spin = Angle(rand(-260, 260), rand(-260, 260), rand(-260, 260))
			g.die = CurTime() + rand(35, 60)
		end
		end
	end
	MB.Rods = {}
end

---- Loose stuff keeps trickling out of a fresh hole for a while ----

local trickles = {}
hook.Add("Think", "mb_trickle", function()
	local now = CurTime()
	for i = #trickles, 1, -1 do
		local t = trickles[i]
		if now > t.die then table.remove(trickles, i)
		elseif now > t.next then
			local k = (t.die - now) / t.long
			t.next = now + rand(0.05, 0.3) / max(k, 0.25)
			-- from the upper rim
			local a = rand(-1.2, 1.2)
			local p = t.pos + t.up * math.cos(a) * t.r * 0.86 + t.side * math.sin(a) * t.r * 0.86 + t.dir * rand(0, min(t.deep, t.r) * 0.5)
			if not MB.SolidAt(p.x, p.y, p.z) then
				addGib(p, rand(0.3, 1.3), t.cat, t.dir * rand(-30, 5) + VectorRand() * 10, t.glow)
				if math.random() < 0.3 then dust(p, Vector(0, 0, -1), rand(3, 7), t.cat, 1) end
			end
		end
	end
end)
local function trickle(cut, cat, glow)
	if cut.r < 14 or MB.IsBullet[cut.kind] or cat == "metal" or cat == "glass" or abs(cut.dz) > 0.75 then return end
	if #trickles >= 6 then table.remove(trickles, 1) end
	local dir = Vector(cut.dx, cut.dy, cut.dz)
	local side = dir:Cross(vector_up)
	side:Normalize()
	local long = rand(2.5, 5)
	trickles[#trickles + 1] = { pos = Vector(cut.x, cut.y, cut.z), dir = dir, side = side, up = side:Cross(dir), r = cut.r, deep = cut.depth, cat = cat, glow = glow, long = long, die = CurTime() + long, next = CurTime() + 0.2 }
end

function MB.ClearGibs()
	gibs, leaks, trickles, MB.Leaks, MB.Rods = {}, {}, {}, {}, {}
	MB.ClearWater()
end

local turn, size = Matrix(), Vector()
hook.Add("PostDrawOpaqueRenderables", "mb_gibs", function(depth, _, sky)
	if depth or sky or MB.Peeking() or #gibs == 0 then return end
	local eye, fwd = EyePos(), EyeVector()
	local now = CurTime()
	render.SuppressEngineLighting(true)
	local m = turn
	local was
	local ex, ey, ez, fx, fy, fz = eye.x, eye.y, eye.z, fwd.x, fwd.y, fwd.z
	local ease, asked = MB.Ease(), 0
	for _, g in ipairs(gibs) do
		local p = g.pos
		local x, y, z = p.x - ex, p.y - ey, p.z - ez
		local far = (400 + g.size * 700) * ease
		if x * fx + y * fy + z * fz > -g.size and x * x + y * y + z * z < far * far then
			if not g.lit or (g.lightAt == 0 and (g.next or 0) < now and asked < 12) then
				asked = asked + 1
				g.next, g.lightAt = now + 0.15, 1
				local c = render.GetLightColor(g.pos + Vector(0, 0, 4))
				-- where wall used to be the map knows no light: use that of the hole
				if c.x + c.y + c.z < 0.02 then c = MB.GoneAt(g.pos.x, g.pos.y, g.pos.z, 2) and g.glow or g.lit or g.glow or c end
				g.lit = Vector(max(c.x, 0.03), max(c.y, 0.03), max(c.z, 0.03))
			end
			if g.lit ~= was then
				was = g.lit
				for k = 0, 5 do
					local s = k == 4 and 1.3 or k == 5 and 0.45 or 0.68 + k * 0.1
					render.SetModelLighting(k, was.x * s, was.y * s, was.z * s)
				end
			end
			render.SetMaterial(g.mat)
			m:Identity() m:Translate(g.pos) m:Rotate(g.ang)
			local left = g.die - now
			local s = left < 1.5 and max(left / 1.5, 0.01) or 1
			size.x, size.y, size.z = g.sx * s, g.sy * s, g.sz * s
			m:Scale(size)
			cam.PushModelMatrix(m)
			g.mesh:Draw()
			cam.PopModelMatrix()
		end
	end
	render.SuppressEngineLighting(false)
end)

---- What a new hole looks and sounds like ----

local scorch = {}
-- Edges fresh from the laser glow for a while
local hot = {}
local function heat(cut)
	local _, A = MB.LaserBox(cut)
	local mid = Vector(cut.x - cut.dx * 0.3, cut.y - cut.dy * 0.3, cut.z - cut.dz * 0.3)
	if #hot > 150 then table.remove(hot, 1) end
	hot[#hot + 1] = { a = mid - Vector(A[1], A[2], A[3]) * cut.r, b = mid + Vector(A[1], A[2], A[3]) * cut.r, t = CurTime() }
end
local ember = Material("sprites/physbeama")
hook.Add("PostDrawTranslucentRenderables", "mb_hot", function(depth, sky, sky3d)
	if depth or sky3d or #hot == 0 then return end
	local now = CurTime()
	render.SetMaterial(ember)
	for i = #hot, 1, -1 do
		local h = hot[i]
		local k = 1 - (now - h.t) / 5
		if k <= 0 then table.remove(hot, i) else render.DrawBeam(h.a, h.b, 1.5 + 2.5 * k, 0, 1, Color(185 * math.min(k * 1.6, 1), 110 * k * k, 255 * math.min(k * 1.6, 1))) end
	end
end)

--[[ An explosion against a wall: lumps that draw a trail of dust through the air, embers, a skirt of dust that races along the ground,
     and dark smoke that hangs on for a while. ]]
local function bang(cut, pos, dir, cat, dist)
	local ease = MB.Ease()
	local e = ParticleEmitter(pos)
	if not e then return end
	local c = (MB.Mats[cat] or MB.Mats.concrete).dust
	local k, size = lit(pos - dir * 14), min(cut.r, 150)
	local function puff(at, vel, life, alpha, s0, s1, drag, fall, r, g, b)
		local p = e:Add("particle/smokesprites_000" .. math.random(1, 9), at)
		if not p then return end
		p:SetVelocity(vel) p:SetDieTime(life)
		p:SetStartAlpha(alpha) p:SetEndAlpha(0)
		p:SetStartSize(s0) p:SetEndSize(s1)
		p:SetRoll(rand(0, 360)) p:SetRollDelta(rand(-0.6, 0.6))
		p:SetAirResistance(drag) p:SetGravity(Vector(0, 0, fall))
		p:SetColor(min(r, 255), min(g, 255), min(b, 255))
		return p
	end
	local back = -dir
	-- trails: puffs along one path, the later ones faster and smaller, so together they make a streak that bends down
	for _ = 1, math.ceil(math.Clamp(size / 11, 3, 10) * ease) do
		local way = (back * rand(0.5, 1.3) + VectorRand() * 0.75 + Vector(0, 0, rand(0.1, 0.6))):GetNormalized()
		local speed = rand(260, 620) * (0.6 + size / 200)
		local n = dist < 1800 and 8 or 5
		for i = 1, n do
			local t = i / n
			local j = rand(0.75, 1) * k
			puff(pos + back * 5, way * speed * (0.25 + 0.75 * t), rand(0.7, 1.1) * (0.8 + size / 150), 150 - 60 * t, size * (0.1 - 0.055 * t), size * (0.3 - 0.16 * t), 45, -260, c[1] * j, c[2] * j, c[3] * j)
		end
	end
	-- along the ground, if there is some close below
	local g = util.TraceLine({ start = pos + back * 10, endpos = pos + back * 10 - Vector(0, 0, size * 1.1 + 20), mask = MASK_SOLID_BRUSHONLY })
	if g.HitWorld and not g.StartSolid and size > 30 then
		local n = math.ceil(math.Clamp(size / 6, 7, 20) * ease)
		for i = 1, n do
			local a = i / n * 6.283 + rand(-0.2, 0.2)
			local out = Vector(math.cos(a), math.sin(a), 0)
			if out:Dot(dir) < 0.5 then
				local j = rand(0.85, 1.05) * k
				local p = puff(g.HitPos + Vector(0, 0, 5) + out * size * 0.2, out * rand(0.8, 1.2) * (260 + size * 3), rand(1.2, 2.4), rand(60, 100), size * 0.1, size * rand(0.5, 0.85), 190, 5, c[1] * j, c[2] * j, c[3] * j)
				if p then p:SetCollide(true) p:SetBounce(0) end
			end
		end
	end
	-- smoke
	for _ = 1, math.ceil(math.Clamp(size / 14, 3, 9) * ease) do
		local j = rand(26, 52) * (0.45 + 0.55 * k)
		puff(pos + back * 8 + VectorRand() * size * 0.3, back * rand(10, 60) + VectorRand() * 26 + Vector(0, 0, rand(18, 60)), rand(3, 6.5), rand(70, 125), size * rand(0.2, 0.4), size * rand(0.9, 1.5), 60, rand(6, 20), j, j * 0.97, j * 0.93)
	end
	-- embers
	for _ = 1, math.ceil(math.Clamp(size / 3, 8, 36) * ease) do
		local p = e:Add("effects/spark", pos + back * 4)
		if p then
			p:SetVelocity(back * rand(60, 480) + VectorRand() * 240 + Vector(0, 0, rand(0, 160)))
			p:SetDieTime(rand(0.5, 1.9)) p:SetStartAlpha(255) p:SetEndAlpha(0)
			p:SetStartSize(rand(0.8, 2.1)) p:SetEndSize(0) p:SetStartLength(rand(2, 7)) p:SetEndLength(1)
			p:SetGravity(Vector(0, 0, rand(-420, -180))) p:SetAirResistance(40) p:SetCollide(true) p:SetBounce(0.3)
			p:SetColor(255, math.random(110, 190), 60)
		end
	end
	e:Finish()
end

-- What the finished picture brought to light: torn pipes and knocked-out bars.
function MB.AfterBuild(cuts)
	startLeaks()
	throwRods(cuts[#cuts])
end

local function aside(dir) -- a spadeful goes back and over to one side
	local s = dir:Cross(vector_up)
	if s:LengthSqr() < 0.1 then s = VectorRand() s.z = 0 end
	s:Normalize()
	local v = s * (math.random() < 0.5 and 1 or -1) * rand(0.5, 1) - dir * 0.6 + Vector(0, 0, 0.5)
	v:Normalize()
	return v
end
function MB.CutEffects(cut, broken)
	local pos, dir = Vector(cut.x, cut.y, cut.z), Vector(cut.dx, cut.dy, cut.dz)
	cut.earth = broken.dirt ~= nil
	local eye = EyePos()
	local dist = pos:Distance(eye)
	startLeaks()
	throwRods(cut)
	if cut.kind == "snap" then
		if dist < 3000 then sparks(pos, -dir, 14) sound.Play("physics/metal/metal_box_break" .. math.random(1, 2) .. ".wav", pos, 78, math.random(110, 130), 0.9) end
		return
	end
	if dist > 6000 or cut.kind == "drop" then return end -- sv_stress has told of it (mb_fall)
	if cut.kind == "laser" then
		heat(cut)
		if dist < 2500 then sparks(pos - dir, -dir, 6) end
		for cat, list in pairs(broken) do for _, p in ipairs(list) do if p.fell then burst(p, cat, pos, dir, 30, 4, 2) end end end
		return
	end
	if cut.kind == "burn" then -- crumbles away with a crack and a shower of sparks
		local cat = next(broken)
		if not cat then return end
		dust(pos - dir * 4, -dir, min(cut.r, 60) * 0.7, cat, 4)
		sparks(pos - dir * 3, -dir, dist < 2500 and 14 or 4)
		local s = cat == "wood" and "physics/wood/wood_plank_break" .. math.random(1, 4) or "physics/concrete/concrete_break" .. math.random(2, 3)
		sound.Play(s .. ".wav", pos, 75, math.random(75, 95), 0.7)
		if dist < 2500 then for i, p in ipairs(broken[cat]) do if i > 2 then break end burst(p, cat, pos, -dir, 60, 3, 2) end end
		return
	end
	local near = dist < 2500
	if (cut.kind == "blast" and cut.r > 24 or cut.kind == "breach") and dist < 4000 and (scorch.bang or 0) < CurTime() then
		scorch.bang = CurTime() + 0.12 -- one explosion makes several holes
		bang(cut, pos, dir, next(broken) or "concrete", dist)
	end
	local blast = cut.kind == "blast" or cut.kind == "breach"
	local n = 0
	for cat, list in SortedPairs(broken) do
		n = n + 1
		if n > 3 then break end
		local size = min(cut.r, 130)
		dust(pos - dir * 4, -dir, size * 0.9, cat, math.Clamp(size / (near and 3.5 or 8), 3, 26))
		if blast or cut.kind == "smash" or cut.kind == "fail" then dust(pos + dir * (cut.depth * 0.7), dir, size * 0.7, cat, math.Clamp(size / 7, 2, 12)) end
		sound.Play(pick(sounds[kindOf(cat)]), pos, math.Clamp(66 + size * 0.35, 66, 105), math.random(88, 108) - min(size * 0.12, 14), 1)
		if cat == "metal" then sparks(pos - dir * 2, -dir, math.Clamp(size * 0.7, 8, 40)) end
		if near and cat ~= "glass" then
			table.sort(list, function(a, b) return CSG.Volume(a) > CSG.Volume(b) end)
			local L = MB.CutLight(cut).a
			local glow = Vector(L[1] ^ 2.2 * 0.5, L[2] ^ 2.2 * 0.5, L[3] ^ 2.2 * 0.5)
			trickle(cut, cat, glow)
			local gun, dig = MB.IsBullet[cut.kind], cut.kind == "shovel"
			local left = math.Clamp(cut.r * (gun and 1.6 or 1.1), 7, 75)
			local most = math.Clamp(cut.r * 0.09, 1, 6) -- the biggest lumps are about the size of a head
			for i, p in ipairs(list) do
				if left < 1 or i > 10 then break end
				local c = math.ceil(min(left, CSG.Volume(p) / 260 + 2, 22))
				if p.fell then burst(p, cat, pos, dir, 45, c, most, glow) else
					-- fly back towards the bang; with a big one some goes out of the far side
					burst(p, cat, pos + dir * cut.depth * 0.5, (blast and math.random() < 0.45 or cut.kind == "smash" or cut.kind == "exit") and dir or dig and aside(dir) or -dir,
						blast and rand(260, 520) or gun and rand(150, 300) or dig and rand(110, 170) or rand(130, 210), c, most, glow)
				end
				left = left - c
			end
		end
	end
	if cut.kind == "blast" and cut.r > 24 and dist < 3000 and (cut.earth or not MB.Sooty(cut)) and (scorch.t or 0) < CurTime() then
		scorch.t = CurTime() + 0.3
		local a = -dir:Angle():Forward()
		util.Decal("Scorch", pos + a * 8, pos - a * 16)
		for i = 1, 2 do
			local s = VectorRand() * cut.r * 1.15
			s = s - dir * s:Dot(dir)
			util.Decal("Scorch", pos + s - dir * 8, pos + s + dir * 16)
		end
	end
end

function MB.PropDebris(pos, out, r, cat)
	if pos:Distance(EyePos()) > 2500 then return end
	out:Normalize()
	dust(pos, out, min(r, 60), cat, math.Clamp(r / 3, 2, 14))
	if cat == "metal" then sparks(pos, out, 10) end
	sound.Play(pick(sounds[kindOf(cat)]), pos, math.Clamp(62 + r * 0.4, 62, 90), math.random(95, 115), 0.8)
	local s = math.Clamp(r * 0.2, 0.8, 4)
	for _ = 1, math.Clamp(r / 2, 4, 14) do MB.LooseGib(pos + VectorRand() * r * 0.3 + out * 3, sizeOf(s), cat, out * rand(60, 180) + VectorRand() * 80) end
end

MB.Dust, MB.GibSize = dust, sizeOf
function MB.LooseGib(pos, s, cat, vel) addGib(pos, s, cat, vel) end

function MB.PropShatter(pos, size, ang, cat, dir, vel)
	if pos:Distance(EyePos()) > 3500 then return end
	local r = size:Length() / 2
	dust(pos, vector_up, min(r, 90), cat, math.Clamp(r / 3, 4, 18))
	if cat == "metal" then sparks(pos, vector_up, 20) end
	sound.Play(pick(sounds[kindOf(cat)]), pos, 85, math.random(90, 105), 1)
	for _ = 1, math.Clamp(r / 1.5, 6, 40) do
		local l = Vector(rand(-0.45, 0.45) * size.x, rand(-0.45, 0.45) * size.y, rand(-0.45, 0.45) * size.z)
		l:Rotate(ang)
		MB.LooseGib(pos + l, sizeOf(math.Clamp(r * 0.14, 1, 5)), cat, vel * 0.6 + dir * 90 + VectorRand() * 140 + Vector(0, 0, 60))
	end
end

net.Receive("mb_chip", function()
	local pos, n, cat, size = net.ReadVector(), net.ReadNormal(), net.ReadString(), net.ReadUInt(4)
	if not MB.Mats[cat] then return end
	sound.Play(pick(taps[kindOf(cat)]), pos, 75, math.random(92, 110), 1)
	if cat == "metal" then sparks(pos, n, 6 + size) end
	if size > 1 then dust(pos, n, 5 + size, cat, 3 + size / 3) end
end)
