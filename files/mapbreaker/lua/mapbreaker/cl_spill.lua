--[[ Light that falls through holes. The map's light was worked out with the walls still standing: bright on one side, dark on the
     other, with a dead straight edge in between that shows as soon as the wall is gone. Here the bright side spills into the dark
     one and fades out. It is painted on top of the surfaces, so it fits both what the engine draws and what we draw.
     With the DLL cl_lamp changes the map's light itself, and this rests. ]]
local min, max, abs, floor, sqrt = math.min, math.max, math.abs, math.floor, math.sqrt
local Shape = MB.Shape
local cvSpill = CreateClientConVar("mb_spill", "1", true, false, "Light falls through holes", 0, 1)
local zones, faces, queue = {}, {}, {} -- faces: face -> { b, i, zones, draws, x, y, z, r }

local job, stop = nil, 0 -- the surface being worked on, and when to pause until the next frame

local function clear(e)
	for _, d in ipairs(e.draws or {}) do d[1]:Destroy() end
	e.draws = nil
end
function MB.ClearSpill()
	for _, e in pairs(faces) do clear(e) end
	zones, faces, queue, job = {}, {}, {}, nil
end

local mats = {}
local function matOf(tex)
	local m = MB.MatFor(tex)
	if m.glass then return end
	if not mats[m] then
		mats[m] = { CreateMaterial("mbspill1_" .. m.key, "UnlitGeneric", { ["$basetexture"] = m.tex, ["$vertexcolor"] = 1, ["$additive"] = 1, ["$model"] = 0, ["$color"] = "[4 4 4]", ["$nofog"] = 1 }), m.tint }
	end
	return mats[m][1], mats[m][2]
end

local function free(x, y, z) return not MB.SolidAt(x, y, z) and (not MB.LeafSolid(MB.World, x, y, z) or MB.GoneAt(x, y, z, 0.1) ~= nil) end

-- The nearest point of a face to a place, roughly.
local function nearest(f, x, y, z)
	local d = f[1] * x + f[2] * y + f[3] * z - f[4]
	x, y, z = x - f[1] * d, y - f[2] * d, z - f[3] * d
	local P = f.pts
	for i = 1, #P do -- pushed back inside of every edge
		local a, b = P[i], P[i % #P + 1]
		local ex, ey, ez = b[1] - a[1], b[2] - a[2], b[3] - a[3]
		local nx, ny, nz = ey * f[3] - ez * f[2], ez * f[1] - ex * f[3], ex * f[2] - ey * f[1]
		local l = sqrt(nx * nx + ny * ny + nz * nz)
		if l > 0 then
			nx, ny, nz = nx / l, ny / l, nz / l
			local o = (x - a[1]) * nx + (y - a[2]) * ny + (z - a[3]) * nz
			if o > -1 then x, y, z = x - nx * (o + 1), y - ny * (o + 1), z - nz * (o + 1) end
		end
	end
	return x, y, z, abs(d)
end

local function lightAt(f, x, y, z)
	local r, g, b = MB.LightOn(MB.World, f.s, x, y, z)
	if not r then r, g, b = MB.LightNear(MB.World, f.s, x, y, z) end
	return r, g, b
end

local function add(b, i, zone)
	local f = b.base[i]
	local e = faces[f]
	if not e then e = { b = b, i = i, f = f, zones = {} } faces[f] = e end
	for _, z in ipairs(e.zones) do if z == zone then zone = nil break end end
	if zone then e.zones[#e.zones + 1] = zone end
	if not e.queued then e.queued = true queue[#queue + 1] = e end
end

-- Works out where the light comes from, and which surfaces it reaches.
local function setup(z)
	local W = MB.World
	z.on = false
	local dx, dy, dz = z.dx, z.dy, z.dz
	-- open at both ends?
	local function side(s, far)
		for d = 4, far, 4 do
			local x, y, w = z.x + dx * d * s, z.y + dy * d * s, z.z + dz * d * s
			if not MB.LeafSolid(W, x, y, w) then return free(x, y, w) and d or nil end
			if not free(x, y, w) then return end
		end
	end
	local back, front = side(-1, 40), side(1, z.far)
	if not back or not front then return end
	local mid = (front - back) / 2 -- middle of the wall, measured along the hole
	-- how bright is it on either side?
	local reach = z.r + 50
	local best = { [-1] = { 0, 0, 0, 0 }, [1] = { 0, 0, 0, 0 } }
	local list = MB.BrushesIn(W, { z.x - reach, z.y - reach, z.z - reach }, { z.x + reach, z.y + reach, z.z + reach })
	for _, b in ipairs(list) do
		if not b.sky and not b.disp and not b.glass and not b.earthly then
			for _, f in ipairs(b.base) do
				if f.s.draw then
					for _, s in ipairs({ -1, 1 }) do
						local k = mid + s * ((front + back) / 2 + 14)
						local cx, cy, cz = z.x + dx * k, z.y + dy * k, z.z + dz * k
						local x, y, w = nearest(f, cx, cy, cz)
						local along = (x - z.x) * dx + (y - z.y) * dy + (w - z.z) * dz - mid
						local dist = sqrt((x - cx) ^ 2 + (y - cy) ^ 2 + (w - cz) ^ 2)
						if along * s > 1 and dist < reach and f[1] * (cx - x) + f[2] * (cy - y) + f[3] * (cz - w) > 0 then
							local r, g, bl = MB.LightOn(W, f.s, x, y, w)
							if r and r + g + bl > best[s][4] then best[s] = { r, g, bl, r + g + bl } end
						end
					end
				end
			end
		end
	end
	local A, B = best[-1], best[1]
	local s = A[4] > B[4] and 1 or -1 -- towards the dark
	local hi, lo = s == 1 and A or B, s == 1 and B or A
	if hi[4] < 0.05 or hi[4] < lo[4] * 1.5 then return end
	z.on, z.s, z.mid, z.light, z.half = true, s, mid, hi, (front + back) / 2
	z.R = z.r * 2.5 + 90
	local k = mid + s * z.half
	z.eye = Vector(z.x + dx * k, z.y + dy * k, z.z + dz * k) -- where the light comes in
	z.plane = {}
	local R = z.R + z.r
	for _, b in ipairs(MB.BrushesIn(W, { z.x - R, z.y - R, z.z - R }, { z.x + R, z.y + R, z.z + R })) do
		if not b.sky and not b.disp and not b.glass and not b.earthly then
			for i, f in ipairs(b.base) do
				if f.s.draw then
					local x, y, w = nearest(f, z.eye.x, z.eye.y, z.eye.z)
					if (x - z.eye.x) ^ 2 + (y - z.eye.y) ^ 2 + (w - z.eye.z) ^ 2 < R * R and f[1] * z.eye.x + f[2] * z.eye.y + f[3] * z.eye.z - f[4] > -z.r then add(b, i, z) end
				end
			end
		end
	end
end

-- The light a surface has on the bright side, where the same floor (or wall) goes on there.
local function target(z, f)
	local key = f.s.plane
	local t = key and z.plane[key]
	if t then return t end
	t = { z.light[1] * 0.6, z.light[2] * 0.6, z.light[3] * 0.6 }
	local ux, uy, uz, vx, vy, vz = MB.CSG.Basis(f[1], f[2], f[3])
	local k = z.mid - z.s * (z.half + 10)
	local cx, cy, cz = z.x + z.dx * k, z.y + z.dy * k, z.z + z.dz * k
	local o = f[1] * cx + f[2] * cy + f[3] * cz - f[4]
	cx, cy, cz = cx - f[1] * o, cy - f[2] * o, cz - f[3] * o
	local got, n = { 0, 0, 0 }, 0
	if abs(o) < z.r + 40 then
		for a = -1, 1 do for b = -1, 1 do
			local g, h = a * z.r * 0.6, b * z.r * 0.6
			local x, y, w = cx + ux * g + vx * h, cy + uy * g + vy * h, cz + uz * g + vz * h
			if ((x - z.x) * z.dx + (y - z.y) * z.dy + (w - z.z) * z.dz - z.mid) * z.s < 0 then
				local r, gr, bl = MB.LightOn(MB.World, f.s, x, y, w)
				if r and r + gr + bl > n then n = r + gr + bl got = { r, gr, bl } end
			end
		end end
	end
	if n > t[1] + t[2] + t[3] then t = got end
	if key then z.plane[key] = t end
	return t
end

local function paint(e)
	local W, f = MB.World, e.f
	local tex = f.s.ti.tex
	local mat, tint = matOf(tex)
	if not mat then return clear(e) end
	local tv = f.s.ti.v
	local n = Vector(f[1], f[2], f[3])
	local memo, T = {}, {}
	local p1 = f.pts[1]
	local bu = floor((p1[1] * tv[1] + p1[2] * tv[2] + p1[3] * tv[3] + tv[4]) / tex.w)
	local bv = floor((p1[1] * tv[5] + p1[2] * tv[6] + p1[3] * tv[7] + tv[8]) / tex.h)
	local function vert(p)
		local x, y, z = p[1], p[2], p[3]
		local key = floor(x * 4 + 0.5) .. "," .. floor(y * 4 + 0.5) .. "," .. floor(z * 4 + 0.5)
		local v = memo[key]
		if v then return v end
		if SysTime() > stop then coroutine.yield() end
		local r, g, b = 0, 0, 0
		local r0, g0, b0
		for _, q in ipairs(e.zones) do
			local d = q.on and ((x - q.x) * q.dx + (y - q.y) * q.dy + (z - q.z) * q.dz - q.mid) * q.s or -1e9
			if d > -q.half - 2 then
				local lx, ly, lz = q.eye.x - x, q.eye.y - y, q.eye.z - z
				local l = sqrt(lx * lx + ly * ly + lz * lz)
				local far = max(l - q.r, 0) / q.R
				if far < 1 then
					local face = (lx * f[1] + ly * f[2] + lz * f[3]) / max(l, 1)
					local close = max(1 - max(l - q.r * 1.1, 0) / 40, 0) -- right at the hole both sides must match
					local w = (1 - far) ^ 2 * max(min(face * 1.6 + 0.15, 1), close)
					if w > 0.01 and l > q.r * 0.9 and util.TraceLine({ start = q.eye, endpos = Vector(x + f[1] * 2, y + f[2] * 2, z + f[3] * 2), mask = MASK_SOLID_BRUSHONLY }).Hit then w = w * close * 0.7 end
					if w > 0.01 then
						if not r0 then r0, g0, b0 = lightAt(f, x, y, z) r0, g0, b0 = r0 or 0, g0 or 0, b0 or 0 end
						local t = target(q, f)
						r, g, b = max(r, (t[1] - r0) * w), max(g, (t[2] - g0) * w), max(b, (t[3] - b0) * w)
					end
				end
			end
		end
		local gr, gg, gb = MB.Gamma(r), MB.Gamma(g), MB.Gamma(b)
		if tint then gr, gg, gb = gr * tint[1], gg * tint[2], gb * tint[3] end
		v = { pos = Vector(x, y, z), normal = n, u = (x * tv[1] + y * tv[2] + z * tv[3] + tv[4]) / tex.w - bu, v = (x * tv[5] + y * tv[6] + z * tv[7] + tv[8]) / tex.h - bv, color = MB.VertexColor(gr, gg, gb), k = r + g + b }
		memo[key] = v
		return v
	end
	-- only the part near a hole
	local ux, uy, uz, vx, vy, vz = MB.CSG.Basis(f[1], f[2], f[3])
	local lo1, hi1, lo2, hi2, step = math.huge, -math.huge, math.huge, -math.huge, 24
	for _, q in ipairs(e.zones) do
		if q.on then
			local a, b, R = q.eye.x * ux + q.eye.y * uy + q.eye.z * uz, q.eye.x * vx + q.eye.y * vy + q.eye.z * vz, q.R + q.r
			lo1, hi1, lo2, hi2 = min(lo1, a - R), max(hi1, a + R), min(lo2, b - R), max(hi2, b + R)
			step = min(step, max(R / 14, 10))
		end
	end
	if lo1 > hi1 then return clear(e) end
	local box = { { ux, uy, uz, hi1 }, { -ux, -uy, -uz, -lo1 }, { vx, vy, vz, hi2 }, { -vx, -vy, -vz, -lo2 } }
	for _, poly in ipairs(MB.FacePolys(e.b, e.i)) do
		local p = poly
		for _, s in ipairs(box) do p = p and Shape.Behind(p, s[1], s[2], s[3], s[4]) end
		for _, c in ipairs(p and Shape.Grid(p, f[1], f[2], f[3], step) or {}) do
			local V, any = {}, 0
			for i = 1, #c do V[i] = vert(c[i]) any = max(any, V[i].k) end
			if any > 0.002 then
				for i = 2, #V - 1 do local k = #T T[k + 1], T[k + 2], T[k + 3] = V[1], V[i + 1], V[i] end
			end
		end
	end
	clear(e) -- the old light stays until the new one is ready
	if #T == 0 then return end
	e.draws = {}
	local far = 0
	local c = T[1].pos
	for i = 1, #T, 30000 do
		local part = T
		if #T > 30000 then part = {} for k = i, min(i + 29999, #T) do part[#part + 1] = T[k] end end
		local m = Mesh(mat)
		m:BuildFromTriangles(part)
		e.draws[#e.draws + 1] = { m, mat }
	end
	for _, v in ipairs(T) do far = max(far, v.pos:DistToSqr(c)) end
	e.x, e.y, e.z, e.r = c.x, c.y, c.z, sqrt(far)
end

-- A new hole. Ones close together count as a single opening.
function MB.Spill(cut, changed)
	for b in pairs(changed or {}) do -- surfaces that got smaller
		for i, f in ipairs(b.base or {}) do if faces[f] then add(b, i) end end
	end
	if MB.Lamp.on then return end -- the DLL does it for real
	if cut.kind == "snap" or cut.kind == "drop" or cut.kind == "laser" or MB.IsBullet[cut.kind] or cut.r < 9 or not cvSpill:GetBool() then return end
	local reach = MB.CutReach(cut)
	for _, z in ipairs(zones) do
		local d = sqrt((z.x - cut.x) ^ 2 + (z.y - cut.y) ^ 2 + (z.z - cut.z) ^ 2)
		if d < max(z.r, cut.r) * 1.3 + 8 and abs(z.dx * cut.dx + z.dy * cut.dy + z.dz * cut.dz) > 0.7 then
			z.r = min(max(z.r, cut.r, (z.r + cut.r + d) / 2), 200)
			if d + cut.r > z.r then z.x, z.y, z.z = (z.x + cut.x) / 2, (z.y + cut.y) / 2, (z.z + cut.z) / 2 end
			z.far = max(z.far, reach + 16)
			z.new = CurTime() + 0.15
			return
		end
	end
	if #zones >= 24 then -- the oldest one goes
		local old = table.remove(zones, 1)
		old.on = false
		for _, e in pairs(faces) do for _, q in ipairs(e.zones) do if q == old and not e.queued then e.queued = true queue[#queue + 1] = e end end end
	end
	zones[#zones + 1] = { x = cut.x, y = cut.y, z = cut.z, dx = cut.dx, dy = cut.dy, dz = cut.dz, r = cut.r, far = reach + 16, new = CurTime() + 0.15 }
end
function MB.RedoSpill() for _, z in ipairs(zones) do z.new = CurTime() + 0.5 end end

hook.Add("Think", "mb_spill", function()
	if #zones == 0 or not MB.World or MB.Building() or MB.Cutting() then return end
	local now, t = CurTime(), SysTime()
	for _, z in ipairs(zones) do
		if z.new and now > z.new then
			z.new = nil
			for _, e in pairs(faces) do for _, q in ipairs(e.zones) do if q == z and not e.queued then e.queued = true queue[#queue + 1] = e end end end
			setup(z)
			return
		end
	end
	stop = t + 0.002
	while (job or #queue > 0) and SysTime() < stop do
		if not job then
			local e = table.remove(queue, 1)
			e.queued = nil
			job = coroutine.create(function() paint(e) end)
		end
		local ok, err = coroutine.resume(job)
		if not ok then ErrorNoHalt("[Procedural Damage] " .. tostring(err) .. "\n") end
		if not ok or coroutine.status(job) == "dead" then job = nil end
	end
end)

function MB.DrawSpill(eye, fwd)
	if #zones == 0 or not cvSpill:GetBool() then return end
	local open
	for _, e in pairs(faces) do
		local d = e.draws
		if d then
			local dx, dy, dz = e.x - eye.x, e.y - eye.y, e.z - eye.z
			if dx * fwd.x + dy * fwd.y + dz * fwd.z > -e.r and dx * dx + dy * dy + dz * dz < (4000 + e.r) ^ 2 then
				if not open then open = true cam.PushModelMatrix(MB.Scaled(eye, 0.9996)) render.OverrideDepthEnable(true, false) end
				for i = 1, #d do render.SetMaterial(d[i][2]) d[i][1]:Draw() end
			end
		end
	end
	if open then render.OverrideDepthEnable(false, false) cam.PopModelMatrix() end
end
