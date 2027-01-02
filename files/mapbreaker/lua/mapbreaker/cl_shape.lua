--[[ The shape you see. Collision uses simple solids; the picture uses "blobs": rounded, ragged bowls.
     A blob is a stretched ball whose radius wobbles with noise. Everything inside of one is gone. ]]
local CSG = MB.CSG
local min, max, abs, floor, sqrt = math.min, math.max, math.abs, math.floor, math.sqrt
local Shape = {}
MB.Shape = Shape

local perm, val = {}, {}
do
	local rnd = MB.Random(9173)
	for i = 0, 255 do perm[i] = i val[i] = rnd(-1, 1) end
	for i = 255, 1, -1 do local j = floor(rnd() * (i + 1)) perm[i], perm[j] = perm[j], perm[i] end
end
local function noise(x, y, z)
	local x0, y0, z0 = floor(x), floor(y), floor(z)
	local fx, fy, fz = x - x0, y - y0, z - z0
	fx, fy, fz = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy), fz * fz * (3 - 2 * fz)
	local a, b = perm[x0 % 256], perm[(x0 + 1) % 256]
	local aa, ab, ba, bb = perm[(a + y0) % 256], perm[(a + y0 + 1) % 256], perm[(b + y0) % 256], perm[(b + y0 + 1) % 256]
	-- no function in here: making one on every call keeps LuaJIT from compiling this, and everything that uses it
	local p, q = val[(aa + z0) % 256], val[(ab + z0) % 256]
	local l0, l1 = p + (val[(ba + z0) % 256] - p) * fx, q + (val[(bb + z0) % 256] - q) * fx
	p, q = val[(aa + z0 + 1) % 256], val[(ab + z0 + 1) % 256]
	local h0, h1 = p + (val[(ba + z0 + 1) % 256] - p) * fx, q + (val[(bb + z0 + 1) % 256] - q) * fx
	local l, h = l0 + (l1 - l0) * fy, h0 + (h1 - h0) * fy
	return l + (h - l) * fz
end
Shape.Noise = noise

-- How far a blob can reach from its middle in one direction. Tight, also for long narrow ones.
local function ext(o, x, y, z)
	if o.box then
		local c = x * o.dx + y * o.dy + z * o.dz
		return abs(x * o.ux + y * o.uy + z * o.uz) * o.ru + abs(x * o.vx + y * o.vy + z * o.vz) * o.rv + abs(c) * (c < 0 and o.f or o.d)
	end
	local a, b, c = (x * o.ux + y * o.uy + z * o.uz) * o.ru, (x * o.vx + y * o.vy + z * o.vz) * o.rv, x * o.dx + y * o.dy + z * o.dz
	c = c * (c < 0 and o.f or o.d)
	return sqrt(a * a + b * b + c * c) * o.grow
end
Shape.Ext = ext

-- fit: MB.Fit of the cut and the material
function Shape.Blob(cut, fit)
	cut.blobs = cut.blobs or {}
	local o = cut.blobs[fit]
	if o then return o end
	if cut.kind == "laser" then
		local box, A, half = MB.LaserBox(cut)
		o = { cut = cut, box = box, r = cut.r, d = cut.depth, f = 2, x = cut.x, y = cut.y, z = cut.z, a = 0, p = 9, n = 14, grow = 1, ru = cut.r, rv = half, s = 0, mn = box.mn, mx = box.mx }
		o.ux, o.uy, o.uz, o.vx, o.vy, o.vz, o.dx, o.dy, o.dz = unpack(A)
		o.most = sqrt(cut.r * cut.r + half * half + cut.depth * cut.depth)
		cut.blobs[fit] = o
		return o
	end
	local r, d = cut.r * fit.w, cut.depth * fit.d
	local k = min(r, d) * 0.08
	o = { cut = cut, r = r, d = d, f = r * 0.6, x = cut.x - cut.dx * k, y = cut.y - cut.dy * k, z = cut.z - cut.dz * k, a = fit.a, p = fit.p }
	o.ux, o.uy, o.uz, o.vx, o.vy, o.vz = CSG.Basis(cut.dx, cut.dy, cut.dz)
	o.dx, o.dy, o.dz = cut.dx, cut.dy, cut.dz
	o.ru, o.rv = MB.Grain(fit, r, o.uz, o.vz)
	o.s = cut.seed % 9973 * 0.37
	o.grow = (fit.p > 2 and 1.2 or 1) * (1 + 0.31 * o.a)
	o.most = max(o.ru, o.rv, d) * o.grow
	o.mn, o.mx = { o.x - ext(o, -1, 0, 0), o.y - ext(o, 0, -1, 0), o.z - ext(o, 0, 0, -1) }, { o.x + ext(o, 1, 0, 0), o.y + ext(o, 0, 1, 0), o.z + ext(o, 0, 0, 1) }
	cut.blobs[fit] = o
	return o
end

-- Radius in a direction given in the blob's own axes.
local function radius(o, a, b, c)
	local d = c < 0 and o.f or o.d
	local g, h = sqrt(a * a / (o.ru * o.ru) + b * b / (o.rv * o.rv)), abs(c) / d
	local m = max(g, h)
	local e = 1 / (m * ((g / m) ^ o.p + (h / m) ^ o.p) ^ (1 / o.p))
	local s = o.s
	return e * (1 + o.a * (0.15 * noise(a * 1.7 + s, b * 1.7, c * 1.7) + 0.1 * noise(a * 4.1, b * 4.1 + s, c * 4.1) + 0.06 * noise(a * 9.7, b * 9.7, c * 9.7 + s)))
end

--[[ The ball as triangles. Both the bowl you see and the edge cut in the wall come from these, so they always meet.
     Every triangle knows its three neighbours and how to turn a direction into corner weights. ]]
local function shell(o)
	local n = o.r < 7 and 14 or o.r < 16 and 22 or o.r < 45 and 32 or 44
	local rows = floor(n * 0.62)
	local V, T, first = {}, {}, {}
	for i = 0, rows do
		local th = i / rows * math.pi
		-- rows are spread evenly over the stretched shape, so long narrow holes get their share
		local c, s = math.cos(th), math.sin(th)
		c, s = c * (c < 0 and o.f or o.d), s * o.r
		local l = sqrt(c * c + s * s)
		c, s = c / l, s / l
		local c0 = c
		V[i] = {}
		for j = 0, n - 1 do
			if (i == 0 or i == rows) and j > 0 then V[i][j] = V[i][0] else
				local ph = (j + (i % 2) * 0.5) / n * 2 * math.pi
				local a, b = s * math.cos(ph), s * math.sin(ph)
				local R = radius(o, a, b, c)
				a, b, c = a * R, b * R, c * R
				V[i][j] = { o.x + o.ux * a + o.vx * b + o.dx * c, o.y + o.uy * a + o.vy * b + o.dy * c, o.z + o.uz * a + o.vz * b + o.dz * c, 0, 0, 0, id = i * n + j, a = a, b = b, c = c }
				c = c0
			end
		end
	end
	local edges = {}
	local function tri(p, q, r)
		if p == q or q == r or p == r then return end
		-- weights of a direction: the inverse of the three corners
		local qa, qb, qc = q.b * r.c - q.c * r.b, q.c * r.a - q.a * r.c, q.a * r.b - q.b * r.a
		local det = p.a * qa + p.b * qb + p.c * qc
		if abs(det) < 1e-9 then return end
		local t = { p, q, r,
			qa / det, qb / det, qc / det,
			(r.b * p.c - r.c * p.b) / det, (r.c * p.a - r.a * p.c) / det, (r.a * p.b - r.b * p.a) / det,
			(p.b * q.c - p.c * q.b) / det, (p.c * q.a - p.a * q.c) / det, (p.a * q.b - p.b * q.a) / det }
		T[#T + 1] = { p, q, r }
		for k = 1, 3 do
			local e, f = t[k % 3 + 1].id, t[(k + 1) % 3 + 1].id
			local key = min(e, f) * 8192 + max(e, f)
			local g = edges[key]
			if g then t[12 + k] = g[1] g[1][12 + g[2]] = t else edges[key] = { t, k } end
		end
		local ux, uy, uz, vx, vy, vz = q[1] - p[1], q[2] - p[2], q[3] - p[3], r[1] - p[1], r[2] - p[2], r[3] - p[3]
		local nx, ny, nz = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
		if nx * (o.x - p[1]) + ny * (o.y - p[2]) + nz * (o.z - p[3]) < 0 then nx, ny, nz = -nx, -ny, -nz end
		p[4], p[5], p[6] = p[4] + nx, p[5] + ny, p[6] + nz
		q[4], q[5], q[6] = q[4] + nx, q[5] + ny, q[6] + nz
		r[4], r[5], r[6] = r[4] + nx, r[5] + ny, r[6] + nz
		return t
	end
	for i = 0, rows - 1 do
		for j = 0, n - 1 do
			local k = (j + 1) % n
			local s, t
			if i % 2 == 0 then s, t = tri(V[i][j], V[i + 1][j], V[i][k]), tri(V[i][k], V[i + 1][j], V[i + 1][k])
			else s, t = tri(V[i][j], V[i + 1][j], V[i + 1][k]), tri(V[i][j], V[i + 1][k], V[i][k]) end
			first[i * n + j] = s or t
		end
	end
	for i = 0, rows do
		for j = 0, (i == 0 or i == rows) and 0 or n - 1 do
			local v = V[i][j]
			local l = max(sqrt(v[4] * v[4] + v[5] * v[5] + v[6] * v[6]), 1e-9)
			v[4], v[5], v[6] = v[4] / l, v[5] / l, v[6] / l
		end
	end
	o.tris, o.first, o.n, o.rows = T, first, n, rows
	return T
end
local function boxShell(o)
	local T = {}
	for i, f in ipairs(o.box) do
		if i ~= 6 then -- the sixth is the open mouth
			local V = {}
			for k, p in ipairs(f.pts) do V[k] = { p[1], p[2], p[3], -f[1], -f[2], -f[3] } end
			for k = 2, #V - 1 do T[#T + 1] = { V[1], V[k], V[k + 1] } end
		end
	end
	o.tris = T
	return T
end
Shape.Surface = function(o) return o.tris or (o.box and boxShell or shell)(o) end

-- Below 0 inside, above 0 outside, 0 exactly on the triangles.
local function field(o, x, y, z)
	x, y, z = x - o.x, y - o.y, z - o.z
	if o.box then
		local c = x * o.dx + y * o.dy + z * o.dz
		return max(abs(x * o.ux + y * o.uy + z * o.uz) / o.ru, abs(x * o.vx + y * o.vy + z * o.vz) / o.rv, c < 0 and -c / o.f or c / o.d) - 1
	end
	local l = sqrt(x * x + y * y + z * z)
	if l < 0.001 then return -1 end
	if l > o.most * 1.2 then return l / o.most end
	if not o.tris then shell(o) end
	local a, b, c = x * o.ux + y * o.uy + z * o.uz, x * o.vx + y * o.vy + z * o.vz, x * o.dx + y * o.dy + z * o.dz
	local i = max(min(floor(math.atan2(sqrt(a * a + b * b) / o.r, c / (c < 0 and o.f or o.d)) / math.pi * o.rows), o.rows - 1), 0)
	local t = o.first[i * o.n + floor((math.atan2(b, a) / (2 * math.pi) % 1) * o.n) % o.n]
	local w1, w2, w3
	for _ = 1, 40 do
		w1, w2, w3 = a * t[4] + b * t[5] + c * t[6], a * t[7] + b * t[8] + c * t[9], a * t[10] + b * t[11] + c * t[12]
		local m = min(w1, w2, w3)
		if m >= -1e-9 then break end
		t = m == w1 and t[13] or m == w2 and t[14] or t[15] or t
	end
	return w1 + w2 + w3 - 1
end
Shape.Field = field

local function lerp(p, q, t)
	local v = { p[1] + (q[1] - p[1]) * t, p[2] + (q[2] - p[2]) * t, p[3] + (q[3] - p[3]) * t }
	if p[4] and q[4] then v[4], v[5], v[6] = p[4] + (q[4] - p[4]) * t, p[5] + (q[5] - p[5]) * t, p[6] + (q[6] - p[6]) * t end
	if p.src then v[7], v[8], v.src = p[7] + (q[7] - p[7]) * t, p[8] + (q[8] - p[8]) * t, p.src end
	return v
end

-- Splits a polygon by a plane: what is behind (n.p <= d), what is in front.
local function byPlane(pts, nx, ny, nz, d)
	local n = #pts
	local lo, hi, D = math.huge, -math.huge, {}
	for i = 1, n do
		local p = pts[i]
		local e = p[1] * nx + p[2] * ny + p[3] * nz - d
		D[i] = e
		if e < lo then lo = e end
		if e > hi then hi = e end
	end
	if hi <= 0.001 then return pts end
	if lo >= -0.001 then return nil, pts end
	local A, B = {}, {}
	local prev, dp = pts[n], D[n]
	for i = 1, n do
		local cur, dc = pts[i], D[i]
		if (dp > 0) ~= (dc > 0) then local m = lerp(prev, cur, dp / (dp - dc)) A[#A + 1] = m B[#B + 1] = m end
		if dc > 0 then B[#B + 1] = cur else A[#A + 1] = cur end
		prev, dp = cur, dc
	end
	return #A >= 3 and A or nil, #B >= 3 and B or nil
end
Shape.ByPlane = byPlane

-- Splits a small polygon by a blob: outside part, inside part.
local function byBlob(pts, o, rim)
	local n, D, lo, hi = #pts, {}, math.huge, -math.huge
	for i = 1, n do
		local p = pts[i]
		local e = field(o, p[1], p[2], p[3])
		D[i] = e
		if e < lo then lo = e end
		if e > hi then hi = e end
	end
	if lo >= 0 then return pts end
	if hi <= 0 then return nil, pts end
	local A, B, cuts = {}, {}, {}
	local prev, dp = pts[n], D[n]
	for i = 1, n do
		local cur, dc = pts[i], D[i]
		if (dp < 0) ~= (dc < 0) then
			-- home in on the edge
			local t0, t1, f0, f1 = 0, 1, dp, dc
			local t = f0 / (f0 - f1)
			for _ = 1, 2 do
				local e = field(o, prev[1] + (cur[1] - prev[1]) * t, prev[2] + (cur[2] - prev[2]) * t, prev[3] + (cur[3] - prev[3]) * t)
				if (e < 0) == (f0 < 0) then t0, f0 = t, e else t1, f1 = t, e end
				if abs(f0 - f1) < 1e-9 then break end
				t = t0 + (t1 - t0) * f0 / (f0 - f1)
			end
			local m = lerp(prev, cur, t)
			A[#A + 1] = m B[#B + 1] = m
			cuts[#cuts + 1] = m
		end
		if dc < 0 then B[#B + 1] = cur else A[#A + 1] = cur end
		prev, dp = cur, dc
	end
	if rim and #cuts == 2 then rim[#rim + 1] = { cuts[1], cuts[2], o } end
	return #A >= 3 and A or nil, #B >= 3 and B or nil
end
Shape.ByBlob = byBlob

local function polyBox(pts)
	local ax, ay, az, bx, by, bz = math.huge, math.huge, math.huge, -math.huge, -math.huge, -math.huge
	for i = 1, #pts do
		local p = pts[i]
		ax, ay, az, bx, by, bz = min(ax, p[1]), min(ay, p[2]), min(az, p[3]), max(bx, p[1]), max(by, p[2]), max(bz, p[3])
	end
	return ax, ay, az, bx, by, bz
end
local function boxHit(o, m, ax, ay, az, bx, by, bz)
	local a, b = o.mn, o.mx
	return a[1] - m <= bx and b[1] + m >= ax and a[2] - m <= by and b[2] + m >= ay and a[3] - m <= bz and b[3] + m >= az
end
function Shape.Near(a, b) return boxHit(a, 0, b.mn[1], b.mn[2], b.mn[3], b.mx[1], b.mx[2], b.mx[3]) end

-- The part of a polygon within a convex solid (grown by m).
function Shape.Within(pts, p, m)
	local ax, ay, az, bx, by, bz = polyBox(pts)
	if not boxHit(p, m, ax, ay, az, bx, by, bz) then return end
	for i = 1, #p do
		local f = p[i]
		pts = byPlane(pts, f[1], f[2], f[3], f[4] + m)
		if not pts then return end
	end
	return pts
end

--[[ Takes a convex solid (grown by m) out of a list of polygons. The cut-out parts are added to gone.
     shy: polygons that lie exactly on one of its sides, facing inwards, stay. Two cuts along the same line share their sides:
     the older cut keeps them. Without that each would take away the other's, and the wall would look hollow. ]]
function Shape.Without(list, p, m, gone, shy)
	local out = {}
	for _, pts in ipairs(list) do
		local ax, ay, az, bx, by, bz = polyBox(pts)
		if not boxHit(p, m, ax, ay, az, bx, by, bz) then out[#out + 1] = pts
		else
			local cur, kept = pts, {}
			for i = 1, #p do
				local f = p[i]
				local q = pts[1]
				local by = shy and q[4] and q[4] * f[1] + q[5] * f[2] + q[6] * f[3] < -0.99 and m - 0.004 or m
				local back, front = byPlane(cur, f[1], f[2], f[3], f[4] + by)
				if front then kept[#kept + 1] = front end
				cur = back
				if not cur then break end
			end
			if cur then
				for _, k in ipairs(kept) do out[#out + 1] = k end
				if gone then gone[#gone + 1] = cur end
			else out[#out + 1] = pts end
		end
	end
	return out
end

-- Takes blobs out of a list of small polygons. Those after skip are newer than the hole these polygons belong to (newer: all are).
function Shape.Carve(list, blobs, skip, gone, rim, newer)
	local rest = MB.Rest or function() end
	for _, o in ipairs(blobs) do
		if o == skip then newer = true
		elseif o.box then
			list = Shape.Without(list, o.box, 0, gone, newer)
			if #list == 0 then break end
		else
			local out = {}
			for i, pts in ipairs(list) do
				if i % 16 == 0 then rest() end
				local ax, ay, az, bx, by, bz = polyBox(pts)
				if boxHit(o, 0, ax, ay, az, bx, by, bz) then
					local a, b = byBlob(pts, o, rim)
					if a then out[#out + 1] = a end
					if b and gone then gone[#gone + 1] = b end
				else out[#out + 1] = pts end
			end
			list = out
			if #list == 0 then break end
		end
	end
	return list
end

-- Chops a polygon into squares of size h, so a ragged edge can run through it.
local function strips(list, x, y, z, h)
	local out = {}
	for n = 1, #list do
		local p = list[n]
		local lo, hi = math.huge, -math.huge
		for i = 1, #p do local e = p[i][1] * x + p[i][2] * y + p[i][3] * z lo, hi = min(lo, e), max(hi, e) end
		local cur = p
		if n % 4 == 0 and MB.Rest then MB.Rest() end
		for k = floor(lo / h) + 1, floor(hi / h) do
			local back, front = byPlane(cur, x, y, z, k * h)
			if back then out[#out + 1] = back end
			cur = front
			if not cur then break end
		end
		if cur then out[#out + 1] = cur end
	end
	return out
end
function Shape.Grid(pts, nx, ny, nz, h)
	local ux, uy, uz, vx, vy, vz = CSG.Basis(nx, ny, nz)
	return strips(strips({ pts }, ux, uy, uz, h), vx, vy, vz, h)
end

-- Cuts the square around a blob out of polygons on one plane: the rest, and the square.
function Shape.Frame(list, o, nx, ny, nz, d)
	local off = o.x * nx + o.y * ny + o.z * nz - d
	if off >= ext(o, -nx, -ny, -nz) or -off >= ext(o, nx, ny, nz) then return list end
	local ux, uy, uz, vx, vy, vz = CSG.Basis(nx, ny, nz)
	local cu, cv = o.x * ux + o.y * uy + o.z * uz, o.x * vx + o.y * vy + o.z * vz
	local edges = { { ux, uy, uz, cu + ext(o, ux, uy, uz) + 0.5 }, { -ux, -uy, -uz, ext(o, -ux, -uy, -uz) + 0.5 - cu }, { vx, vy, vz, cv + ext(o, vx, vy, vz) + 0.5 }, { -vx, -vy, -vz, ext(o, -vx, -vy, -vz) + 0.5 - cv } }
	local rest, inside = {}, nil
	for _, p in ipairs(list) do
		local cur, kept = p, {}
		for _, e in ipairs(edges) do
			local back, front = byPlane(cur, e[1], e[2], e[3], e[4])
			if front then kept[#kept + 1] = front end
			cur = back
			if not cur then break end
		end
		if cur then
			inside = inside or {}
			inside[#inside + 1] = cur
			for _, k in ipairs(kept) do rest[#rest + 1] = k end
		else rest[#rest + 1] = p end
	end
	return rest, inside
end

-- The part of a polygon behind a plane.
function Shape.Behind(p, x, y, z, d) return (byPlane(p, x, y, z, d)) end

---- Rubble ----

local ball -- corners and triangles of a round ball made of 320 triangles
local function getBall()
	if ball then return ball end
	local g = (1 + sqrt(5)) / 2
	local V = { { -1, g, 0 }, { 1, g, 0 }, { -1, -g, 0 }, { 1, -g, 0 }, { 0, -1, g }, { 0, 1, g }, { 0, -1, -g }, { 0, 1, -g }, { g, 0, -1 }, { g, 0, 1 }, { -g, 0, -1 }, { -g, 0, 1 } }
	local T = { { 1, 12, 6 }, { 1, 6, 2 }, { 1, 2, 8 }, { 1, 8, 11 }, { 1, 11, 12 }, { 2, 6, 10 }, { 6, 12, 5 }, { 12, 11, 3 }, { 11, 8, 7 }, { 8, 2, 9 },
		{ 4, 10, 5 }, { 4, 5, 3 }, { 4, 3, 7 }, { 4, 7, 9 }, { 4, 9, 10 }, { 5, 10, 6 }, { 3, 5, 12 }, { 7, 3, 11 }, { 9, 7, 8 }, { 10, 9, 2 } }
	for _ = 1, 2 do
		local mid, N = {}, {}
		local function m(a, b)
			local k = min(a, b) * 4096 + max(a, b)
			if not mid[k] then local p, q = V[a], V[b] V[#V + 1] = { p[1] + q[1], p[2] + q[2], p[3] + q[3] } mid[k] = #V end
			return mid[k]
		end
		for i = 1, #V do local v = V[i] local l = sqrt(v[1] ^ 2 + v[2] ^ 2 + v[3] ^ 2) v[1], v[2], v[3] = v[1] / l, v[2] / l, v[3] / l end
		for _, t in ipairs(T) do
			local a, b, c = m(t[1], t[2]), m(t[2], t[3]), m(t[3], t[1])
			N[#N + 1] = { t[1], a, c } N[#N + 1] = { a, t[2], b } N[#N + 1] = { c, b, t[3] } N[#N + 1] = { a, b, c }
		end
		T = N
	end
	for i = 1, #V do local v = V[i] local l = sqrt(v[1] ^ 2 + v[2] ^ 2 + v[3] ^ 2) v[1], v[2], v[3] = v[1] / l, v[2] / l, v[3] / l end
	ball = { V, T }
	return ball
end

-- How each material breaks: length, width, height, how many chipped faces, how rough.
local crumbs = {
	concrete = { 1, 0.85, 0.7, 11, 0.12 }, rock = { 1, 0.85, 0.7, 12, 0.12 }, brick = { 1, 0.72, 0.55, 9, 0.1, true }, plaster = { 1, 0.8, 0.3, 9, 0.08 }, tile = { 1, 0.8, 0.22, 8, 0.04 },
	wood = { 1, 0.17, 0.13, 7, 0.1 }, metal = { 1, 0.55, 0.09, 7, 0.05 }, dirt = { 1, 0.9, 0.75, 16, 0.2 }, glass = { 1, 0.6, 0.05, 6, 0 },
}
--[[ One chipped lump, about 1 across from its middle. Corners are { x, y, z, nx, ny, nz, u, v }, three in a row per triangle. ]]
function Shape.Rubble(cat, seed)
	local c = crumbs[cat] or crumbs.concrete
	local rnd = MB.Random(seed * 7919 + 13)
	for _ = 1, 3 do rnd() end
	local P = {}
	if c[6] then -- keeps two or three of the straight sides it had
		for _, n in ipairs({ { 0, 0, 1 }, { 0, 0, -1 }, { 0, 1, 0 } }) do P[#P + 1] = { n[1], n[2], n[3], rnd(0.62, 0.72) } end
	end
	for _ = 1, c[4] do
		local z, a = rnd(-1, 1), rnd(0, 6.283)
		local k = sqrt(1 - z * z)
		P[#P + 1] = { math.cos(a) * k, math.sin(a) * k, z, rnd(0.58, 0.95) }
	end
	local B, V = getBall(), {}
	for i, v in ipairs(B[1]) do
		local r = 1.05
		for _, p in ipairs(P) do
			local d = v[1] * p[1] + v[2] * p[2] + v[3] * p[3]
			if d > 0.05 then r = min(r, p[4] / d) end
		end
		r = r * (1 + c[5] * noise(v[1] * 2.6 + seed, v[2] * 2.6, v[3] * 2.6) + c[5] * 0.6 * noise(v[1] * 6.1, v[2] * 6.1 + seed, v[3] * 6.1))
		V[i] = { v[1] * r * c[1], v[2] * r * c[2], v[3] * r * c[3], 0, 0, 0 }
	end
	local out, flat = {}, {}
	for i, t in ipairs(B[2]) do
		local p, q, r = V[t[1]], V[t[2]], V[t[3]]
		local ux, uy, uz, vx, vy, vz = q[1] - p[1], q[2] - p[2], q[3] - p[3], r[1] - p[1], r[2] - p[2], r[3] - p[3]
		local nx, ny, nz = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
		if nx * p[1] + ny * p[2] + nz * p[3] < 0 then nx, ny, nz = -nx, -ny, -nz end
		for _, v in ipairs({ p, q, r }) do v[4], v[5], v[6] = v[4] + nx, v[5] + ny, v[6] + nz end
		local l = max(sqrt(nx * nx + ny * ny + nz * nz), 1e-9)
		flat[i] = { nx / l, ny / l, nz / l }
	end
	for i, t in ipairs(B[2]) do
		local f = flat[i]
		local ax, ay, az = abs(f[1]), abs(f[2]), abs(f[3])
		for _, k in ipairs(t) do
			local v = V[k]
			local l = max(sqrt(v[4] ^ 2 + v[5] ^ 2 + v[6] ^ 2), 1e-9)
			local nx, ny, nz = v[4] / l * 0.55 + f[1] * 0.45, v[5] / l * 0.55 + f[2] * 0.45, v[6] / l * 0.55 + f[3] * 0.45
			local u, w
			if az >= ax and az >= ay then u, w = v[1], v[2] elseif ax >= ay then u, w = v[2], v[3] else u, w = v[1], v[3] end
			if cat == "wood" then u, w = v[2] + v[3], v[1] end
			out[#out + 1] = { v[1], v[2], v[3], nx, ny, nz, u * 0.16 + seed * 0.37, w * 0.16 + seed * 0.61 }
		end
	end
	return out
end
