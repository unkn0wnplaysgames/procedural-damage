--[[ Walls about to give way: cracks that grow while you watch, creaking, crumbs and dust. The server says where (sv_stress). ]]
local min, max, abs, floor, sqrt = math.min, math.max, math.abs, math.floor, math.sqrt
local Shape = MB.Shape
local STEPS, MOST = 8, 40
local list, queue, job, stop = {}, {}, nil, 0
local mat
local function getMat()
	mat = mat or CreateMaterial("mbstress1", "UnlitGeneric", { ["$basetexture"] = "vgui/white", ["$translucent"] = 1, ["$vertexcolor"] = 1, ["$vertexalpha"] = 1, ["$nocull"] = 1 })
	return mat
end

local function clear(e)
	for _, m in pairs(e.draws or {}) do m:Destroy() end
	e.draws = nil
end
function MB.ClearStressMarks()
	for _, e in ipairs(list) do clear(e) end
	list, queue, job = {}, {}, nil
end

-- A crack is a line that wanders, forks now and then and gets finer towards its end. Lies flat: u and v are the axes of the surface.
local function wander(rnd, size, level, lean)
	local segs = {}
	local function run(u, v, a, long, wide, from)
		local gone = 0
		while gone < long and #segs < 260 do
			local l = rnd(2.5, 7)
			local b = a + rnd(-0.75, 0.75)
			local u2, v2 = u + math.cos(b) * l, v + math.sin(b) * l
			local w1, w2 = wide * (1 - gone / long), wide * max(1 - (gone + l) / long, 0.06)
			segs[#segs + 1] = { u, v, u2, v2, w1, w2, (from + gone) }
			gone, u, v = gone + l, u2, v2
			a = a + rnd(-0.22, 0.22)
			if long > 12 and rnd() < 0.2 then run(u, v, a + (rnd() < 0.5 and -1 or 1) * rnd(0.5, 1.2), (long - gone) * rnd(0.25, 0.6), w2 * 0.7, from + gone) end
		end
	end
	local arms = 2 + floor(rnd(0, 1.99) + level * 2)
	for i = 1, arms do
		-- the two big ones follow the joint, the others go where they like
		local a = i <= 2 and lean + (i - 1) * math.pi + rnd(-0.35, 0.35) or rnd(0, 6.283)
		run(rnd(-1, 1), rnd(-1, 1), a, size * (i <= 2 and rnd(0.65, 0.9) or rnd(0.25, 0.55)), (0.5 + 0.9 * level) * (i <= 2 and 1 or 0.6), 0)
	end
	local far = 1
	for _, s in ipairs(segs) do far = max(far, s[7]) end
	for _, s in ipairs(segs) do s.step = min(floor(s[7] / far * STEPS) + 1, STEPS) end
	return segs
end

local function paint(e)
	local W, b, f = MB.World, e.b, e.f
	local nx, ny, nz = f[1], f[2], f[3]
	local n = Vector(nx, ny, nz)
	local ux, uy, uz, vx, vy, vz = e.ux, e.uy, e.uz, e.vx, e.vy, e.vz
	local r, g, bl = MB.LightNear(W, f.s, e.x, e.y, e.z)
	if r then r, g, bl = MB.Gamma(r), MB.Gamma(g), MB.Gamma(bl) else r, g, bl = 0.5, 0.5, 0.5 end
	local polys = {}
	for _, p in ipairs(MB.FacePolys(b, e.i)) do -- as they lie on the surface, with the lines round them
		local q = { mnu = math.huge, mxu = -math.huge, mnv = math.huge, mxv = -math.huge, pts = p }
		for i = 1, #p do
			local x, y, z = p[i][1] - e.x, p[i][2] - e.y, p[i][3] - e.z
			local u, v = x * ux + y * uy + z * uz, x * vx + y * vy + z * vz
			q.mnu, q.mxu, q.mnv, q.mxv = min(q.mnu, u), max(q.mxu, u), min(q.mnv, v), max(q.mxv, v)
		end
		if q.mnu < e.r and q.mxu > -e.r and q.mnv < e.r and q.mxv > -e.r then polys[#polys + 1] = q end
	end
	local T = {}
	for i = 1, STEPS do T[i] = {} end
	local function strip(s, a1, a2, b1, b2, col) -- between two lines alongside the crack
		local l = sqrt((s[3] - s[1]) ^ 2 + (s[4] - s[2]) ^ 2)
		local pu, pv = -(s[4] - s[2]) / l, (s[3] - s[1]) / l
		local Q = { { s[1] + pu * a1, s[2] + pv * a1 }, { s[3] + pu * a2, s[4] + pv * a2 }, { s[3] + pu * b2, s[4] + pv * b2 }, { s[1] + pu * b1, s[2] + pv * b1 } }
		local mnu, mxu, mnv, mxv = min(Q[1][1], Q[2][1], Q[3][1], Q[4][1]), max(Q[1][1], Q[2][1], Q[3][1], Q[4][1]), min(Q[1][2], Q[2][2], Q[3][2], Q[4][2]), max(Q[1][2], Q[2][2], Q[3][2], Q[4][2])
		local P = {}
		for i = 1, 4 do P[i] = { e.x + ux * Q[i][1] + vx * Q[i][2], e.y + uy * Q[i][1] + vy * Q[i][2], e.z + uz * Q[i][1] + vz * Q[i][2] } end
		for _, q in ipairs(polys) do
			if SysTime() > stop then coroutine.yield() end
			if q.mnu < mxu and q.mxu > mnu and q.mnv < mxv and q.mxv > mnv then
				if not q.edges then
					q.edges = {}
					local p, cx, cy, cz = q.pts, 0, 0, 0
					for i = 1, #p do cx, cy, cz = cx + p[i][1] / #p, cy + p[i][2] / #p, cz + p[i][3] / #p end
					for i = 1, #p do
						local a, c = p[i], p[i % #p + 1]
						local x, y, z = c[1] - a[1], c[2] - a[2], c[3] - a[3]
						local ex, ey, ez = y * nz - z * ny, z * nx - x * nz, x * ny - y * nx
						local el = sqrt(ex * ex + ey * ey + ez * ez)
						if el > 0.001 then
							ex, ey, ez = ex / el, ey / el, ez / el
							local d = ex * a[1] + ey * a[2] + ez * a[3]
							if ex * cx + ey * cy + ez * cz > d then ex, ey, ez, d = -ex, -ey, -ez, -d end
							q.edges[#q.edges + 1] = { ex, ey, ez, d }
						end
					end
				end
				local p = P
				for _, k in ipairs(q.edges) do p = p and Shape.Behind(p, k[1], k[2], k[3], k[4]) end
				if p and #p >= 3 then
					local out, V = T[s.step], {}
					for i = 1, #p do V[i] = { pos = Vector(p[i][1], p[i][2], p[i][3]), normal = n, u = 0.5, v = 0.5, color = col } end
					for i = 2, #V - 1 do local k = #out out[k + 1], out[k + 2], out[k + 3] = V[1], V[i + 1], V[i] end
				end
			end
		end
	end
	local dark, soft, lit = MB.VertexColor(r * 0.07, g * 0.065, bl * 0.06, 245), MB.VertexColor(r * 0.2, g * 0.19, bl * 0.18, 110), MB.VertexColor(r * 1.15, g * 1.12, bl * 1.08, 95)
	for _, s in ipairs(e.segs) do
		local a, c = s[5], s[6]
		strip(s, -a * 0.5, -c * 0.5, a * 0.5, c * 0.5, dark) -- the gap itself
		if a > 0.3 then
			strip(s, a * 0.5, c * 0.5, a * 0.95, c * 0.95, soft) -- its shaded lip
			strip(s, -a * 0.95, -c * 0.95, -a * 0.5, -c * 0.5, lit) -- and the broken edge that catches the light
		end
	end
	local draws = {}
	for i = 1, STEPS do
		if #T[i] > 0 then
			local m = Mesh(getMat())
			m:BuildFromTriangles(T[i])
			draws[i] = m
		end
	end
	clear(e)
	e.draws = draws
end

local sounds = {
	stone = { "ambient/materials/rock1.wav", "ambient/materials/rock2.wav", "ambient/materials/rock3.wav", "ambient/materials/rock4.wav", "ambient/materials/rock5.wav", "physics/concrete/rock_impact_hard1.wav", "physics/concrete/rock_impact_hard4.wav", "physics/concrete/concrete_break2.wav", "physics/concrete/concrete_break3.wav" },
	wood = { "physics/wood/wood_strain2.wav", "physics/wood/wood_strain3.wav", "physics/wood/wood_strain4.wav", "ambient/materials/wood_creak1.wav", "ambient/materials/wood_creak3.wav", "ambient/materials/wood_creak5.wav" },
	metal = { "physics/metal/metal_solid_strain1.wav", "physics/metal/metal_solid_strain2.wav", "physics/metal/metal_solid_strain3.wav", "physics/metal/metal_solid_strain4.wav", "ambient/materials/metal_stress1.wav", "ambient/materials/metal_stress3.wav" },
}

local spots = {}
function MB.Stressed(pos, size, along, time, level, cat, seed)
	local W = MB.World
	if not W or pos:Distance(EyePos()) > 5000 then return end
	local rnd = MB.Random(seed * 7919 + 13)
	local t = RealTime()
	spots[#spots + 1] = { pos = pos, size = size, from = t, till = t + time, next = t, level = level, cat = cat }
	if cat == "metal" then return end -- steel bends and groans, it doesn't crack
	local ax = along == 1 and Vector(1, 0, 0) or along == 2 and Vector(0, 1, 0) or Vector(0, 0, 1)
	local R = size * 0.9
	local made = 0
	for _, b in ipairs(MB.BrushesIn(W, { pos.x - R * 0.5, pos.y - R * 0.5, pos.z - R * 0.5 }, { pos.x + R * 0.5, pos.y + R * 0.5, pos.z + R * 0.5 })) do
		if not (b.disp or b.glass or b.earthly or b.sky) and MB.Cat(W, b) ~= "metal" then
			for i, f in ipairs(b.base) do
				local off = f[1] * pos.x + f[2] * pos.y + f[3] * pos.z - f[4]
				if f.s and f.s.draw and off < 0.5 and off > -R * 0.6 and made < 8 then
					local x, y, z = pos.x - f[1] * off, pos.y - f[2] * off, pos.z - f[3] * off
					if MB.CSG.Contains(b.base, x - f[1] * 0.2, y - f[2] * 0.2, z - f[3] * 0.2, 4) then
						local ux, uy, uz, vx, vy, vz = MB.CSG.Basis(f[1], f[2], f[3])
						local lean = math.atan2(ax.x * vx + ax.y * vy + ax.z * vz, ax.x * ux + ax.y * uy + ax.z * uz)
						local e = { b = b, i = i, f = f, x = x, y = y, z = z, ux = ux, uy = uy, uz = uz, vx = vx, vy = vy, vz = vz, r = R, from = t, time = time, level = level }
						e.segs = wander(rnd, R, level, lean)
						e.mn, e.mx = { x - R, y - R, z - R }, { x + R, y + R, z + R }
						list[#list + 1] = e
						queue[#queue + 1] = e
						made = made + 1
					end
				end
			end
		end
	end
	while #list > MOST do
		local e = table.remove(list, 1)
		clear(e)
		e.dead = true
	end
end
net.Receive("mb_stress", function()
	local pos, size, along, time, level, cat, seed = net.ReadVector(), net.ReadFloat(), net.ReadUInt(2), net.ReadFloat(), net.ReadFloat(), net.ReadString(), net.ReadUInt(16)
	MB.Stressed(pos, size, along, time, level, cat, seed)
end)

-- A new hole: cracks next to it lose what it took away.
function MB.RedoStress(cut, changed)
	for _, e in ipairs(list) do
		if changed[e.b] and not e.queued then e.queued = true queue[#queue + 1] = e end
	end
end

hook.Add("Think", "mb_stress", function()
	local t = RealTime()
	for i = #spots, 1, -1 do
		local s = spots[i]
		if t > s.till then table.remove(spots, i)
		elseif t >= s.next then -- groans that come faster and faster
			local k = (t - s.from) / max(s.till - s.from, 0.1)
			s.next = t + math.Rand(0.35, 0.8) * (1.25 - k * 0.8) / max(s.level, 0.4)
			local kind = s.cat == "wood" and "wood" or s.cat == "metal" and "metal" or "stone"
			sound.Play(sounds[kind][math.random(#sounds[kind])], s.pos, 70 + 14 * s.level, math.random(72, 96), (0.45 + 0.5 * k) * max(s.level, 0.5))
			local far = s.pos:Distance(EyePos())
			if far < 2000 and s.cat ~= "metal" then
				for _ = 1, 1 + floor(k * 3) do
					local p = s.pos + VectorRand() * s.size * 0.4
					if not MB.SolidAt(p.x, p.y, p.z) then
						MB.Dust(p, Vector(0, 0, -1), 5 + 9 * k * s.level, s.cat, 2)
						MB.LooseGib(p, MB.GibSize(math.Rand(0.3, 0.8 + k)), s.cat, VectorRand() * 14)
					end
				end
			end
			if far < 700 and s.level >= 1 then util.ScreenShake(s.pos, 0.4 + 1.6 * k, 9, 0.5, 700) end
		end
	end
	if not job and #queue == 0 or not MB.World or MB.Building() or MB.Cutting() then return end
	stop = SysTime() + 0.0015
	while (job or #queue > 0) and SysTime() < stop do
		if not job then
			local e = table.remove(queue, 1)
			e.queued = nil
			if not e.dead then job = coroutine.create(function() paint(e) if e.dead then clear(e) end end) end
		end
		if job then
			local ok, err = coroutine.resume(job)
			if not ok then ErrorNoHalt("[Procedural Damage] " .. tostring(err) .. "\n") end
			if not ok or coroutine.status(job) == "dead" then job = nil end
		end
	end
end)

function MB.DrawStress(eye, fwd)
	if #list == 0 then return end
	local open
	local t = RealTime()
	for _, e in ipairs(list) do
		if e.draws then
			local dx, dy, dz = e.x - eye.x, e.y - eye.y, e.z - eye.z
			if dx * fwd.x + dy * fwd.y + dz * fwd.z > -e.r * 1.5 and dx * dx + dy * dy + dz * dz < 9e6 and dx * e.f[1] + dy * e.f[2] + dz * e.f[3] < 0 then
				if not open then open = true cam.PushModelMatrix(MB.Scaled(eye, 0.9996)) render.OverrideDepthEnable(true, false) render.SetMaterial(getMat()) end
				-- it jumps on in jerks, as stone does
				local k = min((t - e.from) / max(e.time * 0.9, 0.1), 1)
				for i = 1, math.ceil(k * STEPS) do if e.draws[i] then e.draws[i]:Draw() end end
			end
		end
	end
	if open then render.OverrideDepthEnable(false, false) cam.PopModelMatrix() end
end
