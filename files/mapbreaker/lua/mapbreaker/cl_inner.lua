--[[ What real walls have inside: steel bars in concrete, studs in plaster walls, water pipes and cables.
     They lie on fixed lines through every wall, so any two holes in it show the same ones. Only what holes lay bare is made. ]]
local min, max, abs, floor, sqrt = math.min, math.max, math.abs, math.floor, math.sqrt
local Shape = MB.Shape
local cvInner = CreateClientConVar("mb_inside", "1", true, false, "Bars, pipes and cables inside walls", 0, 1)
MB.Leaks = {}

local I0 = MB.Inner
local hash = I0.Hash
MB.Rods = {} -- lengths of bar that were just knocked out

local mats = {}
local function matOf(name)
	if not mats[name] then mats[name] = MB.MakeMat("inner_" .. name, "mapbreaker/" .. name) end
	return mats[name]
end

MB.InnerMat = matOf

--[[ One bar or pipe. path: { x, y, z } along it; n and s: directions of its depth and width. cap: closes the end, torn or open. ]]
local function tube(bins, K, path, n, s, cut, L, cap, seed)
	local m = matOf(K.mat)
	local T = bins[m]
	if not T then T = {} bins[m] = T bins.order[#bins.order + 1] = m end
	local sides, rt = K.sides, K.t or K.r
	local tint = K.tint
	local rings, along = {}, seed * 3.7
	local skip = sides == 4 and math.pi / 4 or 0
	local grow = sides == 4 and 1.4142 or 1
	local function light(x, y, z, nx, ny, nz, k)
		local dep = (x - cut.x) * cut.dx + (y - cut.y) * cut.dy + (z - cut.z) * cut.dz
		dep = max(min(dep / max(cut.depth, 4), 1), 0)
		local w = (1 - 0.35 * dep) * (0.62 + 0.38 * max(-(nx * cut.dx + ny * cut.dy + nz * cut.dz), 0) + 0.2 * nz) * (k or 1)
		local r, g, bl = (L.a[1] * (1 - dep) + L.b[1] * dep) * w, (L.a[2] * (1 - dep) + L.b[2] * dep) * w, (L.a[3] * (1 - dep) + L.b[3] * dep) * w
		if tint then r, g, bl = r * tint[1], g * tint[2], bl * tint[3] end
		return MB.VertexColor(r, g, bl)
	end
	for i, p in ipairs(path) do
		if i > 1 then local q = path[i - 1] along = along + sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2 + (p[3] - q[3]) ^ 2) end
		local ring = {}
		local torn = cap and i == #path and not K.limp
		local a, c = path[max(i - 1, 1)], path[min(i + 1, #path)]
		local dx, dy, dz = c[1] - a[1], c[2] - a[2], c[3] - a[3]
		local l = max(sqrt(dx * dx + dy * dy + dz * dz), 1e-6)
		for k = 0, sides do
			local g = k / sides * 2 * math.pi + skip
			local cs, sn = math.cos(g), math.sin(g)
			local nx, ny, nz = s[1] * cs + n[1] * sn, s[2] * cs + n[2] * sn, s[3] * cs + n[3] * sn
			local x, y, z = p[1] + (s[1] * cs * K.r + n[1] * sn * rt) * grow, p[2] + (s[2] * cs * K.r + n[2] * sn * rt) * grow, p[3] + (s[3] * cs * K.r + n[3] * sn * rt) * grow
			local j = 0
			if torn then j = (hash(seed, k % sides, 3) - 0.6) * K.r * (sides == 4 and 2.6 or 1.1) x, y, z = x + dx / l * j, y + dy / l * j, z + dz / l * j end
			ring[k] = { pos = Vector(x, y, z), normal = Vector(nx, ny, nz), u = k / sides * (sides == 4 and 2 or 1), v = (along + j) / K.len, color = light(x, y, z, nx, ny, nz) }
		end
		rings[i] = ring
	end
	for i = 1, #rings - 1 do
		local A, B = rings[i], rings[i + 1]
		for k = 0, sides - 1 do
			local q = { A[k], A[k + 1], B[k + 1], A[k], B[k + 1], B[k] }
			-- the engine wants triangles clockwise seen from outside
			if (q[2].pos - q[1].pos):Cross(q[3].pos - q[1].pos):Dot(q[1].normal + q[2].normal) > 0 then q[2], q[3], q[5], q[6] = q[3], q[2], q[6], q[5] end
			local t = #T
			for h = 1, 6 do T[t + h] = q[h] end
		end
	end
	if cap then
		local R, p, q = rings[#rings], path[#path], path[#path - 1]
		local d = Vector(p[1] - q[1], p[2] - q[2], p[3] - q[3])
		d:Normalize()
		local shade = K.hollow and 0.12 or 0.75
		local mid = { pos = Vector(p[1], p[2], p[3]) - d * (K.hollow and K.r * 0.8 or 0), normal = d, u = 0.5, v = along / K.len, color = light(p[1], p[2], p[3], d.x, d.y, d.z, shade) }
		for k = 0, sides - 1 do
			local function rim(o) return { pos = o.pos, normal = d, u = o.u, v = o.v, color = light(o.pos.x, o.pos.y, o.pos.z, d.x, d.y, d.z, shade * 1.3) } end
			local a, c = rim(R[k]), rim(R[k + 1])
			if (a.pos - mid.pos):Cross(c.pos - mid.pos):Dot(d) > 0 then a, c = c, a end
			local t = #T
			T[t + 1], T[t + 2], T[t + 3] = mid, a, c
		end
	end
end

-- Works out one line again.
local function trace(b, line, marks)
	local lay, K = line.lay, line.lay.kind
	local d, n, s = lay.dir, lay.n, lay.side
	local P = line.p
	local near, lo, hi = {}, math.huge, -math.huge
	for _, o in ipairs(marks) do
		local x, y, z = o.x - P[1], o.y - P[2], o.z - P[3]
		local t = x * d[1] + y * d[2] + z * d[3]
		if x * x + y * y + z * z - t * t < o.most * o.most then near[#near + 1] = o lo, hi = min(lo, t - Shape.Ext(o, -d[1], -d[2], -d[3])), max(hi, t + Shape.Ext(o, d[1], d[2], d[3])) end
	end
	local bins = { order = {} }
	line.bins = bins
	if #near == 0 then return end
	local a, z = max(lo, line.a), min(hi, line.z)
	local step = 1.25
	local from, cut
	local function open(t)
		local x, y, w = P[1] + d[1] * t, P[2] + d[2] * t, P[3] + d[3] * t
		for _, o in ipairs(near) do if Shape.Field(o, x, y, w) < 0 then return o.cut end end
		for _, f in ipairs(b.fallen or {}) do if MB.CSG.Contains(f, x, y, w, 0.5) then return near[1].cut end end
	end
	local function at(t, side, deep, drop) return { P[1] + d[1] * t + s[1] * side + n[1] * deep, P[2] + d[2] * t + s[2] * side + n[2] * deep, P[3] + d[3] * t + s[3] * side + n[3] * deep - (drop or 0) } end
	local function run(t0, t1, c, open0, open1)
		MB.Rest()
		local L = MB.CutLight(c)
		local len = t1 - t0
		local worn = I0.Broken(b, line, t0, t1)
		if not worn and len <= K.span * (0.8 + 0.4 * line.h) and not open0 and not open1 then
			local path = {}
			local parts = K.limp and max(floor(len / 3), 2) or 1
			for i = 0, parts do
				local t = i / parts
				path[#path + 1] = at(t0 - 1 + (len + 2) * t, 0, 0, K.limp and math.sin(t * math.pi) * len * 0.05 or 0)
			end
			tube(bins, K, path, n, s, c, L, false, line.h)
			return
		end
		if not worn and K.far and len <= K.far and line.h > 0.55 and not open0 and not open1 then -- steel that held, but was pushed out of shape
			local path, parts = {}, max(floor(len / 6), 4)
			local push, out = (line.h - 0.775) * len * 0.35, min(len * 0.05, max(lay.p.deep - 1.2, 0))
			for i = 0, parts do
				local t = i / parts
				local w = math.sin(t * math.pi) ^ 2
				path[#path + 1] = at(t0 - 1 + (len + 2) * t, push * w, out * w)
			end
			tube(bins, K, path, n, s, c, L, false, line.h)
			return
		end
		if worn and I0.Lasered(b, line, t0, t1) then return end -- cut clean off
		-- went along with a piece that was sawn out: cut off clean, and nothing left over to fly about
		local laser = c.kind == "laser"
		for _, o in ipairs(near) do laser = laser or o.cut.kind == "laser" end
		if laser and b.fallen then
			for i = 1, 3 do
				local t = t0 + len * i / 4
				local x, y, w = P[1] + d[1] * t, P[2] + d[2] * t, P[3] + d[3] * t
				for _, f in ipairs(b.fallen) do if MB.CSG.Contains(f, x, y, w, 0.5) then return end end
			end
		end
		-- broken: what is left at both ends is bent, mostly the way the blow went
		local mid, old = (t0 + t1) / 2, false
		line.gone = line.gone or {}
		for _, g in ipairs(line.gone) do if g > t0 and g < t1 then old = true end end
		if not old then
			line.gone[#line.gone + 1] = mid
			if len > 9 and not K.limp then MB.Rods[#MB.Rods + 1] = { kind = K, pos = Vector(P[1] + d[1] * mid, P[2] + d[2] * mid, P[3] + d[3] * mid), dir = Vector(d[1], d[2], d[3]), len = min(len * 0.5, 34), push = Vector(c.dx, c.dy, c.dz) } end
		end
		for e = 1, 2 do
			if not (e == 1 and open0) and not (e == 2 and open1) then
				local h1, h2, h3 = hash(line.h, e, floor((e == 1 and t0 or t1) / 6)), hash(line.h, e, 5), hash(e, line.h, 9)
				local stub = min(K.stub[1] + (K.stub[2] - K.stub[1]) * h1, len * 0.42)
				local dir = e == 1 and 1 or -1
				local base = e == 1 and t0 or t1
				local lean = K.bend * stub * (0.4 + 0.9 * h2)
				local side = (h3 * 2 - 1) * lean
				local deep = min((h2 - 0.65) * lean * 1.3, max(lay.p.deep - 1.2, 0))
				local path = { at(base - dir, 0, 0) }
				local parts = K.bend > 0.1 and max(4, floor(stub / 2.5)) or 1
				for i = 1, parts do
					local t = i / parts
					local q = t * t
					path[#path + 1] = at(base + dir * stub * (t - (K.limp and 0.35 * q or 0.12 * q * K.bend)), side * q, deep * q, K.limp and stub * 0.55 * q or 0)
				end
				tube(bins, K, path, n, s, c, L, true, line.h + e)
				if K.leak and not line.leaked and (K.leak ~= "spark" or h1 > 0.3) then
					line.leaked = true
					local p, q = path[#path], path[#path - 1]
					local v = Vector(p[1] - q[1], p[2] - q[2], p[3] - q[3])
					v:Normalize()
					MB.Leaks[#MB.Leaks + 1] = { kind = K.leak, pos = Vector(p[1], p[2], p[3]), dir = v, out = Vector(-c.dx, -c.dy, -c.dz), size = K.r }
				end
			end
		end
	end
	local found = MB.Look.Scan(P, d, a, z, step, near, b.fallen)
	if found then
		for i = 1, #found, 3 do
			local t0, t1 = found[i], found[i + 1]
			run(t0, min(t1, z), near[found[i + 2]].cut, t0 <= line.a + 0.01, t1 > z and z >= line.z - 0.01)
		end
		return
	end
	local t, count = a, 0
	while true do
		local c = t <= z and open(t)
		if c then
			if not from then from, cut = t, c end
		elseif from then
			run(from, min(t, z), cut, from <= line.a + 0.01, t > z and z >= line.z - 0.01)
			from = nil
		end
		if t > z then break end
		t = t + step
		count = count + 1
		if count % 8 == 0 then MB.Rest() end
	end
end

local warm = {}
--[[ Called when a wall got new holes, marks[first] and on. v.inner keeps the lines found so far. Returns true if anything changed. ]]
function MB.Innards(b, cat, v, marks, first)
	if not cvInner:GetBool() then return end
	local I = v.inner
	if not I then I = { lines = {}, bundles = {} } v.inner = I first = 1 end
	local redo = {}
	for m = first, #marks do
		local o = marks[m]
		for _, lay in ipairs(I0.Layers(b, cat)) do
			local n, s, p = lay.n, lay.side, lay.p
			local off = o.x * n[1] + o.y * n[2] + o.z * n[3] - lay.d
			if off < Shape.Ext(o, -n[1], -n[2], -n[3]) and -off < Shape.Ext(o, n[1], n[2], n[3]) then
				local s0, s1 = Shape.Ext(o, -s[1], -s[2], -s[3]), Shape.Ext(o, s[1], s[2], s[3])
				local c = o.x * s[1] + o.y * s[2] + o.z * s[3]
				for k = floor((c - s0 - p.off) / p.gap) + 1, floor((c + s1 - p.off) / p.gap) do
					local id = lay.id * 100000 + k
					local line = I.lines[id]
					if line == nil then
						line = I0.Line(b, lay, k, o.x, o.y, o.z) or false
						I.lines[id] = line
						if line then -- a dozen neighbours are drawn as one
							local key = lay.id * 1000 + floor(k / 12) % 1000
							line.bundle = I.bundles[key] or { lines = {} }
							I.bundles[key] = line.bundle
							line.bundle.lines[#line.bundle.lines + 1] = line
						end
					end
					if line then redo[line] = true end
				end
			end
		end
	end
	if b.snapped then
		for _, line in pairs(I.lines) do
			if line then
				local P, d = line.p, line.lay.dir
				for _, c in ipairs(b.snapped) do
					local x, y, z = c.x - P[1], c.y - P[2], c.z - P[3]
					local t = x * d[1] + y * d[2] + z * d[3]
					if x * x + y * y + z * z - t * t < (c.r + 1) ^ 2 then redo[line] = true end
				end
			end
		end
		b.snapped = nil
	end
	if not next(redo) then return end
	local again = {}
	for line in pairs(redo) do line.bins = nil again[line.bundle] = true end
	for B in pairs(again) do
		-- the triangles of bars are only remembered where the last shots fell
		for i = #warm, 1, -1 do if warm[i] == B then table.remove(warm, i) end end
		warm[#warm + 1] = B
		if #warm > 24 then for _, line in ipairs(table.remove(warm, 1).lines) do line.bins = nil end end
		for _, line in ipairs(B.lines) do if not line.bins then trace(b, line, marks) MB.Rest() end end
		local bins = { order = {} }
		for _, line in ipairs(B.lines) do
			for _, m in ipairs(line.bins and line.bins.order or {}) do
				local T, S = bins[m], line.bins[m]
				if not T then T = {} bins[m] = T bins.order[#bins.order + 1] = m end
				local t = #T
				for i = 1, #S do T[t + i] = S[i] end
			end
		end
		B.bins, B.fresh = bins, true
	end
	return true
end
