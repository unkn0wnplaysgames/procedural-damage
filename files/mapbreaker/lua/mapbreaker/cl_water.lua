--[[ Water from broken pipes. The jet is one curve, worked out from when each bit of it left the pipe, and a few times a second it is
     checked what it hits: walls, props, people. From there single drops run down and along what they land on, drop off edges and into
     holes, and gather in puddles. All those drops together get a small, fixed share of every frame, however many there are. ]]
local min, max, sqrt, rand = math.min, math.max, math.sqrt, math.Rand
local springs, drops, wet = {}, {}, {}
local FALL, FAR = Vector(0, 0, -600), 2500 * 2500
local MOST, SHARE = 40, 0.0006 -- loose drops at a time; seconds of every frame for them
local MASK = bit.bor(MASK_SOLID, CONTENTS_WATER)
local stream, pool, glint = Material("mapbreaker/stream"), Material("mapbreaker/puddle"), Material("mapbreaker/puddle")
local splash
local budget = 0 -- splashes still allowed right now

local function free(p) return not MB.SolidAt(p.x, p.y, p.z) and (not MB.LeafSolid(MB.World, p.x, p.y, p.z) or MB.GoneAt(p.x, p.y, p.z, 0.1) ~= nil) end

-- l: { pos, dir (along the pipe), out (out of the wall), size }
function MB.AddSpring(l)
	if #springs >= 6 then table.remove(springs, 1) end
	l.from, l.die, l.next = CurTime(), CurTime() + rand(18, 35), 0
	l.src, l.look, l.phase = l.pos, 0, l.pos.x + l.pos.y
	for d = 0, 14 do
		local p = l.pos + l.out * d
		if free(p) then l.src = p break end
	end
	springs[#springs + 1] = l
	sound.Play("physics/metal/metal_solid_impact_hard4.wav", l.pos, 70, 130, 0.6)
end

function MB.ClearWater()
	springs, drops, wet = {}, {}, {}
	if IsValid(splash) then splash:Finish() end
	splash = nil
end

local function spray(p, n, k, power)
	if budget < 1 or p:DistToSqr(EyePos()) > 1100 * 1100 then return end
	budget = budget - 1
	if not IsValid(splash) then splash = ParticleEmitter(p) else splash:SetPos(p) end
	if not splash then return end
	for _ = 1, 2 do
		local s = splash:Add("effects/splash2", p + n)
		if s then
			s:SetVelocity(n * rand(20, 65) * power + VectorRand() * 32 * power)
			s:SetDieTime(rand(0.2, 0.4)) s:SetStartAlpha(120) s:SetEndAlpha(0)
			s:SetStartSize(rand(0.5, 1.3)) s:SetEndSize(rand(1.5, 3.5))
			s:SetGravity(FALL) s:SetColor(k * 0.82, k * 0.92, k)
		end
	end
end

local function trace(a, b) return util.TraceLine({ start = a, endpos = b, mask = MASK }) end
local function ground(p, n) -- is there still something under this spot?
	local t = trace(p + n * 1.2, p - n * 2)
	return t.Hit and not t.StartSolid and t.MatType ~= MAT_SLOSH
end
local function level(q, r) -- a puddle never hangs over an edge
	local a = q.n:Angle()
	local x, y = a:Right(), a:Up()
	for i = 0, 5 do
		local g = i * 1.0472 + q.turn
		if not ground(q.p + x * math.cos(g) * r + y * math.sin(g) * r, q.n) then return false end
	end
	return true
end

-- Water comes to rest. Returns false when that spot can't take any more.
local function soak(p, n, much, light)
	local now = CurTime()
	for _, q in ipairs(wet) do
		if q.n:Dot(n) > 0.96 and q.p:DistToSqr(p) < max(q.r * 0.75, 2) ^ 2 then
			q.fresh = now
			if q.r >= q.most then return false end
			local r = min(sqrt(q.much + much) * 2.6, q.most)
			if r - (q.sure or 0) > 1.2 then
				if not level(q, r * 0.85) then q.most = q.r return false end
				q.sure = r
			end
			q.much, q.r = q.much + much, r
			return true
		end
	end
	if #wet >= 70 then table.remove(wet, 1) end
	wet[#wet + 1] = { p = p, n = n, much = much, r = sqrt(much) * 2.6, show = 0.5, most = n.z > 0.7 and rand(10, 17) or rand(2.4, 3.6), turn = rand(0, 6.28), fresh = now, stay = rand(35, 60), light = light }
	return true
end

local function land(d, tr)
	local n, p = tr.HitNormal, tr.HitPos
	local now = CurTime()
	if tr.HitSky then d.dead = true return end
	spray(p, n, d.k, min(d.v:Length() / 260, 1.3))
	if tr.MatType == MAT_SLOSH then d.dead = true return end
	if IsValid(tr.Entity) and not tr.Entity:IsWorld() then -- runs off props and people
		d.hits = (d.hits or 0) + 1
		if d.hits > 4 then d.dead = true return end
		d.v = (d.v - n * d.v:Dot(n) * 1.15) * 0.35 + VectorRand() * 14
		d.p = p + n * 0.6
		return
	end
	if (d.drops or 0) > 6 then d.dead = true return end
	d.p, d.n, d.run, d.at, d.way = p, n, true, now, 0
	d.v = (d.v - n * d.v:Dot(n)) * 0.35 + VectorRand() * (n.z > 0.7 and 42 or 12)
	d.v = d.v - n * d.v:Dot(n)
	d.drops = (d.drops or 0) + 1
	if math.random() < 0.5 then soak(p, n, 0.5, d.k) end
end

local function step(d, now, STEP)
	if not d.run then
		d.v = d.v + FALL * STEP
		local q = d.p + d.v * STEP
		local tr = trace(d.p, q)
		if tr.StartSolid then -- still in the pipe, or something moved over it
			d.dead = true
			d.p = q
		elseif tr.Hit then land(d, tr)
		else d.p = q end
		if now - d.born > 9 then d.dead = true end
		return
	end
	local n = d.n
	local flat = n.z > 0.7
	d.v = (d.v + (FALL - n * FALL:Dot(n)) * STEP * (flat and 0.6 or 0.3)) * (1 - (flat and 2 or 2.6) * STEP)
	local a = d.p + n * 1.2
	local b = a + d.v * STEP
	local tr = trace(a, b)
	if tr.StartSolid then d.dead = true return end
	if tr.Hit then -- from floor to wall or the other way round
		d.n, d.p = tr.HitNormal, tr.HitPos
		d.v = d.v - d.n * d.v:Dot(d.n)
	else
		local t2 = trace(b, b - n * 3.6)
		if t2.Hit and not t2.StartSolid then
			if t2.MatType == MAT_SLOSH then d.dead = true return end
			d.p, d.n = t2.HitPos, t2.HitNormal
			d.v = d.v - d.n * d.v:Dot(d.n)
		else -- over the edge
			if t2.StartSolid then d.dead = true return end
			d.run, d.p, d.born = false, b, now
			d.v = d.v * 0.8
			return
		end
	end
	local s = d.v:Length()
	d.way = d.way + s * STEP
	if d.way > 3.5 then d.way = 0 soak(d.p, d.n, flat and 0.25 or 0.35, d.k) end
	if s < 8 or now - d.at > (flat and 2.2 or 5) then
		if soak(d.p, d.n, 1.2, d.k) or (d.push or 0) >= 4 then d.dead = true else -- full here: the puddle spreads
			d.push = (d.push or 0) + 1
			d.v = VectorRand() * 60
			d.v = d.v - d.n * d.v:Dot(d.n)
			d.at = now
		end
	end
end

-- How fast the water left the pipe at some moment: the pressure drops towards the end, and pulses a little.
local function speed(l, at)
	local p = min((l.die - at) / 9, 1)
	return 175 * (0.18 + 0.82 * max(p, 0)) * (0.95 + 0.05 * math.sin(at * 9 + l.phase))
end
-- Where the bit of water is that has been flying for t seconds.
local function along(l, now, t)
	local s = speed(l, now - t)
	local p, d = l.src, l.way
	return Vector(p.x + d.x * s * t, p.y + d.y * s * t, p.z + d.z * s * t - 300 * t * t)
end
-- What does the jet hit, and after how long?
local function aim(l, now)
	l.way = l.way or (l.dir * 0.75 + l.out * 0.6):GetNormalized()
	local a, t = l.src, 0
	for i = 1, 26 do
		local k = i < 8 and 0.06 or 0.12
		local b = along(l, now, t + k)
		local tr = trace(a, b)
		if tr.Hit and not tr.StartSolid then
			l.fly, l.hit = t + k * tr.Fraction, tr
			return
		elseif tr.StartSolid and i > 3 then l.fly, l.hit = t, nil return end
		a, t = b, t + k
	end
	l.fly, l.hit = t, nil
end

local turn = 0
hook.Add("Think", "mb_water", function()
	if #springs == 0 and #drops == 0 and #wet == 0 then return end
	local now, eye = CurTime(), EyePos()
	local dt = min(FrameTime(), 0.1)
	budget = min(budget + dt * 25, 4)
	local looked = false
	for i = #springs, 1, -1 do
		local l = springs[i]
		if now > l.die + (l.fly or 0) then table.remove(springs, i)
		elseif l.src:DistToSqr(eye) < FAR then
			if now > l.look and not looked then -- one jet a frame at most
				looked = true
				l.look = now + 0.25
				aim(l, now)
				l.k = 255 * max(MB.Lit(l.src + l.out * 8), 0.25)
			end
			local fly = l.fly
			if fly and l.hit and now - l.from > fly and now > l.next then
				l.next = now + 0.1
				local d = { k = l.k, v = l.way * speed(l, now - fly) + FALL * fly, born = now, t = now }
				-- some of what lands runs on, the rest splashes and soaks in where it is
				if #drops < MOST and math.random() < 0.45 then
					land(d, l.hit)
					if not d.dead then drops[#drops + 1] = d end
				elseif not l.hit.HitSky then
					spray(l.hit.HitPos, l.hit.HitNormal, l.k, min(d.v:Length() / 260, 1.3))
					if l.hit.HitWorld and l.hit.MatType ~= MAT_SLOSH then soak(l.hit.HitPos, l.hit.HitNormal, 0.4, l.k) end
				end
				if (l.drip or 0) < now then l.drip = now + rand(0.25, 0.7) sound.Play("ambient/water/drip" .. math.random(1, 4) .. ".wav", l.hit.HitPos, 60, math.random(90, 115), 0.4) end
			end
			if (l.hiss or 0) < now and now < l.die then l.hiss = now + 1.1 sound.Play("ambient/water/leak_1.wav", l.src, 62, 100, 0.35 * min((l.die - now) / 9, 1) + 0.1) end
		end
	end
	-- loose drops take turns until their share of the frame is used up
	local n = #drops
	if n > 0 then
		local stop = SysTime() + SHARE
		for _ = 1, n do
			turn = turn % n + 1
			local d = drops[turn]
			local gone = now - d.t
			if not d.dead and gone > 0.03 then
				d.t = now
				step(d, now, min(gone, 0.09))
				if SysTime() > stop then break end
			end
		end
		local j = 0
		for i = 1, n do
			local d = drops[i]
			if not d.dead then j = j + 1 drops[j] = d end
		end
		for i = n, j + 1, -1 do drops[i] = nil end
	end
	for i = #wet, 1, -1 do
		local q = wet[i]
		q.show = q.show + (q.r - q.show) * min(dt * 2.5, 1)
		if now - q.fresh > q.stay + 8 then table.remove(wet, i) end
	end
	if #springs == 0 and #drops == 0 and IsValid(splash) then splash:Finish() splash = nil end
end)

-- A hole under a puddle: it runs out.
function MB.WakeWater(lo, hi)
	for i = #wet, 1, -1 do
		local q = wet[i]
		local p, r = q.p, q.r + 2
		if p.x > lo[1] - r and p.x < hi[1] + r and p.y > lo[2] - r and p.y < hi[2] + r and p.z > lo[3] - r and p.z < hi[3] + r then
			if not ground(p, q.n) then
				table.remove(wet, i)
				for _ = 1, min(math.ceil(q.r / 4), 4) do
					if #drops < MOST then drops[#drops + 1] = { p = p + VectorRand() * q.r * 0.3 - q.n, v = VectorRand() * 15, born = CurTime(), t = CurTime(), k = q.light, drops = 2 } end
				end
			elseif not level(q, q.r * 0.85) then
				q.r = q.r * 0.5
				q.most, q.much, q.sure = q.r, (q.r / 2.6) ^ 2, q.r
			end
		end
	end
end

hook.Add("PostDrawTranslucentRenderables", "mb_water", function(depth, _, sky)
	if depth or sky or (#springs == 0 and #drops == 0 and #wet == 0) or MB.Peeking() then return end
	local now, eye, fwd = CurTime(), EyePos(), EyeVector()
	if #wet > 0 then
		cam.PushModelMatrix(MB.Scaled(eye, 0.9994))
		for pass = 1, 2 do -- first the wet, dark ground, then the light on the water
			render.SetMaterial(pass == 1 and pool or glint)
			for _, q in ipairs(wet) do
				local to = eye - q.p
				local far = to:LengthSqr()
				if far < 1800 * 1800 and fwd:Dot(to) < q.r + 40 then
					local fade = min((q.stay + 8 - (now - q.fresh)) / 8, 1)
					local flat = q.n.z > 0.7
					local size = q.show * 2.5
					if pass == 1 then render.DrawQuadEasy(q.p + q.n * 0.12, q.n, size, size, Color(14, 18, 22, (flat and 105 or 70) * fade), math.deg(q.turn))
					elseif flat then
						local slant = 1 - max(to:Dot(q.n) / sqrt(max(far, 1)), 0) -- shines most when you look along it
						local k = q.light
						render.DrawQuadEasy(q.p + q.n * 0.16, q.n, size * 0.86, size * 0.86, Color(k * 0.66, k * 0.76, k * 0.86, (12 + 95 * slant ^ 3) * fade), math.deg(q.turn))
					end
				end
			end
		end
		cam.PopModelMatrix()
	end
	render.SetMaterial(stream)
	for _, l in ipairs(springs) do
		local fly = l.fly
		if fly and l.src:DistToSqr(eye) < FAR then
			local first, last = max(now - l.die, 0), min(now - l.from, fly) -- the end of it has left the pipe already; the front isn't there yet
			if last - first > 0.02 then
				local n = math.Clamp(math.ceil((last - first) / 0.05), 3, 22)
				local P, W = {}, {}
				for j = 0, n do
					local t = first + (last - first) * j / n
					P[j] = j == n and last == fly and l.hit and l.hit.HitPos or along(l, now, t)
					local s = speed(l, now - t)
					W[j] = sqrt(175 / max(sqrt(s * s + (600 * t) ^ 2), 120)) -- the faster it falls the thinner it gets
				end
				local k, whole = l.k, first == 0
				for pass = 1, 2 do -- a haze of drops round a clear core
					render.StartBeam(n + (whole and 2 or 1))
					if whole then render.AddBeam(l.pos, l.size * 1.2, -now * 5, Color(k * 0.8, k * 0.9, k, pass == 1 and 40 or 190)) end
					for j = 0, n do
						local grow = min((first + (last - first) * j / n) * 1.8, 1.6)
						local w = l.size * (pass == 1 and 2 + 1.6 * grow or 1.15 * W[j] + 0.25) + (pass == 1 and grow * 1.4 or 0.25) + math.sin(now * 23 + j * 2.3) * 0.1
						render.AddBeam(P[j], w, j * 0.22 - now * 5, pass == 1 and Color(k * 0.72, k * 0.84, k * 0.92, 60) or Color(k * 0.86, k * 0.95, k, 190 - 45 * min(grow, 1)))
					end
					render.EndBeam()
				end
			end
		end
	end
	for _, d in ipairs(drops) do -- drips
		if not d.run then
			local k, p = d.k, d.p + d.v * min(now - d.t, 0.1)
			render.DrawBeam(p, p - d.v * 0.03, 0.9, 0, 0.5, Color(k * 0.86, k * 0.95, k, 170))
		end
	end
end)
