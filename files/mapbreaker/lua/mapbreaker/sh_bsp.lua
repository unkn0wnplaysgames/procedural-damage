-- Reads the map's own .bsp, spread over many ticks so nothing hitches.
local band, rshift = bit.band, bit.rshift
local floor, max, min, abs = math.floor, math.max, math.min, math.abs
local CELL = 256
MB.CELL = CELL

local budget = 0
local function breathe()
	if SysTime() > budget then coroutine.yield() end
end
MB.Breathe = breathe

local function i32(s, o)
	local a, b, c, d = s:byte(o + 1, o + 4)
	local v = a + b * 256 + c * 65536 + d * 16777216
	return v >= 2147483648 and v - 4294967296 or v
end
local function u16(s, o) local a, b = s:byte(o + 1, o + 2) return a + b * 256 end
local function i16(s, o) local v = u16(s, o) return v >= 32768 and v - 65536 or v end
local function f32(s, o)
	local a, b, c, d = s:byte(o + 1, o + 4)
	local e = d % 128 * 2 + rshift(c, 7)
	if e == 0 then return 0 end
	local m = ((c % 128) * 65536 + b * 256 + a) / 8388608 + 1
	return (d >= 128 and -m or m) * 2 ^ (e - 127)
end
MB.i32, MB.u16, MB.i16, MB.f32 = i32, u16, i16, f32

local function decompress(raw)
	if raw:sub(1, 4) ~= "LZMA" then return raw end -- valve's header: id, real size, packed size, 5 bytes of settings
	local real = raw:sub(5, 8)
	return util.Decompress(raw:sub(13, 17) .. real .. "\0\0\0\0" .. raw:sub(18)) or ""
end
MB.LumpDecompress = decompress

function MB.HashKey(x, y, z) return (x + 512) * 1048576 + (y + 512) * 1024 + z + 512 end
local key = MB.HashKey

-- Files a brush under every grid cell it touches. Giants go in one list that is always checked.
function MB.Index(W, b)
	local a, c = b.mn, b.mx
	local x0, y0, z0 = floor(a[1] / CELL), floor(a[2] / CELL), floor(a[3] / CELL)
	local x1, y1, z1 = floor(c[1] / CELL), floor(c[2] / CELL), floor(c[3] / CELL)
	if (x1 - x0 + 1) * (y1 - y0 + 1) * (z1 - z0 + 1) > 120 then W.big[#W.big + 1] = b return end
	for x = x0, x1 do for y = y0, y1 do for z = z0, z1 do
		local k = key(x, y, z)
		local t = W.grid[k]
		if t then t[#t + 1] = b else W.grid[k] = { b } end
	end end end
end

-- The ground of hills is thousands of slabs, and nearly all of them are never touched. Only the corners are kept; the solid itself is
-- worked out again when somebody asks for it. (All of them took most of our memory, and made the game stop to tidy it up.)
local slabPlanes
local Slab = { __index = function(b, k)
	if k ~= "base" then return end
	local m = rawget(b, "make")
	if not m then return end
	local list = slabPlanes(m[1], m[2], m[3], m[4], m[5], m[6], m[7])
	local p = list and MB.CSG.FromPlanes(list, 9000, m[8], m[9], m[10])
	rawset(b, "base", p)
	return p
end }
slabPlanes = function(side, p, q, r, gx, gy, gz)
	local ti = side.ti
	local ux, uy, uz, vx, vy, vz = q[1] - p[1], q[2] - p[2], q[3] - p[3], r[1] - p[1], r[2] - p[2], r[3] - p[3]
	local nx, ny, nz = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
	local l = math.sqrt(nx * nx + ny * ny + nz * nz)
	if l < 0.5 then return end
	nx, ny, nz = nx / l, ny / l, nz / l
	if nx * gx + ny * gy + nz * gz < 0 then nx, ny, nz = -nx, -ny, -nz q, r = r, q end
	if nx * gx + ny * gy + nz * gz < 0.05 then return end
	local list = { { nx, ny, nz, nx * p[1] + ny * p[2] + nz * p[3], setmetatable({ tri = { p, q, r } }, side.of) } }
	local dn = -(gx * p[1] + gy * p[2] + gz * p[3])
	for _, w in ipairs({ q, r }) do dn = max(dn, -(gx * w[1] + gy * w[2] + gz * w[3])) end
	list[2] = { -gx, -gy, -gz, dn + 24, side.under }
	for _, e in ipairs({ { p, q, r }, { q, r, p }, { r, p, q } }) do
		local s, t, z = e[1], e[2], e[3]
		local ex, ey, ez = t[1] - s[1], t[2] - s[2], t[3] - s[3]
		local mx, my, mz = ey * gz - ez * gy, ez * gx - ex * gz, ex * gy - ey * gx
		local ml = math.sqrt(mx * mx + my * my + mz * mz)
		if ml < 0.01 then return end
		mx, my, mz = mx / ml, my / ml, mz / ml
		local md = mx * s[1] + my * s[2] + mz * s[3]
		if mx * z[1] + my * z[2] + mz * z[3] > md then mx, my, mz, md = -mx, -my, -mz, -md end
		list[#list + 1] = { mx, my, mz, md, side.under }
	end
	return list
end

local function parse(W)
	local f = file.Open("maps/" .. game.GetMap() .. ".bsp", "rb", "GAME")
	if not f then error("can't open the map file") end
	local head = f:Read(8 + 64 * 16)
	if head:sub(1, 4) ~= "VBSP" then f:Close() error("not a Source map") end
	local function lump(i)
		local o = 8 + i * 16
		local ofs, len = i32(head, o), i32(head, o + 4)
		if len <= 0 then return "", 0 end
		f:Seek(ofs)
		local s = decompress(f:Read(len) or "")
		breathe()
		return s, i32(head, o + 8)
	end
	W.lump = lump

	local s = lump(1)
	local planes = {}
	for i = 0, #s / 20 - 1 do
		local o = i * 20
		planes[i] = { f32(s, o), f32(s, o + 4), f32(s, o + 8), f32(s, o + 12) }
		if i % 200 == 0 then breathe() end
	end

	W.nums = { planes = #s / 20 }

	-- textures
	local str, tab, td = lump(43), lump(44), lump(2)
	W.texdata = {}
	for i = 0, #td / 32 - 1 do
		local o = i * 32
		local at = i32(tab, i32(td, o + 12) * 4)
		local e = str:find("\0", at + 1, true) or #str + 1
		W.texdata[i] = { id = i, name = str:sub(at + 1, e - 1):lower(), w = max(i32(td, o + 16), 1), h = max(i32(td, o + 20), 1),
			ref = { f32(td, o), f32(td, o + 4), f32(td, o + 8) } }
	end
	s = lump(6)
	W.texinfo = {}
	local none = { id = -1, name = "tools/toolsnodraw", w = 64, h = 64, ref = { 0.5, 0.5, 0.5 } } -- broken maps point at textures that don't exist
	for i = 0, #s / 72 - 1 do
		local o, v = i * 72, {}
		for k = 0, 15 do v[k + 1] = f32(s, o + k * 4) end
		W.texinfo[i] = { v = v, flags = i32(s, o + 64), tex = W.texdata[i32(s, o + 68)] or none }
		if i % 100 == 0 then breathe() end
	end

	-- The tree, to find out which brushes are part of the world and not of a door or a lift
	local nodes, leafs, leafver = lump(5), lump(10)
	local lsz = leafver == 0 and 56 or 32
	local lb = lump(17)
	W.nums.nodes, W.nums.leafs, W.nums.leafbrushes = #nodes / 32, #leafs / lsz, #lb / 2
	W.leafContents, W.nodes = {}, {}
	for i = 0, #nodes / 32 - 1 do
		local o = i * 32
		local p = planes[i32(nodes, o)]
		W.nodes[i] = { p[1], p[2], p[3], p[4], i32(nodes, o + 4), i32(nodes, o + 8) }
		if i % 300 == 0 then breathe() end
	end
	local models = lump(14)
	local world = {}
	local function walk(n, set)
		local stack = { n }
		while #stack > 0 do
			local c = table.remove(stack)
			if c >= 0 then
				local nd = W.nodes[c]
				stack[#stack + 1] = nd[5]
				stack[#stack + 1] = nd[6]
			else
				local o = (-1 - c) * lsz
				W.leafContents[-1 - c] = i32(leafs, o)
				local first, num = u16(leafs, o + 24), u16(leafs, o + 26)
				for k = first, first + num - 1 do set[u16(lb, k * 2)] = true end
			end
			if #stack % 40 == 0 then breathe() end
		end
	end
	W.head = i32(models, 36)
	walk(W.head, world)
	W.mn = { f32(models, 0), f32(models, 4), f32(models, 8) }
	W.mx = { f32(models, 12), f32(models, 16), f32(models, 20) }

	-- brushes
	local br, bs = lump(18), lump(19)
	W.nums.brushes = #br / 12
	W.brushes, W.grid, W.big, W.earth = {}, {}, {}, {}
	for i = 0, #br / 12 - 1 do
		local o = i * 12
		local contents = i32(br, o + 8)
		-- solid, window, grate, and never clips or triggers
		if world[i] and band(contents, 11) ~= 0 then
			local list, sky, vis, count, best, area = {}, false, false, {}, nil, 0
			local first, num = i32(br, o), i32(br, o + 4)
			for k = first, first + num - 1 do
				local q = k * 8
				if i16(bs, q + 6) == 0 then
					local ti = W.texinfo[i16(bs, q + 2)]
					local p = planes[u16(bs, q)]
					local side = { ti = ti, plane = u16(bs, q), orig = true }
					local fl = ti and ti.flags or 0x80
					if band(fl, 6) ~= 0 then sky = true side.sky = true end
					side.draw = ti and band(fl, 0x80 + 0x200 + 0x40 + 6) == 0 -- not nodraw, skip, trigger or sky
						and not ti.tex.name:find("^tools/")
					list[#list + 1] = { p[1], p[2], p[3], p[4], side }
				end
			end
			local p = MB.CSG.FromPlanes(list)
			if p then
				local b = { id = i, base = p, mn = p.mn, mx = p.mx, sky = sky, contents = contents }
				for _, face in ipairs(p) do
					if face.s.draw then
						local a = MB.CSG.Area(face.pts)
						if a > area then area, best = a, face.s.ti.tex end
						b.vis = true
					end
				end
				b.tex = best
				-- glass and water are drawn by the engine after everything else
				b.glass = band(contents, 1) == 0
				W.brushes[#W.brushes + 1] = b
				MB.Index(W, b)
			end
		end
		if i % 4 == 0 then breathe() end
	end

	-- terrain: every triangle becomes a slab of ground of its own
	local di, dv = lump(26), lump(33)
	local tris = 0
	W.disp = {}
	if #di > 0 then
		local faces, edges, se, verts = lump(7), lump(12), lump(13), lump(3)
		if #faces == 0 then faces = lump(58) end
		local function vert(i)
			local e = i32(se, i * 4)
			local v = e >= 0 and u16(edges, e * 4) or u16(edges, -e * 4 + 2)
			return { f32(verts, v * 12), f32(verts, v * 12 + 4), f32(verts, v * 12 + 8) }
		end
		for i = 0, #di / 176 - 1 do
			local o = i * 176
			local sx, sy, sz = f32(di, o), f32(di, o + 4), f32(di, o + 8)
			local firstTri = tris -- numbered the way the DLL does
			tris = tris + 2 * 4 ^ i32(di, o + 20)
			local vs, power, contents, mf = i32(di, o + 12), i32(di, o + 20), i32(di, o + 32), u16(di, o + 36)
			local fo = mf * 56
			local pl = planes[u16(faces, fo)]
			local ti = W.texinfo[i16(faces, fo + 10)]
			if i16(faces, fo + 8) == 4 and ti then
				local c, best, bd = {}, 0, math.huge
				for k = 0, 3 do
					c[k] = vert(i32(faces, fo + 4) + k)
					local d = abs(c[k][1] - sx) + abs(c[k][2] - sy) + abs(c[k][3] - sz)
					if d < bd then best, bd = k, d end
				end
				local a, b, cc, d = c[best], c[(best + 1) % 4], c[(best + 2) % 4], c[(best + 3) % 4]
				local n = 2 ^ power
				local pts, group = {}, { disp = true }
				for y = 0, n do -- a -> b along rows, a -> d along columns
					pts[y] = {}
					for x = 0, n do
						local u, v = x / n, y / n
						local q = (vs + y * (n + 1) + x) * 20
						local dist = f32(dv, q + 12)
						local p = {}
						for k = 1, 3 do
							local l, r = a[k] + (b[k] - a[k]) * v, d[k] + (cc[k] - d[k]) * v
							p[k] = l + (r - l) * u
						end
						local flat = { p[1], p[2], p[3] }
						for k = 1, 3 do p[k] = p[k] + f32(dv, q + (k - 1) * 4) * dist end
						p.flat, p.alpha = flat, math.Clamp(f32(dv, q + 16) / 255, 0, 1)
						p.u, p.v = u, v
						pts[y][x] = p
					end
					breathe()
				end
				local px, py, pz = (b[2] - a[2]) * (d[3] - a[3]) - (b[3] - a[3]) * (d[2] - a[2]), (b[3] - a[3]) * (d[1] - a[1]) - (b[1] - a[1]) * (d[3] - a[3]), (b[1] - a[1]) * (d[2] - a[2]) - (b[2] - a[2]) * (d[1] - a[1])
				local flip = px * pl[1] + py * pl[2] + pz * pl[3] > 0 -- winding seen from the front
				local L = math.sqrt(px * px + py * py + pz * pz)
				local gx, gy, gz = px / L, py / L, pz / L -- which way is out: faces are clockwise from the front in a bsp
				gx, gy, gz = -gx, -gy, -gz
				local side = { ti = ti, plane = u16(faces, fo), face = mf, disp = true, orig = true, draw = true, size = n }
				side.of, side.under = { __index = side }, { hidden = true, ti = ti }
				local patch -- what shares one body for the physics
				local function slab(tri, p, q, r)
					local list = slabPlanes(side, p, q, r, gx, gy, gz)
					local pc = list and MB.CSG.FromPlanes(list, 9000, p[1], p[2], p[3])
					if not pc then return end
					local br = setmetatable({ id = -1, make = { side, p, q, r, gx, gy, gz, p[1], p[2], p[3] }, mn = pc.mn, mx = pc.mx, disp = true, tri = tri, vis = true, tex = ti.tex, group = group, patch = patch, contents = 1 }, Slab)
					W.brushes[#W.brushes + 1] = br
					MB.Index(W, br)
				end
				local patches = {}
				for y = 0, n - 1 do
					for x = 0, n - 1 do
						local p, q, r, t = pts[y][x], pts[y][x + 1], pts[y + 1][x + 1], pts[y + 1][x]
						local k = firstTri + (y * n + x) * 2
						local at = floor(y / 4) * 64 + floor(x / 4)
						patch = patches[at] or {}
						patches[at] = patch
						if (x + y) % 2 == 0 then slab(k, p, q, r) slab(k + 1, p, r, t) else slab(k, p, q, t) slab(k + 1, q, r, t) end
					end
					breathe()
				end
			end
		end
	end
	if CLIENT then
		-- surfaces of water: the engine paints them together with the walls, so whoever paints behind a hole has to do it again
		W.water = {}
		local faces, edges, se, verts = lump(7), lump(12), lump(13), lump(3)
		if #faces == 0 then faces = lump(58) end
		local first = i32(models, 40)
		for i = first, min(first + i32(models, 44), #faces / 56) - 1 do
			local o = i * 56
			local ti = W.texinfo[i16(faces, o + 10)]
			if ti and band(ti.flags, 0x8) ~= 0 then
				local pts, start = {}, i32(faces, o + 4)
				for k = 0, i16(faces, o + 8) - 1 do
					local e = i32(se, (start + k) * 4)
					local v = e >= 0 and u16(edges, e * 4) or u16(edges, -e * 4 + 2)
					pts[k + 1] = { f32(verts, v * 12), f32(verts, v * 12 + 4), f32(verts, v * 12 + 8) }
				end
				W.water[#W.water + 1] = { pts = pts, ti = ti }
			end
			if i % 100 == 0 then breathe() end
		end
		local used = lump(render.GetHDREnabled() and 58 or 7) -- the set of surfaces the engine loaded
		if #used == 0 then used = faces end
		W.nums.faces = #used / 56
		MB.ReadFaces(W, used, first, i32(models, 44))
		MB.ReadLightLumps(W, planes)
		MB.Lamp.Read(W, lsz)
		if MB.Open then MB.Open.Read(W, leafs, lsz, (lump(4))) end
	end
	f:Close()
	W.lump = nil
end

-- Is this point outside of every room, where the engine draws nothing at all?
function MB.LeafSolid(W, x, y, z)
	local n = W.head
	while n >= 0 do
		local d = W.nodes[n]
		if d[1] * x + d[2] * y + d[3] * z >= d[4] then n = d[5] else n = d[6] end
	end
	return band(W.leafContents[-1 - n] or 1, 1) == 1, -1 - n
end

local E = 256
--[[ The nothing around a map is filled with solid earth, one 256 unit cube at a time and only next to holes.
     So however far you dig you find ground, never the skybox. ]]
-- Where earth lies against a wall or floor: what shows once that wall is gone.
local bare = { bare = true }
local function contacts(W, b)
	local out = {}
	for _, o in ipairs(MB.BrushesIn(W, { b.mn[1] - 0.1, b.mn[2] - 0.1, b.mn[3] - 0.1 }, { b.mx[1] + 0.1, b.mx[2] + 0.1, b.mx[3] + 0.1 })) do
		if not o.earthly and not o.sky then
			for _, p in ipairs(b.pieces) do
				local a, z, c, d = p.mn, p.mx, o.mn, o.mx
				if a[1] <= d[1] + 0.1 and z[1] >= c[1] - 0.1 and a[2] <= d[2] + 0.1 and z[2] >= c[2] - 0.1 and a[3] <= d[3] + 0.1 and z[3] >= c[3] - 0.1 then
					for _, f in ipairs(p) do
						for _, g in ipairs(o.base) do
							if f[1] * g[1] + f[2] * g[2] + f[3] * g[3] < -0.9999 and abs(f[4] + g[4]) < 0.1 then
								local pts = f.pts
								for _, h in ipairs(o.base) do
									if h ~= g then pts = pts and MB.CSG.ClipPoly(pts, h[1], h[2], h[3], h[4]) end
								end
								if pts then out[#out + 1] = { f[1], f[2], f[3], f[4], pts = pts, s = bare } end
							end
						end
					end
				end
			end
		end
	end
	return out
end

function MB.FillEarth(W, mn, mx)
	local made
	for x = floor((mn[1] - 4) / E), floor((mx[1] + 4) / E) do
		for y = floor((mn[2] - 4) / E), floor((mx[2] + 4) / E) do
			for z = floor((mn[3] - 4) / E), floor((mx[3] + 4) / E) do
				local k = key(x, y, z)
				if not W.earth[k] then
					W.earth[k] = true
					local parts = {}
					local side = { earth = true }
					local function box(a, b) return MB.CSG.FromPlanes({ { 1, 0, 0, b[1], side }, { -1, 0, 0, -a[1], side }, { 0, 1, 0, b[2], side }, { 0, -1, 0, -a[2], side }, { 0, 0, 1, b[3], side }, { 0, 0, -1, -a[3], side } }) end
					local cube = box({ x * E, y * E, z * E }, { x * E + E, y * E + E, z * E + E })
					-- pour the cube down the tree and keep what lands in solid leaves
					local stack = { { W.head, cube } }
					while #stack > 0 do
						local t = table.remove(stack)
						local n, p = t[1], t[2]
						if n < 0 then
							if band(W.leafContents[-1 - n] or 1, 1) == 1 then parts[#parts + 1] = p end
						else
							local d = W.nodes[n]
							local back, front = MB.CSG.Split(p, d[1], d[2], d[3], d[4], side)
							if front then stack[#stack + 1] = { d[5], front } end
							if back then stack[#stack + 1] = { d[6], back } end
						end
					end
					for _, b in ipairs(MB.BrushesIn(W, cube.mn, cube.mx)) do
						if not b.earthly and #parts > 0 and #parts < 400 then
							local nxt = {}
							for _, p in ipairs(parts) do
								local rest = MB.CSG.Subtract(p, b.base, side)
								if rest then for _, r in ipairs(rest) do nxt[#nxt + 1] = r end else nxt[#nxt + 1] = p end
							end
							parts = nxt
						end
					end
					for i = #parts, 1, -1 do
						local p = parts[i]
						if p.mx[1] - p.mn[1] < 0.3 or p.mx[2] - p.mn[2] < 0.3 or p.mx[3] - p.mn[3] < 0.3 or MB.CSG.Volume(p) < 40 then table.remove(parts, i) end
					end
					if #parts > 0 then
						local b = { id = -2, earthly = true, vis = true, touched = true, cat = "dirt", pieces = parts, solids = parts, base = cube, mn = cube.mn, mx = cube.mx, removed = {}, fresh = true, contents = 1 }
						W.brushes[#W.brushes + 1] = b
						MB.Index(W, b)
						made = made or {}
						made[#made + 1] = b
						if CLIENT then b.faces = contacts(W, b) end
					end
				end
			end
		end
	end
	return made
end

-- This is asked thousands of times a second. No functions are made in here: LuaJIT can't compile that.
local mark = 0
local function try(t, out, n, ax, ay, az, bx, by, bz)
	local m = mark
	for i = 1, #t do
		local b = t[i]
		if b.mark ~= m then
			b.mark = m
			local p, q = b.mn, b.mx
			if p[1] <= bx and q[1] >= ax and p[2] <= by and q[2] >= ay and p[3] <= bz and q[3] >= az then n = n + 1 out[n] = b end
		end
	end
	return n
end
function MB.BrushesIn(W, mn, mx, out)
	out = out or {}
	mark = mark + 1
	local ax, ay, az, bx, by, bz = mn[1], mn[2], mn[3], mx[1], mx[2], mx[3]
	local n = try(W.big, out, #out, ax, ay, az, bx, by, bz)
	local grid = W.grid
	local x1, y1, z1 = floor(bx / CELL), floor(by / CELL), floor(bz / CELL)
	for x = floor(ax / CELL), x1 do
		for y = floor(ay / CELL), y1 do
			for z = floor(az / CELL), z1 do
				local t = grid[key(x, y, z)]
				if t then n = try(t, out, n, ax, ay, az, bx, by, bz) end
			end
		end
	end
	return out
end

-- The same for something that moves from s to e (reaching lo and hi to its sides): only what lies along the way, not all of the box round it.
function MB.BrushesAlong(W, sx, sy, sz, ex, ey, ez, lx, ly, lz, hx, hy, hz, out)
	out = out or {}
	mark = mark + 1
	local ax, ay, az = min(sx, ex) + lx, min(sy, ey) + ly, min(sz, ez) + lz
	local bx, by, bz = max(sx, ex) + hx, max(sy, ey) + hy, max(sz, ez) + hz
	local n = try(W.big, out, #out, ax, ay, az, bx, by, bz)
	local grid = W.grid
	local dx, dy, dz = ex - sx, ey - sy, ez - sz
	for x = floor(ax / CELL), floor(bx / CELL) do
		local t0, t1 = 0, 1 -- the part of the way where it touches this layer of cells
		if dx > 1e-6 or dx < -1e-6 then
			local p, q = (x * CELL - hx - sx) / dx, ((x + 1) * CELL - lx - sx) / dx
			if p > q then p, q = q, p end
			t0, t1 = max(t0, p), min(t1, q)
		end
		if t0 <= t1 then
			local y0, y1 = sy + dy * t0, sy + dy * t1
			if y0 > y1 then y0, y1 = y1, y0 end
			for y = floor((y0 + ly) / CELL), floor((y1 + hy) / CELL) do
				local u0, u1 = t0, t1
				if dy > 1e-6 or dy < -1e-6 then
					local p, q = (y * CELL - hy - sy) / dy, ((y + 1) * CELL - ly - sy) / dy
					if p > q then p, q = q, p end
					u0, u1 = max(u0, p), min(u1, q)
				end
				if u0 <= u1 then
					local z0, z1 = sz + dz * u0, sz + dz * u1
					if z0 > z1 then z0, z1 = z1, z0 end
					for z = floor((z0 + lz) / CELL), floor((z1 + hz) / CELL) do
						local t = grid[key(x, y, z)]
						if t then n = try(t, out, n, ax, ay, az, bx, by, bz) end
					end
				end
			end
		end
	end
	return out
end

-- Start reading as soon as the game is up.
function MB.Load()
	MB.World, MB.Ready, MB.Failed, MB.Loading = nil, false, nil, true
	local W = {}
	local co = coroutine.create(function() parse(W) end)
	local t0, used, last, over = SysTime(), 0, SysTime(), false
	local function step()
		if over then return end
		local t = SysTime()
		last = t
		budget = t + (CLIENT and 0.006 or 0.008)
		local ok, err = coroutine.resume(co)
		used = used + SysTime() - t
		if not ok then
			over = true
			hook.Remove(CLIENT and "PreRender" or "Tick", "mb_load")
			timer.Remove("mb_load")
			MB.Failed = err
			ErrorNoHalt("[Procedural Damage] couldn't read this map: " .. tostring(err) .. "\n" .. debug.traceback(co) .. "\n")
		elseif coroutine.status(co) == "dead" then
			over = true
			hook.Remove(CLIENT and "PreRender" or "Tick", "mb_load")
			timer.Remove("mb_load")
			MB.World = W
			print(("[Procedural Damage] %s: %d solid pieces ready (%.1f s of work over %.1f s)"):format(game.GetMap(), #W.brushes, used, SysTime() - t0))
			MB.Start(W)
		end
	end
	hook.Add(CLIENT and "PreRender" or "Tick", "mb_load", step)
	-- Any addon that answers this hook keeps it from everybody after it, and then the map would be "still being read" for ever.
	timer.Create("mb_load", 0, 0, function() if SysTime() - last > 0.3 then last = last - 1 step() last = last - 1 end end)
end
hook.Add("InitPostEntity", "mb_load", MB.Load)
timer.Create("mb_begin", 3, 0, function()
	if not MB.Loading and (SERVER or IsValid(LocalPlayer())) then MB.Load() end
	if MB.Loading then timer.Remove("mb_begin") end
end)
