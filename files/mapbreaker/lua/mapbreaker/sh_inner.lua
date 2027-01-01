--[[ What real walls have inside, for server and clients alike: where the bars and pipes run, which of them lie bare, and which are broken. ]]
local min, max, abs, floor, sqrt = math.min, math.max, math.abs, math.floor, math.sqrt
local I = {}
MB.Inner = I

-- r: half width (along the wall), t: half depth, sides, span: longest bare stretch that stays whole, stub: what sticks out once it broke
local kinds = {
	rebar = { name = "Steel bar", tough = 1, mat = "rebar", r = 0.55, sides = 6, span = 32, far = 64, stub = { 7, 24 }, bend = 0.42, len = 7 },
	copper = { name = "Copper pipe", tough = 0.35, mat = "copper", r = 0.8, sides = 8, span = 24, stub = { 4, 15 }, bend = 0.25, len = 24, leak = "water" },
	pvc = { name = "Drain pipe", tough = 0.2, mat = "pvc", r = 2, sides = 10, span = 24, stub = { 3, 13 }, bend = 0.05, len = 40, leak = "water", hollow = true },
	iron = { name = "Water pipe", tough = 0.8, mat = "iron", r = 1.6, sides = 10, span = 34, stub = { 4, 14 }, bend = 0.12, len = 32, leak = "water", hollow = true },
	conduit = { name = "Cable pipe", tough = 0.5, mat = "steel", r = 0.9, sides = 8, span = 28, stub = { 4, 14 }, bend = 0.2, len = 24, hollow = true },
	red = { name = "Cable", tough = 0.08, mat = "wire", tint = { 0.85, 0.12, 0.1 }, r = 0.28, sides = 5, span = 24, stub = { 7, 24 }, bend = 0.9, len = 12, leak = "spark", limp = true },
	blue = { name = "Cable", tough = 0.08, mat = "wire", tint = { 0.12, 0.25, 0.85 }, r = 0.28, sides = 5, span = 24, stub = { 7, 24 }, bend = 0.8, len = 12, limp = true },
	yellow = { name = "Cable", tough = 0.08, mat = "wire", tint = { 0.85, 0.75, 0.15 }, r = 0.28, sides = 5, span = 24, stub = { 7, 24 }, bend = 1, len = 12, limp = true },
	stud = { name = "Stud", tough = 0.35, mat = "stud", r = 1.8, t = 1.7, sides = 4, span = 34, stub = { 3, 13 }, bend = 0, len = 40 },
}

local function hash(a, b, c)
	local v = math.sin(a * 12.9898 + b * 78.233 + c * 37.719) * 43758.5453
	return v - floor(v)
end

--[[ What is in this wall: a list of { kind, up = runs up (or along the first floor axis), at = spacing, off = shift, deep = under the surface, odds } ]]
local function plan(cat, T)
	local out = {}
	local d = min(T / 2, 5)
	local function add(kind, up, gap, off, deep, odds, group) out[#out + 1] = { kind = kind, up = up, gap = gap, off = off, deep = min(deep, T - 1.2), odds = odds or 1, group = group or #out + 1 } end
	if cat == "concrete" or cat == "tile" then
		if T >= 5 then
			add("rebar", true, 14, 3, d)
			add("rebar", false, 14, 5, d - 1.05)
		end
		if T >= 7 then
			add("pvc", true, 80, 40, d + 3.2, 0.65)
			add("conduit", true, 64, 10, d + 2.2, 0.55)
			add("iron", false, 84, 60, d + 3, 0.55)
		end
	elseif cat == "brick" then
		if T >= 6 then
			add("copper", true, 60, 20, d, 0.7, 50) add("copper", true, 60, 24, d, 0.7, 50)
			add("iron", false, 84, 30, d + 1.5, 0.55)
			add("conduit", true, 72, 52, d - 1, 0.6)
			add("red", false, 60, 12, d - 1.4, 0.6, 51) add("blue", false, 60, 12.7, d - 1.4, 0.6, 51)
		end
	elseif cat == "plaster" then
		if T >= 4 then
			add("stud", true, 30, 0, d)
			add("stud", false, 88, 44, d)
		end
		if T >= 2.5 then
			local w = max(d - 2.4, 0.9)
			add("red", false, 60, 18, w, 0.7, 51) add("blue", false, 60, 18.8, w, 0.7, 51) add("yellow", false, 60, 17.3, w - 0.25, 0.7, 51)
			add("copper", true, 60, 11, max(d - 1.6, 1.1), 0.5, 50) add("copper", true, 60, 15, max(d - 1.6, 1.1), 0.5, 50)
		end
		if T >= 8 then add("pvc", true, 120, 78, d + 0.5, 0.5) end
	elseif cat == "wood" and T >= 3.5 then
		add("red", false, 70, 20, d, 0.45, 51) add("yellow", false, 70, 20.8, d, 0.45, 51)
		if T >= 6 then add("copper", true, 90, 33, d, 0.35) end
	end
	return out
end

-- The big faces of a wall, each with its own layers underneath.
local function layersOf(b, cat)
	if b.inner then return b.inner end
	local L = {}
	b.inner = L
	if b.earthly or b.disp or b.glass or b.sky then return L end
	for i, f in ipairs(b.base) do
		local nx, ny, nz, d = f[1], f[2], f[3], f[4]
		local low, wide = d, 0
		for _, g in ipairs(b.base) do for _, p in ipairs(g.pts) do low = min(low, nx * p[1] + ny * p[2] + nz * p[3]) end end
		for _, p in ipairs(f.pts) do for _, q in ipairs(f.pts) do wide = max(wide, (p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2 + (p[3] - q[3]) ^ 2) end end
		local T = d - low
		wide = sqrt(wide)
		if wide > 40 and wide > T * 0.7 then
			local twin = false -- a thin wall has one set of insides, not one from each side
			if T < 13 then for k = 1, i - 1 do local g = b.base[k] if g[1] * nx + g[2] * ny + g[3] * nz < -0.98 then twin = true break end end end
			if not twin then
				local ux, uy, uz
				if abs(nz) < 0.8 then ux, uy, uz = -nx * nz, -ny * nz, 1 - nz * nz else ux, uy, uz = 1 - nx * nx, -nx * ny, -nx * nz end
				local l = sqrt(ux * ux + uy * uy + uz * uz)
				ux, uy, uz = ux / l, uy / l, uz / l
				local sx, sy, sz = uy * nz - uz * ny, uz * nx - ux * nz, ux * ny - uy * nx
				for k, p in ipairs(plan(cat, T)) do
					local x, y, z, ax, ay, az = ux, uy, uz, sx, sy, sz -- runs along, spread across
					if not p.up then x, y, z, ax, ay, az = sx, sy, sz, ux, uy, uz end
					L[#L + 1] = { p = p, kind = kinds[p.kind], n = { nx, ny, nz }, dir = { x, y, z }, side = { ax, ay, az }, d = d - p.deep, id = i * 100 + k, key = floor(d) + (p.up and 7 or 0) }
				end
			end
		end
	end
	return L
end

-- Part of a line that lies within the wall.
local function clipLine(b, px, py, pz, d, r)
	local a, z = -math.huge, math.huge
	for _, f in ipairs(b.base) do
		local s = f[1] * d[1] + f[2] * d[2] + f[3] * d[3]
		local e = f[4] - r - (f[1] * px + f[2] * py + f[3] * pz)
		if abs(s) < 1e-5 then if e < 0 then return end
		elseif s > 0 then z = min(z, e / s) else a = max(a, e / s) end
	end
	if a < z then return a, z end
end

I.Hash, I.Layers = hash, layersOf

-- Bar number k of a layer, with its middle point as near to x, y, z as it gets.
function I.Line(b, lay, k, x, y, z)
	local p, n, s, d = lay.p, lay.n, lay.side, lay.dir
	if p.odds < 1 and hash(k, p.group, lay.key) >= p.odds then return end
	local w, along = k * p.gap + p.off, x * d[1] + y * d[2] + z * d[3]
	local P = { n[1] * lay.d + s[1] * w + d[1] * along, n[2] * lay.d + s[2] * w + d[2] * along, n[3] * lay.d + s[3] * w + d[3] * along }
	local a, e = clipLine(b, P[1], P[2], P[3], d, 0.3)
	if a and e - a > 6 then return { lay = lay, p = P, a = a, z = e, h = hash(k, lay.id, lay.key) } end
end

-- How hard each kind of hole is on the bars in it. Steel gives way at 1.
local force = { burn = 0.8, breach = 3, torch = 3, blast = 1.3, smash = 0.7, fail = 1.2, sledge = 0.5, drill = 0.55, heavy = 0.5, pick = 0.35, rifle = 0.3, bullet = 0.15, shot = 0.12, gouge = 0.12 }
-- Does a laser cut go through this stretch of a bar?
function I.Lasered(b, line, t0, t1)
	local P, d = line.p, line.lay.dir
	for _, c in ipairs(b.cuts or {}) do
		if c.kind == "laser" then
			local box = c.box or MB.LaserBox(c)
			c.box = box
			local a, z = t0, t1
			for i = 1, #box do
				local f = box[i]
				local s = f[1] * d[1] + f[2] * d[2] + f[3] * d[3]
				local e = f[4] - (f[1] * P[1] + f[2] * P[2] + f[3] * P[3])
				if abs(s) < 1e-6 then if e < 0 then a = math.huge end
				elseif s > 0 then z = min(z, e / s) else a = max(a, e / s) end
			end
			if a < z then return true end
		end
	end
	return false
end

--[[ Is this stretch of a bar broken? b.cuts holds every hole made in the brush, the same on server and clients. ]]
function I.Broken(b, line, t0, t1)
	local cuts, cat = b.cuts, MB.Cat(MB.World, b)
	if not cuts then return false end
	if I.Lasered(b, line, t0, t1) then return true end
	local P, d, tough = line.p, line.lay.dir, line.lay.kind.tough
	local n = max(floor((t1 - t0) / 4), 1)
	for i = 0, n do
		local t = t0 + (t1 - t0) * (i + 0.5) / (n + 1)
		local x, y, z = P[1] + d[1] * t, P[2] + d[2] * t, P[3] + d[3] * t
		local sum = 0
		for k = 1, #cuts do
			local c = cuts[k]
			local ex, ey, ez = x - c.x, y - c.y, z - c.z
			local l = ex * ex + ey * ey + ez * ez
			if c.kind == "snap" then if l < c.r * c.r then return true end
			else
				local f, fit = force[c.kind], MB.Fit(c.kind, cat)
				if f and fit then
					local r, deep = c.r * fit.w, c.depth * fit.d
					local dep = ex * c.dx + ey * c.dy + ez * c.dz
					local q = max(l - dep * dep, 0) / (r * r) + dep * dep / (deep * deep)
					if q < 1 then sum = sum + f * (c.kind == "blast" and c.r / 45 or 1) * (1 - q * q) end
				end
			end
		end
		if sum >= tough then return true end
	end
	return false
end

-- Does a bare stretch of this length hold by itself?
function I.Holds(line, len)
	local K = line.lay.kind
	return len <= K.span * (0.8 + 0.4 * line.h) or K.far and len <= K.far and line.h > 0.55
end

--[[ The first bare bar or pipe on a line of sight, if any: { pos, kind, key, dist }. ]]
function MB.BarAt(src, dir, reach, wide)
	local W = MB.World
	if not W or not W.cats or W.goneCount == 0 then return end
	local e = src + dir * reach
	local best
	for _, b in ipairs(MB.BrushesIn(W, { min(src.x, e.x) - 1, min(src.y, e.y) - 1, min(src.z, e.z) - 1 }, { max(src.x, e.x) + 1, max(src.y, e.y) + 1, max(src.z, e.z) + 1 })) do
		if b.cuts and not b.disp and not b.glass then
			for _, lay in ipairs(layersOf(b, MB.Cat(W, b))) do
				local n, s, K, p = lay.n, lay.side, lay.kind, lay.p
				local v = n[1] * dir.x + n[2] * dir.y + n[3] * dir.z
				local t = abs(v) > 0.12 and (lay.d - (n[1] * src.x + n[2] * src.y + n[3] * src.z)) / v or -1
				if t > 0 and t < (best and best.dist or reach) then
					local x, y, z = src.x + dir.x * t, src.y + dir.y * t, src.z + dir.z * t
					local c = x * s[1] + y * s[2] + z * s[3] - p.off
					local k = floor(c / p.gap + 0.5)
					if abs(k * p.gap - c) < K.r + (wide or 2) then
						local line = I.Line(b, lay, k, x, y, z)
						if line and line.a < 0 and line.z > 0 then
							local P, d = line.p, lay.dir
							local function bare(u) return MB.GoneAt(P[1] + d[1] * u, P[2] + d[2] * u, P[3] + d[3] * u, 0.4) end
							if bare(0) then
								local lo, hi = 0, 0
								while lo > -70 and lo > line.a and bare(lo - 1.5) do lo = lo - 1.5 end
								while hi < 70 and hi < line.z and bare(hi + 1.5) do hi = hi + 1.5 end
								if hi - lo >= 3 and I.Holds(line, hi - lo) and not I.Broken(b, line, lo, hi) then
									best = { pos = Vector(P[1], P[2], P[3]), kind = K, dist = t, dir = Vector(d[1], d[2], d[3]),
										key = lay.id * 100000 + k .. ":" .. floor(b.mn[1]) .. "," .. floor(b.mn[2]) .. "," .. floor(b.mn[3]) .. ":" .. floor((d[1] * P[1] + d[2] * P[2] + d[3] * P[3] + (lo + hi) / 2) / 24) }
								end
							end
						end
					end
				end
			end
		end
	end
	if best and best.dist > 4 then -- not through a wall
		local q = best.pos - dir * 2
		local f = MB.Sweep(src.x, src.y, src.z, q.x, q.y, q.z)
		if f < 0.98 then return end
	end
	return best
end
