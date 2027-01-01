--[[ Convex solids made of plain number tables (fast in LuaJIT).
     piece = { faces, mn = {x,y,z}, mx = {x,y,z} }
     face  = { nx, ny, nz, d, pts = { {x,y,z}, ... }, s = side }   inside is n.p <= d, points run counter-clockwise seen from outside ]]
local CSG = {}
MB.CSG = CSG
local EPS = 0.02
local abs, sqrt, min, max, atan2, huge = math.abs, math.sqrt, math.min, math.max, math.atan2, math.huge

local function basis(nx, ny, nz)
	local ux, uy, uz
	if abs(nz) > 0.7 then ux, uy, uz = 1, 0, 0 else ux, uy, uz = 0, 0, 1 end
	local k = ux * nx + uy * ny + uz * nz
	ux, uy, uz = ux - nx * k, uy - ny * k, uz - nz * k
	local l = sqrt(ux * ux + uy * uy + uz * uz)
	ux, uy, uz = ux / l, uy / l, uz / l
	return ux, uy, uz, ny * uz - nz * uy, nz * ux - nx * uz, nx * uy - ny * ux
end
CSG.Basis = basis

function CSG.Bounds(p)
	local ax, ay, az, bx, by, bz = huge, huge, huge, -huge, -huge, -huge
	for i = 1, #p do
		local pts = p[i].pts
		for j = 1, #pts do
			local q = pts[j]
			local x, y, z = q[1], q[2], q[3]
			if x < ax then ax = x end if x > bx then bx = x end
			if y < ay then ay = y end if y > by then by = y end
			if z < az then az = z end if z > bz then bz = z end
		end
	end
	p.mn, p.mx = { ax, ay, az }, { bx, by, bz }
	return p
end

-- Keeps the part of a polygon where n.p <= d.
local function clipPoly(pts, nx, ny, nz, d)
	local out, n = {}, 0
	local c = #pts
	local prev = pts[c]
	local dp = prev[1] * nx + prev[2] * ny + prev[3] * nz - d
	for i = 1, c do
		local cur = pts[i]
		local dc = cur[1] * nx + cur[2] * ny + cur[3] * nz - d
		if (dp > EPS and dc < -EPS) or (dp < -EPS and dc > EPS) then
			local t = dp / (dp - dc)
			n = n + 1
			out[n] = { prev[1] + (cur[1] - prev[1]) * t, prev[2] + (cur[2] - prev[2]) * t, prev[3] + (cur[3] - prev[3]) * t }
		end
		if dc <= EPS then n = n + 1 out[n] = cur end
		prev, dp = cur, dc
	end
	if n >= 3 then return out end
end
CSG.ClipPoly = clipPoly

-- Builds a convex solid from planes { nx, ny, nz, d, side }. It must fit within size of the point cx, cy, cz.
function CSG.FromPlanes(planes, size, cx, cy, cz)
	size = size or 60000
	cx, cy, cz = cx or 0, cy or 0, cz or 0
	local p = {}
	for i = 1, #planes do
		local a = planes[i]
		local nx, ny, nz, d = a[1], a[2], a[3], a[4]
		local ux, uy, uz, vx, vy, vz = basis(nx, ny, nz)
		local k = d - (nx * cx + ny * cy + nz * cz)
		local ox, oy, oz = cx + nx * k, cy + ny * k, cz + nz * k
		local pts = {
			{ ox - (ux + vx) * size, oy - (uy + vy) * size, oz - (uz + vz) * size },
			{ ox + (ux - vx) * size, oy + (uy - vy) * size, oz + (uz - vz) * size },
			{ ox + (ux + vx) * size, oy + (uy + vy) * size, oz + (uz + vz) * size },
			{ ox - (ux - vx) * size, oy - (uy - vy) * size, oz - (uz - vz) * size } }
		for j = 1, #planes do
			if j ~= i then
				local b = planes[j]
				if not (abs(b[1] - nx) < 1e-5 and abs(b[2] - ny) < 1e-5 and abs(b[3] - nz) < 1e-5) then
					pts = clipPoly(pts, b[1], b[2], b[3], b[4])
					if not pts then break end
				end
			end
		end
		if pts then
			-- weld points the clipping put on top of each other
			local q, last = {}, pts[#pts]
			for j = 1, #pts do
				local c = pts[j]
				if abs(c[1] - last[1]) + abs(c[2] - last[2]) + abs(c[3] - last[3]) > 0.03 then q[#q + 1] = c last = c end
			end
			if #q >= 3 then p[#p + 1] = { nx, ny, nz, d, pts = q, s = a[5] } end
		end
	end
	if #p < 4 then return end
	return CSG.Bounds(p)
end

-- Orders loose points on a plane into the polygon that closes a cut.
local function capPoly(on, nx, ny, nz)
	local q, n, cx, cy, cz = {}, 0, 0, 0, 0
	for i = 1, #on do
		local a = on[i]
		local dup
		for j = 1, n do
			local b = q[j]
			if abs(a[1] - b[1]) + abs(a[2] - b[2]) + abs(a[3] - b[3]) < 0.05 then dup = true break end
		end
		if not dup then n = n + 1 q[n] = a cx, cy, cz = cx + a[1], cy + a[2], cz + a[3] end
	end
	if n < 3 then return end
	cx, cy, cz = cx / n, cy / n, cz / n
	local ux, uy, uz, vx, vy, vz = basis(nx, ny, nz)
	local ang = {}
	for i = 1, n do
		local a = q[i]
		local x, y, z = a[1] - cx, a[2] - cy, a[3] - cz
		ang[a] = atan2(x * vx + y * vy + z * vz, x * ux + y * uy + z * uz)
	end
	table.sort(q, function(a, b) return ang[a] < ang[b] end)
	return q
end

-- Cuts a solid in two. Returns the part behind the plane and the part in front (either can be nil).
function CSG.Split(p, nx, ny, nz, d, side)
	local lo, hi = huge, -huge
	for i = 1, #p do
		local pts = p[i].pts
		for j = 1, #pts do
			local q = pts[j]
			local e = q[1] * nx + q[2] * ny + q[3] * nz - d
			if e < lo then lo = e end
			if e > hi then hi = e end
		end
	end
	if hi <= EPS * 2 then return p end
	if lo >= -EPS * 2 then return nil, p end
	local back, front, on = {}, {}, {}
	for i = 1, #p do
		local f = p[i]
		local pts = f.pts
		local bp, fp = {}, {}
		local c = #pts
		local prev = pts[c]
		local dp = prev[1] * nx + prev[2] * ny + prev[3] * nz - d
		for j = 1, c do
			local cur = pts[j]
			local dc = cur[1] * nx + cur[2] * ny + cur[3] * nz - d
			if (dp > EPS and dc < -EPS) or (dp < -EPS and dc > EPS) then
				local t = dp / (dp - dc)
				local m = { prev[1] + (cur[1] - prev[1]) * t, prev[2] + (cur[2] - prev[2]) * t, prev[3] + (cur[3] - prev[3]) * t }
				bp[#bp + 1] = m fp[#fp + 1] = m on[#on + 1] = m
			end
			if dc < -EPS then bp[#bp + 1] = cur
			elseif dc > EPS then fp[#fp + 1] = cur
			else bp[#bp + 1] = cur fp[#fp + 1] = cur on[#on + 1] = cur end
			prev, dp = cur, dc
		end
		-- a face that only touches the plane leaves two points behind, not a polygon
		if #bp >= 3 then back[#back + 1] = { f[1], f[2], f[3], f[4], pts = bp, s = f.s } end
		if #fp >= 3 then front[#front + 1] = { f[1], f[2], f[3], f[4], pts = fp, s = f.s } end
	end
	local cap = capPoly(on, nx, ny, nz)
	if cap then
		local rev = {}
		for i = #cap, 1, -1 do rev[#rev + 1] = cap[i] end
		back[#back + 1] = { nx, ny, nz, d, pts = cap, s = side }
		front[#front + 1] = { -nx, -ny, -nz, -d, pts = rev, s = side }
	end
	back = #back >= 4 and CSG.Bounds(back) or nil
	front = #front >= 4 and CSG.Bounds(front) or nil
	return back, front
end

function CSG.Overlap(a, b, m)
	m = m or 0
	local an, ax, bn, bx = a.mn, a.mx, b.mn, b.mx
	return an[1] < bx[1] + m and ax[1] > bn[1] - m and an[2] < bx[2] + m and ax[2] > bn[2] - m and an[3] < bx[3] + m and ax[3] > bn[3] - m
end

-- p minus convex c. Returns the list of what is left and the part taken out, or nil if they don't meet.
function CSG.Subtract(p, c, side)
	if not CSG.Overlap(p, c) then return end
	for i = 1, #c do -- a plane of the cutter with all of p in front of it: no contact
		local f = c[i]
		local nx, ny, nz, d = f[1], f[2], f[3], f[4] - EPS * 2
		local out = true
		for k = 1, #p do
			local pts = p[k].pts
			for j = 1, #pts do
				local q = pts[j]
				if q[1] * nx + q[2] * ny + q[3] * nz < d then out = false break end
			end
			if not out then break end
		end
		if out then return end
	end
	local rest, cur = {}, p
	for i = 1, #c do
		local f = c[i]
		local back, front = CSG.Split(cur, f[1], f[2], f[3], f[4], side)
		if front then rest[#rest + 1] = front end
		cur = back
		if not cur then return end -- they never really overlapped
	end
	return rest, cur
end

-- How thick a solid is at its thinnest.
function CSG.Thin(p)
	local thin = huge
	for i = 1, #p do
		local f, deep = p[i], 0
		for k = 1, #p do
			local pts = p[k].pts
			for j = 1, #pts do local q = pts[j] deep = max(deep, f[4] - (q[1] * f[1] + q[2] * f[2] + q[3] * f[3])) end
		end
		thin = min(thin, deep)
	end
	return thin
end

-- Two solids that share a side and are convex together become one. Nil if they don't fit.
local function behind(a, skip, b)
	for i = 1, #a do
		if i ~= skip then
			local f = a[i]
			local x, y, z, d = f[1], f[2], f[3], f[4] + 0.06
			for k = 1, #b do
				local pts = b[k].pts
				for j = 1, #pts do local q = pts[j] if q[1] * x + q[2] * y + q[3] * z > d then return false end end
			end
		end
	end
	return true
end
local function join(a, b)
	if not CSG.Overlap(a, b, 0.1) then return end
	for i = 1, #a do
		local f = a[i]
		for j = 1, #b do
			local g = b[j]
			if f[1] * g[1] + f[2] * g[2] + f[3] * g[3] < -0.9999 and abs(f[4] + g[4]) < 0.08 and behind(a, i, b) and behind(b, j, a) then
				local planes = {}
				for _, s in ipairs({ { a, i }, { b, j } }) do
					for k = 1, #s[1] do if k ~= s[2] then planes[#planes + 1] = s[1][k] end end
				end
				local x, y, z = CSG.Center(a)
				local p = {}
				for k, q in ipairs(planes) do p[k] = { q[1], q[2], q[3], q[4], q.s } end
				p = CSG.FromPlanes(p, 16000, x, y, z)
				local v = CSG.Volume(a) + CSG.Volume(b)
				if p and abs(CSG.Volume(p) - v) < v * 0.02 + 1 then return p end
			end
		end
	end
end
-- The same shape made of fewer solids.
local function whole(list) -- all of it as one, if that is (nearly) convex already
	local planes, vol = {}, 0
	for i = 1, #list do
		vol = vol + CSG.Volume(list[i])
		for k = 1, #list[i] do
			local f = list[i][k]
			local new = true
			for j = 1, #planes do local g = planes[j] if g[1] * f[1] + g[2] * f[2] + g[3] * f[3] > 0.99999 and abs(g[4] - f[4]) < 0.1 then new = false break end end
			for j = 1, new and #list or 0 do if not behind({ f }, nil, list[j]) then new = false break end end
			if new then planes[#planes + 1] = { f[1], f[2], f[3], f[4], f.s } end
		end
	end
	if #planes < 4 or #planes > 60 then return end
	local x, y, z = CSG.Center(list[1])
	local p = CSG.FromPlanes(planes, 16000, x, y, z)
	if p and CSG.Volume(p) < vol * 1.04 + 1 then return p end
end
function CSG.Merge(list)
	local one = whole(list)
	if one then return { one } end
	local out = {}
	for i, p in ipairs(list) do out[i] = p end
	local i = 1
	while out[i] do
		local j, grown = 1, false
		while out[j] do
			local p = j ~= i and join(out[i], out[j])
			if p then
				out[i] = p
				table.remove(out, j)
				if j < i then i = i - 1 end
				grown = true
			else j = j + 1 end
		end
		if not grown then i = i + 1 end
	end
	return out
end

function CSG.Volume(p)
	local o = p[1].pts[1]
	local v = 0
	for i = 2, #p do
		local f = p[i]
		local h = f[4] - (o[1] * f[1] + o[2] * f[2] + o[3] * f[3])
		if h > 0.001 then v = v + h * CSG.Area(f.pts) / 3 end
	end
	return v
end

function CSG.Area(pts)
	local a = pts[1]
	local x, y, z = 0, 0, 0
	for i = 2, #pts - 1 do
		local b, c = pts[i], pts[i + 1]
		local ux, uy, uz, vx, vy, vz = b[1] - a[1], b[2] - a[2], b[3] - a[3], c[1] - a[1], c[2] - a[2], c[3] - a[3]
		x, y, z = x + uy * vz - uz * vy, y + uz * vx - ux * vz, z + ux * vy - uy * vx
	end
	return sqrt(x * x + y * y + z * z) / 2
end

function CSG.Center(p)
	local x, y, z, n = 0, 0, 0, 0
	for i = 1, #p do
		local pts = p[i].pts
		for j = 1, #pts do local q = pts[j] x, y, z, n = x + q[1], y + q[2], z + q[3], n + 1 end
	end
	return x / n, y / n, z / n
end

function CSG.Contains(p, x, y, z, e)
	e = e or 0
	local a, b = p.mn, p.mx
	if x < a[1] - e or y < a[2] - e or z < a[3] - e or x > b[1] + e or y > b[2] + e or z > b[3] + e then return false end
	for i = 1, #p do
		local f = p[i]
		if f[1] * x + f[2] * y + f[3] * z > f[4] + e then return false end
	end
	return true
end
