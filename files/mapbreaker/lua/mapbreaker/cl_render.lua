--[[ How the holes are drawn.
     The engine paints its whole, unbroken map first. Then, before any entity is drawn:
       1. mark the pixels where the engine painted a surface that no longer exists
       2. wipe picture and depth in those pixels only
       3. paint our own copy of the broken map there, then the sky where the map has sky
     Everything after that (players, props, water, glass, effects) is drawn by the engine as usual and just fits. ]]
local CSG = MB.CSG
local min, max, abs, floor, sqrt = math.min, math.max, math.abs, math.floor, math.sqrt
local cvQ = CreateClientConVar("mb_quality", "2", true, false, "Detail of light seen through holes", 1, 3)
MB.cvDebug = CreateClientConVar("mb_showmap", "0", false, false, "Debug: 1 replaces the whole view with our copy of the map", 0, 1)

local white = CreateMaterial("mb_white5", "UnlitGeneric", { ["$basetexture"] = "color/white", ["$vertexcolor"] = 1 })
local mats = {}

local function texOf(name)
	local m = Material(name)
	if m:IsError() then
		local plain = name:gsub("^maps/[^/]+/", ""):gsub("_%-?%d+_%-?%d+_%-?%d+$", "")
		if plain ~= name then m = Material(plain) end
	end
	return m
end

local function make(key, tex, extra)
	local d = { ["$basetexture"] = tex, ["$vertexcolor"] = 1, ["$model"] = 0, ["$color"] = "[4 4 4]" }
	for k, v in pairs(extra or {}) do d[k] = v end
	local lit = { ["$basetexture"] = tex, ["$model"] = 0, ["$alphatest"] = d["$alphatest"], ["$translucent"] = nil }
	return { mat = CreateMaterial("mb9_" .. key, "UnlitGeneric", d), flash = CreateMaterial("mb9f_" .. key, "VertexLitGeneric", lit), key = key, tex = tex, glass = d["$translucent"] == 1 }
end

--[[ Most walls and floors in Source also mirror their surroundings a little. In a dark room that is nearly all the light there is.
     It is added in a pass of its own, with the same picture of the surroundings (cubemap) and the same mask the map uses. ]]
local function shineOf(m, key, base)
	local env = m:GetTexture("$envmap")
	if not env or env:IsError() then return end
	local name = env:GetName():gsub("%.hdr$", "")
	if name == "" or name:lower():find("env_cubemap", 1, true) or name:sub(1, 1) == "_" then return end
	local t = m:GetVector("$envmaptint")
	local d = { ["$envmap"] = name, ["$color"] = "[0 0 0]", ["$additive"] = 1, ["$model"] = 0,
		["$envmaptint"] = t and ("[%.3f %.3f %.3f]"):format(t.x, t.y, t.z) or "[1 1 1]", ["$envmapcontrast"] = m:GetFloat("$envmapcontrast") or 0, ["$envmapsaturation"] = m:GetFloat("$envmapsaturation") or 1 }
	local bump = m:GetTexture("$bumpmap")
	local flags = m:GetInt("$flags") or 0
	if (m:GetInt("$normalmapalphaenvmapmask") or 0) == 1 or bit.band(flags, 0x400000) ~= 0 then
		if not bump or bump:IsError() then return end
		d["$basetexture"], d["$translucent"] = bump:GetName(), 1 -- its alpha says how shiny
	else
		d["$basetexture"] = base
		if (m:GetInt("$basealphaenvmapmask") or 0) == 1 or bit.band(flags, 0x100000) ~= 0 then d["$basealphaenvmapmask"] = 1 end
		local mask = m:GetTexture("$envmapmask")
		if mask and not mask:IsError() then d["$envmapmask"] = mask:GetName() end
	end
	return CreateMaterial("mb1s_" .. key, "UnlitGeneric", d)
end

local function matFor(tex) -- returns first layer, second layer (for blended ground)
	local t = mats[tex.id]
	if t then return t[1], t[2] end
	local m = texOf(tex.name)
	local a = not m:IsError() and m:GetTexture("$basetexture")
	t = {}
	if not a or a:IsError() then
		t[1] = make("plain", "color/white")
		t[1].tint = { MB.Gamma(tex.ref[1]), MB.Gamma(tex.ref[2]), MB.Gamma(tex.ref[3]) }
	else
		local extra = {}
		if (m:GetInt("$alphatest") or 0) == 1 then extra["$alphatest"] = 1 end
		if bit.band(m:GetInt("$flags") or 0, 0x100) ~= 0 then extra["$alphatest"] = 1 end
		if bit.band(m:GetInt("$flags") or 0, 0x200000) ~= 0 then extra["$translucent"] = 1 end
		if bit.band(m:GetInt("$flags") or 0, 0x2000) ~= 0 then extra["$nocull"] = 1 end
		t[1] = make(tex.id .. game.GetMap(), a:GetName(), extra)
		if not t[1].glass and not extra["$alphatest"] then t[1].shine = shineOf(m, tex.id .. game.GetMap(), a:GetName()) end
		local b = m:GetTexture("$basetexture2")
		if b and not b:IsError() and m:GetShader():lower():find("transition") then
			t[2] = make(tex.id .. "b" .. game.GetMap(), b:GetName(), { ["$vertexalpha"] = 1, ["$translucent"] = 1 })
			t[2].blend, t[2].map = true, true
		end
	end
	t[1].map = true
	mats[tex.id] = t
	return t[1], t[2]
end

MB.MakeMat, MB.MatFor = make, matFor
local insides = {}
local function insideFor(cat)
	local t = insides[cat]
	if t then return t end
	for _, n in ipairs(MB.Mats[cat].inside) do
		local m = Material(n)
		local a = not m:IsError() and m:GetTexture("$basetexture")
		if a and not a:IsError() then t = make("in_" .. cat, a:GetName()) break end
	end
	if not t then
		t = make("in_" .. cat, "color/white")
		local d = MB.Mats[cat].dust
		t.tint = { d[1] / 255, d[2] / 255, d[3] / 255 }
	end
	insides[cat] = t
	return t
end
MB.InsideFor = insideFor

---- Turning solids into meshes ----

local function hash(x, y, z)
	local v = math.sin(x * 0.171 + y * 0.293 + z * 0.417) * 43758.5
	return v - floor(v)
end

local function bary(tri, x, y, z)
	local a, b, c = tri[1], tri[2], tri[3]
	local v0x, v0y, v0z, v1x, v1y, v1z, v2x, v2y, v2z = b[1] - a[1], b[2] - a[2], b[3] - a[3], c[1] - a[1], c[2] - a[2], c[3] - a[3], x - a[1], y - a[2], z - a[3]
	local d00, d01, d11, d20, d21 = v0x * v0x + v0y * v0y + v0z * v0z, v0x * v1x + v0y * v1y + v0z * v1z, v1x * v1x + v1y * v1y + v1z * v1z, v2x * v0x + v2y * v0y + v2z * v0z, v2x * v1x + v2y * v1y + v2z * v1z
	local den = d00 * d11 - d01 * d01
	if abs(den) < 1e-9 then return 1, 0, 0 end
	local v, w = (d11 * d20 - d01 * d21) / den, (d00 * d21 - d01 * d20) / den
	return 1 - v - w, v, w
end

-- Sunlight is brighter than a vertex colour can be, so colours are stored darker and the material ($color, a linear 4) brightens them again.
local BRIGHT = 4 ^ (1 / 2.2)
local function col(r, g, b, a) return Color(min(r * 255 / BRIGHT, 255), min(g * 255 / BRIGHT, 255), min(b * 255 / BRIGHT, 255), a or 255) end

MB.VertexColor = col

local function bin(bins, mat)
	local t = bins[mat]
	if not t then t = {} bins[mat] = t bins.order[#bins.order + 1] = mat end
	return t
end

-- What "outer" is working on. Kept out here so that its parts are not made anew for each of thousands of little pieces.
local _W, _b, _s, _tri, _tv, _tw, _th, _T1, _T2, _tint, _fall, _nx, _ny, _nz, _n, _bu, _bv, _small, _left
local smalls, lefts = { 128, 48, 28 }, { 40, 260, 700 }
local function vert(x, y, z)
	local W, s, tri, tv, tint = _W, _s, _tri, _tv, _tint
	local fx, fy, fz, u, v, al = x, y, z, nil, nil, 0
	if tri then
		local i, j, k = bary(tri, x, y, z)
		local A, B, C = tri[1], tri[2], tri[3]
		fx, fy, fz = A.flat[1] * i + B.flat[1] * j + C.flat[1] * k, A.flat[2] * i + B.flat[2] * j + C.flat[2] * k, A.flat[3] * i + B.flat[3] * j + C.flat[3] * k
		u, v, al = A.u * i + B.u * j + C.u * k, A.v * i + B.v * j + C.v * k, max(min(A.alpha * i + B.alpha * j + C.alpha * k, 1), 0)
	end
	local r, g, bl = MB.LightOn(W, s, x, y, z, u, v)
	if not r and not tri then
		r, g, bl = MB.LightNear(W, s, x, y, z)
		if _b.touched then -- lies open now: its neighbours may be in the dark, it isn't
			local a, c, d = MB.OpenLight(W, x, y, z, _nx, _ny, _nz)
			if r then r, g, bl = max(r, a), max(g, c), max(bl, d) elseif a + c + d > 0.01 then r, g, bl = a, c, d end
		end
	end
	if r then r, g, bl = MB.Gamma(r), MB.Gamma(g), MB.Gamma(bl)
	elseif _fall then r, g, bl = _fall[1], _fall[2], _fall[3]
	else r, g, bl = 0.45, 0.45, 0.45 end
	if tint then r, g, bl = r * tint[1], g * tint[2], bl * tint[3] end
	return { pos = Vector(x, y, z), normal = _n, u = (fx * tv[1] + fy * tv[2] + fz * tv[3] + tv[4]) / _tw - _bu, v = (fx * tv[5] + fy * tv[6] + fz * tv[7] + tv[8]) / _th - _bv,
		color = col(r, g, bl), r = r, g = g, b = bl, al = al }
end
local function over(q) return { pos = q.pos, normal = _n, u = q.u, v = q.v, color = Color(q.color.r, q.color.g, q.color.b, q.al * 255) } end
local function split(a, c, d, deep)
	local p, q, o = a.pos, c.pos, d.pos
	if deep < 14 and _left > 0 and not _tri then
		local e1, e2, e3 = p:DistToSqr(q), q:DistToSqr(o), o:DistToSqr(p)
		local m = max(e1, e2, e3)
		if m > _small then
			if m == e2 then a, c, d = c, d, a elseif m == e3 then a, c, d = d, a, c end
			p, q, o = a.pos, c.pos, d.pos
			local h = vert((p.x + q.x) / 2, (p.y + q.y) / 2, (p.z + q.z) / 2)
			local want = m > 400 * 400 or abs(h.r - (a.r + c.r) / 2) + abs(h.g - (a.g + c.g) / 2) > 0.035
			if not want then
				local w = vert((p.x + q.x + o.x) / 3, (p.y + q.y + o.y) / 3, (p.z + q.z + o.z) / 3)
				want = abs(w.r - (a.r + c.r + d.r) / 3) + abs(w.g - (a.g + c.g + d.g) / 3) > 0.035
			end
			if want then
				_left = _left - 1
				split(a, h, d, deep + 1)
				split(h, c, d, deep + 1)
				return
			end
		end
	end
	local T1, T2 = _T1, _T2
	local k = #T1
	T1[k + 1], T1[k + 2], T1[k + 3] = a, d, c -- the engine wants them clockwise
	if T2 and max(a.al, c.al, d.al) > 0.01 then
		k = #T2
		T2[k + 1], T2[k + 2], T2[k + 3] = over(a), over(d), over(c)
	end
end

-- A surface the map maker textured.
local outer
local Shape = MB.Shape
function outer(W, b, f, bins)
	local s = f.s
	local tex = s.ti.tex
	local m1, m2 = matFor(tex)
	if m1.glass then return end -- the engine draws it later
	if MB.Pic.on and not f.raw and not s.tri and not b.disp and not b.glass and (b.touched or b.marks or b.fallen) then
		local cover, bare = MB.Pic.Split(W, b, f, f.pts)
		for _, c in ipairs(cover) do MB.Pic.Lit(bin(bins, c[1].m), c[1], c[2]) end
		for _, p in ipairs(bare) do
			if b.open then bins.raw, p = true, Shape.Within(p, b.open, 0) end
			if p then outer(W, b, { f[1], f[2], f[3], f[4], pts = p, s = s, raw = true }, bins) end
		end
		return
	end
	_W, _b, _s, _tri = W, b, s, s.tri
	_tv, _tw, _th = s.ti.v, tex.w, tex.h
	_T1, _T2 = bin(bins, m1), m2 and bin(bins, m2) or nil
	_tint = m1.tint
	_fall = b.lit and MB.CutLight(b.lit).a or nil
	_nx, _ny, _nz = f[1], f[2], f[3]
	_n = Vector(f[1], f[2], f[3])
	local pts, tv = f.pts, _tv
	_bu = floor((pts[1][1] * tv[1] + pts[1][2] * tv[2] + pts[1][3] * tv[3] + tv[4]) / _tw)
	_bv = floor((pts[1][1] * tv[5] + pts[1][2] * tv[6] + pts[1][3] * tv[7] + tv[8]) / _th)
	local Q = cvQ:GetInt()
	_small, _left = smalls[Q] ^ 2, lefts[Q]
	local V = {}
	for i = 1, #pts do V[i] = vert(pts[i][1], pts[i][2], pts[i][3]) end
	for i = 2, #V - 1 do split(V[1], V[i], V[i + 1], 0) end
end

-- Broken surfaces. pts may carry smooth normals: { x, y, z, nx, ny, nz }.
local shades = { concrete = 1.2, brick = 1.2, plaster = 1.3, tile = 1.3, wood = 1.05, metal = 0.85, dirt = 1.1, rock = 1.2 }
local function rough(b, pts, nx, ny, nz, bins, cat, cut)
	local m = insideFor(cat)
	local T = bin(bins, m)
	local own = cut
	cut = cut or b.lit
	local L = cut and MB.CutLight(cut)
	-- the flat direction decides how the texture lies
	local p, q, r = pts[1], pts[2], pts[3]
	local gx, gy, gz = (q[2] - p[2]) * (r[3] - p[3]) - (q[3] - p[3]) * (r[2] - p[2]), (q[3] - p[3]) * (r[1] - p[1]) - (q[1] - p[1]) * (r[3] - p[3]), (q[1] - p[1]) * (r[2] - p[2]) - (q[2] - p[2]) * (r[1] - p[1])
	local ax, ay, az = abs(gx), abs(gy), abs(gz)
	local fx, fy, fz = nx or p[4], ny or p[5], nz or p[6]
	local flip = gx * fx + gy * fy + gz * fz < 0
	local size = cat == "brick" and 110 or own and max(min(own.r * 3.2, 150), 44) or 128
	local scale = 1 / size
	local burnt = own and ((own.kind == "blast" or own.kind == "breach") and 0.3 or own.kind == "burn" and 0.85 or own.kind == "torch" and 0.5 or own.kind == "laser" and 0.25) or 0
	local base, tint = shades[cat] or 0.9, m.tint
	local V = {}
	for i = 1, #pts do
		local v = pts[i]
		local x, y, z = v[1], v[2], v[3]
		local vx, vy, vz = nx or v[4], ny or v[5], nz or v[6]
		local l = sqrt(vx * vx + vy * vy + vz * vz)
		if l > 0 then vx, vy, vz = vx / l, vy / l, vz / l end
		local cr, cg, cb = 0.4, 0.4, 0.4
		if L then
			local dep = (x - cut.x) * cut.dx + (y - cut.y) * cut.dy + (z - cut.z) * cut.dz
			local k = max(min(dep / max(cut.depth, 4), 1), 0)
			local w = base
			if own then
				-- light falls in from the opening; the deeper and the more turned away, the darker
				local open = -(vx * cut.dx + vy * cut.dy + vz * cut.dz)
				w = w * (1 - 0.38 * k ^ 0.7) * (0.56 + 0.44 * max(open, 0) + 0.2 * vz)
				if k < 0.18 then w = w * (1.1 - k * 0.55) end -- fresh, clean breaks along the edge
				w = w * (1 - burnt * (0.55 + 0.45 * k))
				-- lumps and pits
				w = w * (1 + 0.26 * MB.Shape.Noise(x * 0.19, y * 0.19, z * 0.19) + 0.22 * MB.Shape.Noise(x * 0.61, y * 0.61, z * 0.61))
			else w = w * (0.8 + 0.12 * vz) end
			local r1, g1, b1 = L.a[1] * (1 - k) + L.b[1] * k, L.a[2] * (1 - k) + L.b[2] * k, L.a[3] * (1 - k) + L.b[3] * k
			local a, c, d = MB.OpenLight(MB.World, x, y, z, vx, vy, vz)
			r1, g1, b1 = max(r1, MB.Gamma(a) * 0.95), max(g1, MB.Gamma(c) * 0.95), max(b1, MB.Gamma(d) * 0.95)
			cr, cg, cb = r1 * w, g1 * w, b1 * w
		end
		if tint then cr, cg, cb = cr * tint[1], cg * tint[2], cb * tint[3] end
		local u, w
		if az >= ax and az >= ay then u, w = x, y elseif ax >= ay then u, w = y, z else u, w = x, z end
		V[i] = { pos = Vector(x, y, z), normal = Vector(vx, vy, vz), u = u * scale, v = -w * scale, color = col(cr, cg, cb) }
	end
	for i = 2, #V - 1 do
		local k = #T
		if flip then T[k + 1], T[k + 2], T[k + 3] = V[1], V[i], V[i + 1] else T[k + 1], T[k + 2], T[k + 3] = V[1], V[i + 1], V[i] end
	end
end

local function plain(T, f)
	local c = color_white
	local p = f.pts
	local n = Vector(f[1], f[2], f[3])
	local function v(q) return { pos = Vector(q[1], q[2], q[3]), normal = n, u = 0, v = 0, color = c } end
	for i = 2, #p - 1 do local k = #T T[k + 1], T[k + 2], T[k + 3] = v(p[1]), v(p[i + 1]), v(p[i]) end
end

-- What is gone from a surface is only needed as a stencil, but kept for as long as the hole is there: so as bare numbers, nine per triangle.
local function cutout(T, p)
	local k, a = #T, p[1]
	for i = 2, #p - 1 do
		local c, d = p[i + 1], p[i]
		T[k + 1], T[k + 2], T[k + 3], T[k + 4], T[k + 5], T[k + 6], T[k + 7], T[k + 8], T[k + 9] = a[1], a[2], a[3], c[1], c[2], c[3], d[1], d[2], d[3]
		k = k + 9
	end
end
local up = Vector(0, 0, 1)
local function stencil(T)
	local out = {}
	for i = 1, #T / 3 do out[i] = { pos = Vector(T[i * 3 - 2], T[i * 3 - 1], T[i * 3]), normal = up, u = 0, v = 0, color = color_white } end
	return out
end

local working, stopAt = false, 0 -- see MB.Rest
local function toMesh(T, mat)
	local out = {}
	local most = working and 9000 or 30000 -- while the game runs on, never one that takes long
	for i = 1, #T, most do
		if working and SysTime() > stopAt then coroutine.yield() end
		local part = T
		if #T > most then part = {} for k = i, min(i + most - 1, #T) do part[#part + 1] = T[k] end end
		local m = Mesh(mat)
		m:BuildFromTriangles(part)
		out[#out + 1] = m
	end
	return out
end

-- Only made when it is really drawn: most of what the engine shows itself never is.
local Lazy = {}
Lazy.__index = Lazy
function Lazy:Draw()
	if not self.list then self.list, self.T = toMesh(self.T, self.mat), nil end
	for _, m in ipairs(self.list) do m:Draw() end
end
function Lazy:Destroy() for _, m in ipairs(self.list or {}) do m:Destroy() end self.list, self.T = {}, nil end
function MB.LazyMesh(T, mat) return setmetatable({ T = T, mat = mat }, Lazy) end

local free

-- Is what was worked out for this solid still right?
local function current(b, c) return c.t == b.touched and not (c.raw and b.open and c.n ~= b.open.n) end

local function face(W, b, f, pts, bins, cat)
	local s = f.s
	if s.draw then
		if not b.glass then outer(W, b, { f[1], f[2], f[3], f[4], pts = pts, s = s }, bins) end
	elseif b.touched and not b.glass and not s.earth and not s.cut then rough(b, pts, f[1], f[2], f[3], bins, cat) end
end

local function fan(T, pts, f) plain(T, { f[1], f[2], f[3], pts = pts }) end

local function merge(into, from)
	for _, m in ipairs(from.order) do
		local T, S = bin(into, m), from[m]
		local n = #T
		for i = 1, #S do T[n + i] = S[i] end
	end
end

--[[ Every hole keeps its surface as a list of small polygons ("bits"). When another hole is made next to it,
     only the bits that one reaches are cut again. bit = { pts, face = nr } or { pts, n = normal } (lips) or { pts } (bowl). ]]
local function boxed(it)
	local ax, ay, az, bx, by, bz = math.huge, math.huge, math.huge, -math.huge, -math.huge, -math.huge
	for _, p in ipairs(it.pts) do ax, ay, az, bx, by, bz = min(ax, p[1]), min(ay, p[2]), min(az, p[3]), max(bx, p[1]), max(by, p[2]), max(bz, p[3]) end
	it.mn, it.mx = { ax, ay, az }, { bx, by, bz }
	return it
end

-- A small broken lip along a cut edge, which also closes the hairline between two surfaces.
local function lips(rim, nx, ny, nz, into, add)
	for i, c in ipairs(rim) do
		if i % 24 == 0 then MB.Rest() end
		local p, q, k = c[1], c[2], c[3]
		local ax, ay, az = nx or p[4], ny or p[5], nz or p[6]
		local w = min(k.r * 0.03, 0.5)
		local function low(v)
			local x, y, z = k.x - v[1], k.y - v[2], k.z - v[3]
			local a = x * ax + y * ay + z * az
			x, y, z = x - a * ax, y - a * ay, z - a * az
			local l = max(sqrt(x * x + y * y + z * z), 0.01)
			return { v[1] + (x / l - ax * into) * w, v[2] + (y / l - ay * into) * w, v[3] + (z / l - az * into) * w }
		end
		local mx, my, mz = k.x - p[1], k.y - p[2], k.z - p[3]
		local l = max(sqrt(mx * mx + my * my + mz * mz), 0.01)
		add({ p, q, low(q), low(p) }, { mx / l + ax, my / l + ay, mz / l + az }, k)
	end
end

--[[ Working out a hole takes longer than one frame should, so it is done in small portions.
     MB.Rest is called all over the slow parts and stops there when the time of this frame is up. ]]
local function rest() if working and SysTime() > stopAt then coroutine.yield() end end
MB.Rest = rest
function MB.RestNow() if working then coroutine.yield() return true end end -- nothing to do until the next frame

-- How much wider than the piece itself the place it fell out of is. Round holes are ragged, a laser cut is exact.
local function slack(d)
	if not d.slack then
		d.slack = 2.5
		for i = 1, #d do local c = d[i].s and d[i].s.cut if c and c.kind == "laser" then d.slack = 0.3 end end
	end
	return d.slack
end

-- Laser cuts leave big polygons; a round hole through them needs small ones.
local function chop(list, near, skip, nx, ny, nz)
	local h
	for _, k in ipairs(near) do
		if k ~= skip and not k.box then Shape.Surface(k) h = min(h or 99, max(5 * k.r / k.n, 0.5)) end
	end
	if not h then return list end
	local out = {}
	for _, p in ipairs(list) do
		local x, y, z = nx or p[1][4], ny or p[1][5], nz or p[1][6]
		MB.Rest()
		for _, q in ipairs(Shape.Grid(p, x, y, z, h)) do out[#out + 1] = q end
	end
	return out
end

local function dig(W, b, e, all)
	local o = e.o
	local bits, mask, near = {}, {}, {}
	for _, k in ipairs(all) do if k == o or Shape.Near(k, o) then near[#near + 1] = k end end
	Shape.Surface(o)
	local h = max(5 * o.r / o.n, 0.5)
	for i, list in pairs(e.squares) do
		local f = (b.faces or b.base)[i]
		for _, sq in ipairs(list) do
			local gone, rim = {}, {}
			rest()
			local grid
			if o.box then -- its own slot first, that is exact
				grid = {}
				for _, p in ipairs(chop(Shape.Without({ sq }, o.box, 0, gone), near, o, f[1], f[2], f[3])) do grid[#grid + 1] = p end
			else grid = Shape.Grid(sq, f[1], f[2], f[3], h) end
			for _, p in ipairs(Shape.Carve(grid, near, o.box and o or nil, gone, rim)) do bits[#bits + 1] = boxed({ pts = p, face = i }) end
			if f.s.draw then for _, p in ipairs(gone) do cutout(mask, p) end end
			if not b.glass then
				lips(rim, f[1], f[2], f[3], 1, function(pts, n, k)
					for _, r in ipairs(Shape.Carve({ pts }, near, k)) do bits[#bits + 1] = boxed({ pts = r, n = n, lit = k.cut }) end
				end)
			end
		end
	end
	if not b.glass then
		for _, s in ipairs(b.solids or { b.base }) do
			if Shape.Near(o, s) then
				for _, t in ipairs(Shape.Surface(o)) do
					local p = Shape.Within(t, s, 0)
					if p then
						rest()
						local rim = {}
						local list = Shape.Carve(o.box and chop({ p }, near, o) or { p }, near, o, nil, rim)
						for _, d in ipairs(b.fallen or {}) do if #list > 0 then list = Shape.Without(list, d, slack(d)) end end
						for _, q in ipairs(list) do bits[#bits + 1] = boxed({ pts = q }) end
						if #list > 0 then lips(rim, nil, nil, nil, 0, function(pts, n) bits[#bits + 1] = boxed({ pts = pts, n = n }) end) end
					end
				end
			end
		end
	end
	e.bits, e.mask, e.fresh = bits, mask, true
end

-- Another hole reaches into this one.
local function redig(b, e, k)
	local bits = {}
	for _, it in ipairs(e.bits) do
		if Shape.Near(k, it) then
			local gone, rim = {}, {}
			local f = it.face and (b.faces or b.base)[it.face]
			rest()
			local list = { it.pts }
			if e.o.box and not k.box then local m = f or it.n or {} list = chop(list, { k }, nil, m[1], m[2], m[3]) end
			list = Shape.Carve(list, { k }, nil, gone, rim, true)
			if #gone == 0 then bits[#bits + 1] = it else
				for _, p in ipairs(list) do bits[#bits + 1] = boxed({ pts = p, face = it.face, n = it.n, lit = it.lit }) end
				if f and f.s.draw then for _, p in ipairs(gone) do cutout(e.mask, p) end end
				if not b.glass and #list > 0 and not it.n then
					if f then lips(rim, f[1], f[2], f[3], 1, function(pts, n) bits[#bits + 1] = boxed({ pts = pts, n = n, lit = k.cut }) end)
					else lips(rim, nil, nil, nil, 0, function(pts, n) bits[#bits + 1] = boxed({ pts = pts, n = n }) end) end
				end
			end
		else bits[#bits + 1] = it end
	end
	e.bits, e.fresh = bits, true
end

-- Finished triangles are only remembered for the holes made or changed last; the rest would fill the memory.
local warm = {}
local function begin(W, b, e, cat) if e.nat and not e.wait then MB.Look.Paint(W, b, e, cat, shades[cat] or 0.9) end end
local function paint(W, b, e, cat)
	if e.nat then
		begin(W, b, e, cat)
		local bins = e.wait and MB.Look.Finish(W, b, e, cat, bin, merge, outer)
		if bins then return bins end
		MB.Note("holes: one was left to Lua")
		MB.Look.Drop(e)
		dig(W, b, e, b.marks)
	end
	local bins = { order = {} }
	for _, it in ipairs(e.bits) do
		if not it.out then
			rest()
			it.out = { order = {} }
			if it.face then face(W, b, (b.faces or b.base)[it.face], it.pts, it.out, cat)
			elseif it.n then rough(b, it.pts, it.n[1], it.n[2], it.n[3], it.out, cat, it.lit or e.o.cut)
			else rough(b, it.pts, nil, nil, nil, it.out, cat, e.o.cut) end
		end
		merge(bins, it.out)
	end
	for i, w in ipairs(warm) do if w == e then table.remove(warm, i) break end end
	warm[#warm + 1] = e
	local n = 0
	for i = #warm, 1, -1 do
		n = n + #warm[i].bits
		if n > 9000 and i < #warm then for _, it in ipairs(table.remove(warm, i).bits) do it.out = nil end end
	end
	return bins
end

--[[ Keeps the look of a damaged solid up to date. Only what a new hole touches is worked out again. ]]
local function look(W, b)
	local marks, cat = b.marks or {}, MB.Cat(W, b)
	local fell = b.fallen and #b.fallen or 0
	local v = b.looks
	if not v or v.fell ~= fell then
		if v then for _, e in ipairs(v.holes) do MB.Look.Drop(e) end end
		v = { n = 0, fell = fell, holes = {}, rest = {}, mask = {}, kept = {} }
		for i, f in ipairs(b.faces or b.base) do
			-- big faces in tiles, so that a new hole only disturbs the tiles around it
			local wide = 0
			for _, p in ipairs(f.pts) do wide = max(wide, abs(p[1] - f.pts[1][1]), abs(p[2] - f.pts[1][2]), abs(p[3] - f.pts[1][3])) end
			local list, gone = b.disp and { f.pts } or Shape.Grid(f.pts, f[1], f[2], f[3], max(wide / 8, 96)), {}
			for _, d in ipairs(b.fallen or {}) do rest() list = Shape.Without(list, d, slack(d), gone) end
			v.rest[i] = list
			if f.s.draw then for _, p in ipairs(gone) do cutout(v.mask, p) end end
		end
		b.looks = v
	end
	if b.opened then -- something big in front of these holes is gone: they are lit anew
		for _, e in ipairs(v.holes) do
			for _, room in ipairs(b.opened) do
				if (e.bits or e.nat) and Shape.Near(e.o, room) then
					e.fresh, e.ready, e.anew, e.outs = true, nil, true, nil
					for _, it in ipairs(e.bits or {}) do it.out = nil end
					break
				end
			end
		end
		b.opened = nil
	end
	for n = v.n + 1, #marks do
		rest()
		local o = marks[n]
		local e = { o = o, squares = {} }
		for i, list in ipairs(v.rest) do
			local f = (b.faces or b.base)[i]
			local left, sq = Shape.Frame(list, o, f[1], f[2], f[3], f[4])
			v.rest[i] = left
			e.squares[i] = sq
		end
		for _, h in ipairs(v.holes) do
			if (h.bits or h.nat) and Shape.Near(h.o, o) then
				if h.bits then redig(b, h, o) elseif MB.Look.Redig(h, o) then h.fresh, h.mask = true, nil else MB.Look.Drop(h) end
			end
		end
		v.holes[#v.holes + 1] = e
	end
	if not b.disp and #marks > 0 then MB.Innards(b, cat, v, marks, v.n + 1) end
	v.n = #marks
	for _, e in ipairs(v.holes) do
		if not e.bits and not e.nat then
			if MB.Look.On() and MB.Look.Dig(b, e, marks, slack) then e.fresh, e.mask = true, nil else dig(W, b, e, marks) end
			rest()
		end
	end
	-- the untouched rest of each face; pieces already worked out are reused
	local keep, row, same = {}, {}, v.row ~= nil
	for i, list in ipairs(v.rest) do
		for _, p in ipairs(list) do
			local c = v.kept[p]
			if not c or not current(b, c) then rest() c = { order = {}, t = b.touched, n = b.open and b.open.n } face(W, b, (b.faces or b.base)[i], p, c, cat) end
			keep[p] = c
			row[#row + 1] = c
			if same and v.row[#row] ~= c then same = false end
		end
	end
	v.kept = keep
	if not same or #row ~= #v.row then v.row = row end -- still the same table: nothing changed
	return v
end

-- What is left of a face of the map.
function MB.FacePolys(b, i)
	if b.disp then return {} end
	if not b.marks and not b.fallen then return { b.base[i].pts } end
	local v, out = b.looks, {}
	if not v or v.n ~= #(b.marks or {}) or v.fell ~= (b.fallen and #b.fallen or 0) then v = look(MB.World, b) end
	for _, p in ipairs(v.rest[i] or {}) do out[#out + 1] = p end
	for _, e in ipairs(v.holes) do
		if e.nat then MB.Look.Polys(e, i, out) end
		for _, it in ipairs(e.bits or {}) do if it.face == i then out[#out + 1] = it.pts end end
	end
	return out
end

local function drawsOf(bins, out)
	for _, m in ipairs(bins.order) do
		local T = bins[m]
		if #T > 0 then
			if m.lit then
				local me = MB.LazyMesh(T, m.mat)
				out[#out + 1] = { me, m, me }
			else
				-- A mesh only keeps what its material asks for, and the plain one doesn't ask which way a surface faces.
				-- Light and reflections depend on just that, so they get a mesh of their own.
				local facing = not m.blend and not m.glass and toMesh(T, m.flash) or {}
				for k, me in ipairs(toMesh(T, m.mat)) do out[#out + 1] = { me, m, facing[k] } end
			end
		end
	end
	return out
end
local function drop(list) for _, d in ipairs(list or {}) do if d.Destroy then d:Destroy() else d[1]:Destroy() if d[3] and d[3] ~= d[1] then d[3]:Destroy() end end end end

--[[ A unit is a brush, or a whole patch of terrain: the smallest thing that is rebuilt. ]]
local function freeUnit(u)
	for _, p in pairs(u.parts or {}) do drop(p.draws) drop(p.mask) end
	drop(u.sky)
	u.parts, u.draws, u.mask, u.gmask, u.sky = nil, nil, nil, nil, nil
end

-- What has to be wiped where this hole is. The DLL's picture needs none of that, except in terrain and glass.
local function maskOf(b, e)
	if not e.nat then return e.mask end
	if MB.Pic.on and not b.disp and not b.glass then return {} end
	if not e.mask then
		e.mask = {}
		MB.Look.Mask(b, e, function(p) cutout(e.mask, p) end)
	end
	return e.mask
end

local function part(bins, mask)
	return { draws = drawsOf(bins, {}), mask = #mask > 0 and toMesh(stencil(mask), white) or {} }
end

-- One list of everything there is to draw of a unit.
local function gather(u)
	u.draws = {}
	local mask = {}
	for _, p in pairs(u.parts) do
		for _, d in ipairs(p.draws) do u.draws[#u.draws + 1] = d end
		for _, m in ipairs(p.mask) do mask[#mask + 1] = m end
	end
	u.mask, u.gmask = nil, nil
	if #mask > 0 then if u.glass then u.gmask = mask else u.mask = mask end end
end

--[[ The blocks that hold the sky have sky on every side, also on those buried in the ground or behind a wall.
     Only what borders on open air is sky; a hole that reaches the rest finds earth. ]]
local function skyParts(W, f)
	if f.open then return f.open, f.buried end
	local open, buried = {}, {}
	local stack = { { W.head, f.pts } }
	while #stack > 0 do
		local t = table.remove(stack)
		local n, pts = t[1], t[2]
		if n < 0 then
			local list = bit.band(W.leafContents[-1 - n] or 1, 1) == 1 and buried or open
			list[#list + 1] = pts
		else
			local d = W.nodes[n]
			local x, y, z = d[1], d[2], d[3]
			-- a hair in front of the face
			local back, front = Shape.ByPlane(pts, x, y, z, d[4] - (x * f[1] + y * f[2] + z * f[3]) * 0.4)
			if front then stack[#stack + 1] = { d[5], front } end
			if back then stack[#stack + 1] = { d[6], back } end
		end
	end
	f.open, f.buried = open, buried
	return open, buried
end

-- What a solid nobody touched looks like.
local function flatOf(W, b, cat)
	local flat = b.flat
	if flat and current(b, flat) and flat.lit == b.lit then return flat end
	flat = { order = {}, t = b.touched, lit = b.lit, n = b.open and b.open.n }
	for _, f in ipairs(b.faces or b.base) do
		if not (f.s.sky or (b.sky and not f.s.draw)) then rest() face(W, b, f, f.pts, flat, cat) end
	end
	b.flat = flat
	return flat
end

--[[ A patch of terrain is hundreds of little solids. Together they are quick to draw, but a shot into the grass changes only a few of them:
     so they are kept in tiles, and only the tiles something happened in are made again. ]]
local function tilesOf(u)
	if u.tiles and u.tiled == #u.list then return u.tiles end
	local wide = max(256, (u.mx[1] - u.mn[1]) / 4, (u.mx[2] - u.mn[2]) / 4)
	local at, tiles = {}, {}
	for _, b in ipairs(u.list) do
		local k = floor(((b.mn[1] + b.mx[1]) / 2 - u.mn[1]) / wide) * 64 + floor(((b.mn[2] + b.mx[2]) / 2 - u.mn[2]) / wide)
		local t = at[k]
		if not t then t = { list = {} } at[k] = t tiles[#tiles + 1] = t end
		t.list[#t.list + 1] = b
	end
	u.tiles, u.tiled = tiles, #u.list
	return tiles
end
--[[ What a tile is made of: its ground, and its holes a dozen at a time, in the order they were made. Each is { key, row, fresh, holes = true }:
     if the row is still the same and nothing in it is fresh, it looks the same as before. ]]
local holeNo = 0
local function tileParts(W, t)
	local row, n, holes = {}, 0, {}
	for _, b in ipairs(t.list) do
		if b.marks or b.fallen then
			local v = look(W, b)
			row[n + 1], row[n + 2] = v.row, v.mask
			n = n + 2
			for _, e in ipairs(v.holes) do
				if not e.no then holeNo = holeNo + 1 e.no = holeNo end
				e.b = b
				holes[#holes + 1] = e
			end
		else
			n = n + 1
			row[n] = flatOf(W, b, MB.Cat(W, b))
		end
	end
	local out = { { key = t, row = row } }
	table.sort(holes, function(a, b) return a.no < b.no end)
	t.dozens = t.dozens or {}
	for i = 1, #holes, 12 do
		local k = (i + 11) / 12
		local key = t.dozens[k] or {}
		t.dozens[k] = key
		local p = { key = key, row = {}, holes = true }
		for h = i, min(i + 11, #holes) do p.row[#p.row + 1] = holes[h] if holes[h].fresh then p.fresh = true end end
		out[#out + 1] = p
	end
	return out
end
local function stale(p, old)
	if p.fresh or not old or not old.row or #old.row ~= #p.row then return true end
	for i = 1, #p.row do if p.row[i] ~= old.row[i] then return true end end
	return false
end

--[[ Makes the new meshes of a unit and returns a function that puts them in place of the old ones, so the change can be seen
     all at once however long it took. Nothing that is drawn at the moment is touched before that. ]]
local function make(W, u)
	local parts, trash = {}, {}
	for k, p in pairs(u.parts or {}) do parts[k] = p end
	local function throw(p) trash[#trash + 1] = p.draws trash[#trash + 1] = p.mask end
	local base, bmask, sky = { order = {} }, {}, {}
	local glass, hurt = false, false
	local live, rows = {}, nil
	local ground = u.list[1].disp
	if ground then
		for _, b in ipairs(u.list) do if b.touched then hurt = true break end end
		for _, t in ipairs(tilesOf(u)) do
			for _, p in ipairs(tileParts(W, t)) do
				local key = p.key
				live[key] = true
				if stale(p, parts[key]) then
					local bins, mask = { order = {} }, {}
					if p.holes then
						for _, e in ipairs(p.row) do
							local b = e.b
							merge(bins, e.ready or paint(W, b, e, MB.Cat(W, b)))
							e.ready = nil
							local m = maskOf(b, e)
							for i = 1, #m do mask[#mask + 1] = m[i] end
							e.fresh, e.at = false, SysTime()
							rest()
						end
					else
						for _, q in ipairs(p.row) do
							if q.order then merge(bins, q)
							elseif type(q[1]) == "number" then for i = 1, #q do mask[#mask + 1] = q[i] end
							else for i = 1, #q do merge(bins, q[i]) end end
						end
					end
					if parts[key] then throw(parts[key]) end
					parts[key] = part(bins, mask)
					parts[key].row = p.row
				end
			end
		end
	end
	for _, b in ipairs(ground and {} or u.list) do
		local cat = MB.Cat(W, b)
		if b.touched then hurt = true end
		if b.glass then glass = true end
		if b.marks or b.fallen then
			local v = look(W, b)
			rows = #u.list == 1 and v.row
			if not (rows and parts.base and parts.base.row == rows) then
				for i = 1, #v.row do merge(base, v.row[i]) end
				rest()
				for i = 1, #v.mask do bmask[#bmask + 1] = v.mask[i] end
			end
			for _, B in pairs(v.inner and v.inner.bundles or {}) do
				live[B] = true
				if B.fresh or not parts[B] then
					if parts[B] then throw(parts[B]) end
					parts[B] = part(B.bins, {})
					B.fresh, B.bins = false, nil
				end
			end
			do
				for _, e in ipairs(v.holes) do
					local g = e.group
					if g and e.fresh and g.list then -- one of a merged group changed: every one on its own again
						for _, h in ipairs(g.list) do h.group, h.fresh = nil, true end
						g.list = nil
					end
				end
				for _, e in ipairs(v.holes) do
					local key = e.group or e
					live[key] = true
					if not e.group and (e.fresh or not parts[e]) then
						if parts[e] then throw(parts[e]) end
						parts[e] = part(e.ready or paint(W, b, e, cat), maskOf(b, e))
						e.ready = nil
						e.fresh, e.at = false, SysTime()
					end
				end
			end
		else
			if b.flat and (not current(b, b.flat) or b.flat.lit ~= b.lit) then b.flat = nil end
			if b.flat then merge(base, b.flat) end
			for _, f in ipairs(b.faces or b.base) do
				if f.s.sky or (b.sky and not f.s.draw) then
					local open, buried = skyParts(W, f)
					for _, p in ipairs(open) do fan(sky, p, f) end
					if b.touched then for _, p in ipairs(buried) do rough(b, p, f[1], f[2], f[3], base, "dirt") end end
				elseif not b.flat then face(W, b, f, f.pts, base, cat) end
			end
		end
	end
	live.base = rows and parts.base and parts.base.row == rows
	for k, p in pairs(parts) do if not live[k] then throw(p) parts[k] = nil end end
	if not parts.base then
		parts.base = part(base, bmask)
		parts.base.row = rows
	end
	local dome = #sky > 0 and toMesh(sky, white) or nil
	return function()
		for i = 1, #trash do drop(trash[i]) end
		drop(u.sky)
		u.sky = dome
		u.parts, u.touched, u.glass, u.dirty = parts, hurt, glass, false
		gather(u)
		if MB.Pic.on then for _, b in ipairs(u.list) do MB.Pic.Take(W, b) end end
	end
end
local function build(W, u) make(W, u)() end

-- The slow half of build, in portions: everything it is going to need is worked out and kept.
local function prepare(W, u, start)
	if u.list[1].disp then
		for _, t in ipairs(tilesOf(u)) do
			for _, p in ipairs(tileParts(W, t)) do
				if p.holes and stale(p, u.parts and u.parts[p.key]) then
					for _, e in ipairs(p.row) do
						local cat = MB.Cat(W, e.b)
						if start then begin(W, e.b, e, cat) rest() else e.ready = paint(W, e.b, e, cat) end
					end
				end
			end
			rest()
		end
		return
	end
	for _, b in ipairs(u.list) do
		local cat = MB.Cat(W, b)
		if b.marks or b.fallen then
			local v = look(W, b)
			for _, e in ipairs(v.holes) do
				local g = e.group
				if g and e.fresh and g.list then
					for _, h in ipairs(g.list) do h.group, h.fresh = nil, true end
					g.list = nil
				end
			end
			for _, e in ipairs(v.holes) do
				if not e.group and (e.fresh or not (u.parts and u.parts[e])) then
					if start then begin(W, b, e, cat) rest() else e.ready = paint(W, b, e, cat) end
				end
			end
			rest()
		elseif not start then flatOf(W, b, cat) end
	end
end

-- Holes nobody touched for a while are merged, eight at a time, so that there is less to draw.
local function settle(W, u, look)
	for _, b in ipairs(u.list) do
		local v = not b.disp and b.looks
		if v and #v.holes >= 8 then
			local list, now = {}, SysTime()
			for _, e in ipairs(v.holes) do
				if not e.group and not e.fresh and u.parts[e] and now - e.at > 6 then
					list[#list + 1] = e
					if #list == 8 then break end
				end
			end
			if #list == 8 then
				if look then return true end
				local all, mask, g, cat = { order = {} }, {}, { list = list }, MB.Cat(W, b)
				for _, e in ipairs(list) do
					merge(all, paint(W, b, e, cat))
					local m = maskOf(b, e)
					for i = 1, #m do mask[#mask + 1] = m[i] end
				end
				local new = part(all, mask)
				for _, e in ipairs(list) do
					drop(u.parts[e].draws) drop(u.parts[e].mask)
					u.parts[e], e.group = nil, g
				end
				u.parts[g] = new
				gather(u)
				return true
			end
		end
	end
end

free = freeUnit

-- The look of a cut-off piece of map: { { triangles, material }, ... } around its middle. quick: with plain edges, for the moment it
-- comes loose. paced: in a coroutine (MB.ChunkStep), which waits when its time is up.
local chunkStop
function MB.ChunkStep(co, budget)
	chunkStop = SysTime() + budget
	local ok, err = coroutine.resume(co)
	chunkStop = nil
	return ok, err
end
function MB.ChunkParts(d, quick, paced)
	local function pause() if paced and SysTime() > chunkStop then coroutine.yield() end end
	local W, mid = MB.World, MB.DropCenter(d)
	local bins = { order = {} }
	for _, t in ipairs(d.list) do
		local b, p, cat = t[1], t[2], t[3] == "sky" and "dirt" or t[3]
		-- Laser cuts are straight, so the solid already has the exact shape. Only ragged holes need fine work, and only round their edge.
		local near = {}
		if not d.lump and not quick then for _, o in ipairs(b.marks or {}) do if not o.box and Shape.Near(o, p) then Shape.Surface(o) near[#near + 1] = o end end end
		for i = 1, #p do
			local f = p[i]
			local cut = f.s and f.s.cut
			pause()
			if f.s and (d.lump or quick or not cut or cut.kind == "laser") then
				local list = { f.pts }
				if #near > 0 then
					local done = {}
					for _, o in ipairs(near) do
						local left, squares = Shape.Frame(list, o, f[1], f[2], f[3], f[4])
						list = left
						for _, sq in ipairs(squares or {}) do
							pause()
							for _, q in ipairs(Shape.Carve(Shape.Grid(sq, f[1], f[2], f[3], max(5 * o.r / o.n, 1.2)), near)) do done[#done + 1] = q end
						end
						if #list == 0 then break end
					end
					for _, q in ipairs(list) do done[#done + 1] = q end
					list = done
				end
				for _, q in ipairs(list) do
					pause()
					if f.s.draw and not (d.lump and (b.disp or f.s.tri)) then outer(W, b, { f[1], f[2], f[3], f[4], pts = q, s = f.s, raw = true }, bins) else rough(b, q, f[1], f[2], f[3], bins, cat, cut) end
				end
			end
		end
		for _, o in ipairs(near) do
			for _, tri in ipairs(Shape.Surface(o)) do
				pause()
				local q = Shape.Within(tri, p, 0.6)
				if q then for _, r in ipairs(Shape.Carve({ q }, near, o)) do rough(b, r, nil, nil, nil, bins, cat, o.cut) end end
			end
		end
	end
	local out = {}
	for _, m in ipairs(bins.order) do
		if not m.blend and #bins[m] > 0 then
			-- triangles share corners: each one is moved once, not once per triangle
			for _, v in ipairs(bins[m]) do if not v.own then v.own, v.pos = true, v.pos - mid end end
			out[#out + 1] = { triangles = bins[m], material = m.flash }
		end
	end
	return out
end

local job -- the picture being worked on
local units, hurtUnits, waiting, skyUnits = {}, {}, {}, {}
-- Units by area, so that whole areas out of sight are skipped at once
local CELL = 1024
local cells, cellAt = {}, {}
local function toCell(u)
	local k = u.r > CELL and "big" .. #cells or floor(u.x / CELL) .. "," .. floor(u.y / CELL) .. "," .. floor(u.z / CELL)
	local c = cellAt[k]
	if not c then
		c = { mn = { math.huge, math.huge, math.huge }, mx = { -math.huge, -math.huge, -math.huge } }
		cellAt[k] = c
		cells[#cells + 1] = c
	end
	if u.cell ~= c then c[#c + 1] = u u.cell = c end
	for i = 1, 3 do c.mn[i], c.mx[i] = min(c.mn[i], u.mn[i]), max(c.mx[i], u.mx[i]) end
	c.x, c.y, c.z = (c.mn[1] + c.mx[1]) / 2, (c.mn[2] + c.mx[2]) / 2, (c.mn[3] + c.mx[3]) / 2
	c.r = sqrt((c.mx[1] - c.mn[1]) ^ 2 + (c.mx[2] - c.mn[2]) ^ 2 + (c.mx[3] - c.mn[3]) ^ 2) / 2
end
local function allCells()
	cells, cellAt = {}, {}
	for _, u in ipairs(units) do u.cell = nil end
	for _, u in ipairs(units) do toCell(u) end
end
local peek, lastOpen = false, nil -- taking a picture of the sky; last place of the eye with a view of it

local function unitOf(b)
	local o = b.group or b
	if not o.unit then
		local u = { list = {}, mn = { math.huge, math.huge, math.huge }, mx = { -math.huge, -math.huge, -math.huge } }
		o.unit = u
		units[#units + 1] = u
		waiting[#waiting + 1] = u
	end
	return o.unit
end

local function addToUnit(b)
	local u = unitOf(b)
	u.list[#u.list + 1] = b
	for k = 1, 3 do u.mn[k], u.mx[k] = min(u.mn[k], b.mn[k]), max(u.mx[k], b.mx[k]) end
	u.x, u.y, u.z = (u.mn[1] + u.mx[1]) / 2, (u.mn[2] + u.mx[2]) / 2, (u.mn[3] + u.mx[3]) / 2
	u.r = sqrt((u.mx[1] - u.mn[1]) ^ 2 + (u.mx[2] - u.mn[2]) ^ 2 + (u.mx[3] - u.mn[3]) ^ 2) / 2
	b.inUnit = true
end

function MB.ClientStart(W)
	MB.StopBuild()
	for _, u in ipairs(units) do free(u) end
	units, hurtUnits, waiting = {}, {}, {}
	skyUnits = {}
	for _, b in ipairs(W.brushes) do
		addToUnit(b)
		local sky = b.sky
		if b.disp then W.terrain = true end
		if not b.disp then for _, f in ipairs(b.base) do if f.s.sky then sky = true end end end
		if sky and not b.unit then sky = false end
		if sky and not b.unit.isSky then b.unit.isSky = true skyUnits[#skyUnits + 1] = b.unit end
	end
	allCells()
	lastOpen = nil
	net.Start("mb_ready") net.SendToServer()
end

-- Called after holes are made: rebuild what changed right away.
function MB.Remesh(changed)
	local W = MB.World
	for b in pairs(changed) do
		if not b.inUnit then addToUnit(b) toCell(b.unit or b.group.unit) end
		unitOf(b).dirty = true
	end
	for b in pairs(changed) do
		local u = unitOf(b)
		if u.dirty then
			build(W, u)
			if not u.inHurt then u.inHurt = true hurtUnits[#hurtUnits + 1] = u end
		end
	end
end

-- The same, spread over a few frames. The old picture stays until the new one is complete.
local jobUnits, jobDone, jobAge
function MB.RemeshSoon(changed, done)
	local W = MB.World
	jobUnits, jobDone, jobAge = {}, done, 0
	local list = jobUnits
	for b in pairs(changed) do
		if not b.inUnit then addToUnit(b) toCell(b.unit or b.group.unit) end
		local u = unitOf(b)
		if not u.wip then u.wip = true list[#list + 1] = u end
	end
	job = coroutine.create(function()
		if MB.Look.On() then for _, u in ipairs(list) do prepare(W, u, true) end end -- the DLL can work on all of it at once
		for _, u in ipairs(list) do prepare(W, u) u.new = make(W, u) end
	end)
end
-- Big pieces of map nobody has seen yet, prepared the same way
local function buildSoon(u)
	u.wip = true
	jobUnits, jobDone, jobAge = { u }, nil, 0
	jobUnits.calm = true
	job = coroutine.create(function() prepare(MB.World, u) u.new = make(MB.World, u) end)
end
-- Other work that is too much for one frame.
function MB.Later(f) jobUnits, jobDone, jobAge = {}, nil, 0 job = coroutine.create(f) end
MB.BuildSoon = buildSoon
function MB.Building() return job ~= nil end
function MB.StopBuild()
	for _, u in ipairs(jobUnits or {}) do u.wip, u.new = nil, nil end
	job, jobUnits, jobDone = nil, nil, nil
end
function MB.BuildStep(budget)
	if not job then return end
	jobAge = jobAge + 1
	working, stopAt = true, SysTime() + min(budget * (1 + jobAge / 60), max(budget, 0.0045))
	local ok, err = coroutine.resume(job)
	working = false
	if not ok then ErrorNoHalt("[Procedural Damage] " .. tostring(err) .. "\n") end
	if ok and coroutine.status(job) ~= "dead" then return end
	local list, done, W = jobUnits, jobDone, MB.World
	job, jobUnits, jobDone = nil, nil, nil
	for _, u in ipairs(list) do
		u.wip = nil
		local new = u.new or make(W, u)
		u.new = nil
		new()
		for _, b in ipairs(u.list) do if not b.disp then b.flat = nil end end
		if not u.inHurt and not list.calm then u.inHurt = true hurtUnits[#hurtUnits + 1] = u end
	end
	if done then done() end
end

function MB.RemeshAll()
	MB.StopBuild()
	local keep = {}
	warm, waiting = {}, {} -- or they would hold on to all that was there
	for _, u in ipairs(units) do
		if u.list[1].earthly then free(u) else
			keep[#keep + 1] = u
			if u.inHurt then build(MB.World, u) u.inHurt = nil end
		end
	end
	units, hurtUnits = keep, {}
	allCells()
	for _, u in ipairs(units) do if not u.draws then waiting[#waiting + 1] = u end end
end

-- The light in the map changed: paint everything again, a bit at a time.
local relit = {}
function MB.Relight()
	for _, c in ipairs(MB.Cuts) do c.light = nil end
	relit = {}
	for _, u in ipairs(units) do
		if u.inHurt then relit[#relit + 1] = u elseif u.draws then free(u) waiting[#waiting + 1] = u end
	end
end
function MB.PaintAgain() MB.Relight() for _, u in ipairs(units) do if not u.draws then waiting[#waiting + 1] = u end end end
-- Does a hole in view show what the engine would leave out: other rooms, the sky?
local needAt, needAll, needSky = -1, true, true
local function needs(eye, ang, fov)
	if needAt ~= FrameNumber() then
		needAt = FrameNumber()
		local a = math.tan(math.rad(fov or 90) / 2)
		local asp = ScrW() / max(ScrH(), 1)
		needAll, needSky = MB.Open.Needs(eye, ang:Forward(), min(math.atan(a * sqrt(1 + 1 / (asp * asp))) * 1.08, 1.5))
	end
	return needAll, needSky
end
hook.Add("RenderScene", "mb_rooms", function(eye, ang, fov)
	if peek or not MB.Pic.on then return end
	local want = false
	if MB.Pic.gone > 0 then want = needs(eye, ang, fov) end
	if want then MB.Open.Stats.all = MB.Open.Stats.all + 1 end
	MB.Pic.SeeAll(want)
end)
hook.Add("Think", "mb_relight", function()
	if job or MB.Cutting() then return end
	local u = table.remove(relit)
	if not u or not MB.World then return end
	for _, b in ipairs(u.list) do
		b.flat = nil
		local v = b.looks
		if v then
			v.kept, v.inner = {}, nil
			for _, e in ipairs(v.holes) do e.fresh, e.anew, e.outs = true, true, nil for _, it in ipairs(e.bits or {}) do it.out = nil end end
		end
	end
	local leaks, rods = MB.Leaks, MB.Rods
	MB.Leaks = {}
	build(MB.World, u)
	if #relit == 0 then MB.RedoSpill() MB.RedoCracks() end
	MB.Leaks, MB.Rods = leaks, rods -- the pipes were broken before
end)

---- Drawing ----

-- The rest of the map is prepared a little at a time, so it is there when you need it.
hook.Add("Think", "mb_build", function()
	local W = MB.World
	if not W or not W.cats or #waiting == 0 or job or MB.Cutting() then return end
	local t = SysTime()
	local slice = 0.0025
	while #waiting > 0 and SysTime() - t < slice do
		local u = table.remove(waiting)
		-- with the DLL the engine shows the rooms itself; our copy is only needed behind holes in terrain
		if not u.draws and not u.wip and (not MB.Pic.on or u.isSky or W.terrain) then
			if u.r > 350 then MB.BuildSoon(u) return end
			build(W, u)
		end
	end
end)
local turn = 0
timer.Create("mb_settle", 0.2, 0, function()
	if not MB.World or #hurtUnits == 0 or job or MB.Cutting() then return end
	for _ = 1, min(#hurtUnits, 20) do
		turn = turn % #hurtUnits + 1
		local u = hurtUnits[turn]
		if u.parts and settle(MB.World, u, true) then
			MB.Later(function() settle(MB.World, u) end)
			return
		end
	end
end)
function MB.Peeking() return peek end
function MB.Settle(W) for _, u in ipairs(hurtUnits) do while settle(W, u) do end end end
function MB.Waiting() return #waiting, #units end
function MB.HurtUnits() return hurtUnits end

-- The finished sky, 3D skyline included, copied before the engine paints the map over it.
local skyCopy = GetRenderTargetEx("mb_sky_" .. ScrW() .. "x" .. ScrH(), ScrW(), ScrH(), RT_SIZE_FULL_FRAME_BUFFER, MATERIAL_RT_DEPTH_NONE, 0, 0, IMAGE_FORMAT_DEFAULT)
local skyMat = CreateMaterial("mb_skycopy", "UnlitGeneric", { ["$basetexture"] = skyCopy:GetName(), ["$ignorez"] = 1, ["$vertexcolor"] = 1 })
local skyFrame, skyEye = -1, Vector()
local function keepSky()
	if #hurtUnits == 0 and not MB.cvDebug:GetBool() then return end
	if render.GetRenderTarget() then return end
	render.CopyRenderTargetToTexture(skyCopy)
	skyFrame = FrameNumber()
end
hook.Add("PostDraw2DSkyBox", "mb_sky", keepSky) -- maps without a 3D skyline only get here
hook.Add("PostDrawSkyBox", "mb_sky", keepSky)

--[[ The engine leaves the sky out, and so black, when the eye is somewhere it thinks has no view of it: inside of what
     used to be a wall, or in a closed room that now has a hole. Then the sky is painted from the nearest open spot first.
     Nothing but sky is drawn for it: everything farther than a few steps is cut off. ]]
local seesSky = util.IsSkyboxVisibleFromPoint or function(p) return not MB.LeafSolid(MB.World, p.x, p.y, p.z) end
local skyAng, skyFrom, skyFov, skyTill = nil, nil, nil, 0
local function openSpot(eye)
	local best, bd = nil, math.huge
	if lastOpen then best, bd = lastOpen, lastOpen:DistToSqr(eye) end
	if bd < 300 * 300 then return best end
	for i = #MB.Cuts, max(#MB.Cuts - 400, 1), -1 do
		local c = MB.Cuts[i]
		if c.open == nil then
			c.open = false
			for _, d in ipairs({ -30, c.depth + 30, -120, c.depth + 120 }) do
				local p = Vector(c.x + c.dx * d, c.y + c.dy * d, c.z + c.dz * d)
				if not MB.LeafSolid(MB.World, p.x, p.y, p.z) and seesSky(p) then c.open = p break end
			end
		end
		if c.open then
			local d = c.open:DistToSqr(eye)
			if d < bd then best, bd = c.open, d end
		end
	end
	return bd < 6000 * 6000 and best or nil
end
hook.Add("RenderScene", "mb_sky", function(eye, ang, fov)
	local W = MB.World
	if peek or #hurtUnits == 0 or not W or not W.cats then return end
	if not MB.LeafSolid(W, eye.x, eye.y, eye.z) and seesSky(eye) then lastOpen = Vector(eye.x, eye.y, eye.z) return end
	local _, sky = needs(eye, ang, fov)
	if not sky then return end -- no way out to the open in view
	local from = openSpot(eye)
	if not from then return end
	if ang == skyAng and from == skyFrom and fov == skyFov and skyFrame == FrameNumber() - 1 and RealTime() < skyTill then skyFrame = FrameNumber() return end
	skyAng, skyFrom, skyFov, skyTill = Angle(ang.p, ang.y, ang.r), Vector(from.x, from.y, from.z), fov, RealTime() + 0.25
	MB.Open.Stats.sky = MB.Open.Stats.sky + 1
	local all = MB.Pic.on and MB.Pic.Seeing()
	if all then MB.Pic.SeeAll(false) end
	peek = true
	local ok, err = pcall(render.RenderView, { origin = from, angles = ang, x = 0, y = 0, w = ScrW(), h = ScrH(), zfar = 300,
		drawhud = false, drawviewmodel = false, drawmonitors = false, dopostprocess = false, bloomtone = false })
	peek = false
	if all then MB.Pic.SeeAll(true) end
	if not ok then ErrorNoHalt("[Procedural Damage] sky: " .. tostring(err) .. "\n") hook.Remove("RenderScene", "mb_sky") end
end)

local skyMats, skyName
local sides = { { "rt", 0 }, { "bk", 90 }, { "lf", 180 }, { "ft", 270 } }
local function drawSky(eye)
	local name = GetConVar("sv_skyname"):GetString()
	if name ~= skyName then
		skyName, skyMats = name, {}
		for _, s in ipairs({ "rt", "lf", "bk", "ft", "up", "dn" }) do skyMats[s] = Material("skybox/" .. name .. s) end
	end
	local S = 100
	local function quad(m, a, b, c, d)
		if m:IsError() then return end
		render.SetMaterial(m)
		mesh.Begin(MATERIAL_QUADS, 1)
		for i, p in ipairs({ a, b, c, d }) do
			mesh.Position(eye + p * S)
			mesh.TexCoord(0, (i == 2 or i == 3) and 0.998 or 0.002, i >= 3 and 0.998 or 0.002)
			mesh.Color(255, 255, 255, 255)
			mesh.AdvanceVertex()
		end
		mesh.End()
	end
	render.OverrideDepthEnable(true, false)
	if name == "painted" and IsValid(g_SkyPaint) then -- a sky of colours instead of pictures
		local top, low, fade = g_SkyPaint:GetTopColor(), g_SkyPaint:GetBottomColor(), max(g_SkyPaint:GetFadeBias(), 0.01)
		render.SetColorMaterialIgnoreZ()
		render.CullMode(MATERIAL_CULLMODE_CW)
		for pass = 1, 2 do
			mesh.Begin(MATERIAL_QUADS, 16 * 9)
			for i = 0, 15 do
				for j = -1, 7 do
					for _, q in ipairs({ { i, j }, { i + 1, j }, { i + 1, j + 1 }, { i, j + 1 } }) do
						local up, a = max(q[2], -8) / 8 * math.pi / 2, q[1] / 16 * math.pi * 2
						if q[2] < 0 then up = -math.pi / 2 end
						local k = min(max(math.sin(up), 0) ^ 0.5 / fade, 1)
						mesh.Position(eye + Vector(math.cos(a) * math.cos(up), math.sin(a) * math.cos(up), math.sin(up)) * S)
						mesh.Color(min((low.x + (top.x - low.x) * k) * 255, 255), min((low.y + (top.y - low.y) * k) * 255, 255), min((low.z + (top.z - low.z) * k) * 255, 255), 255)
						mesh.AdvanceVertex()
					end
				end
			end
			mesh.End()
			render.CullMode(MATERIAL_CULLMODE_CCW)
		end
		render.OverrideDepthEnable(false, false)
		return
	end
	render.CullMode(MATERIAL_CULLMODE_CW)
	for pass = 1, 2 do
		quad(skyMats.rt, Vector(1, 1, 1), Vector(1, -1, 1), Vector(1, -1, -1), Vector(1, 1, -1))
		quad(skyMats.lf, Vector(-1, -1, 1), Vector(-1, 1, 1), Vector(-1, 1, -1), Vector(-1, -1, -1))
		quad(skyMats.bk, Vector(-1, 1, 1), Vector(1, 1, 1), Vector(1, 1, -1), Vector(-1, 1, -1))
		quad(skyMats.ft, Vector(1, -1, 1), Vector(-1, -1, 1), Vector(-1, -1, -1), Vector(1, -1, -1))
		quad(skyMats.up, Vector(1, 1, 1), Vector(-1, 1, 1), Vector(-1, -1, 1), Vector(1, -1, 1))
		render.CullMode(MATERIAL_CULLMODE_CCW)
	end
	render.OverrideDepthEnable(false, false)
end

local function paintSky(eye) -- wherever the stencil allows
	if skyFrame == FrameNumber() and not render.GetRenderTarget() then
		skyMat:SetTexture("$basetexture", skyCopy)
		render.SetMaterial(skyMat)
		render.OverrideDepthEnable(true, false)
		render.DrawScreenQuad()
		render.OverrideDepthEnable(false, false)
	else drawSky(eye) end
end

local function scaled(eye, k) -- same place on screen, a hair nearer or farther
	local m = Matrix()
	m:SetTranslation(eye * (1 - k))
	m:SetScale(Vector(k, k, k))
	return m
end
MB.Scaled = scaled

local lastMat
local function drawUnit(u, blend)
	local d = u.draws
	if not d then return end
	for i = 1, #d do
		local m = d[i][2]
		if (m.blend or false) == blend then
			if m == lastMat or MB.Pic.Use(m) then lastMat = m d[i][1]:Draw() end
		end
	end
end

local seen, holes = {}, {}
local ghosts = {}

-- things standing behind a wall that the engine left out because it believes in the wall
local function drawBehind(eye, visible)
	local W = MB.World
	local n = 0
	render.SetColorModulation(1, 1, 1)
	for _, e in ents.Iterator() do
		if n > 90 then break end
		local p = e:GetPos()
		if not e:IsDormant() and not e:GetNoDraw() and p:DistToSqr(eye) < 3000 * 3000 and e:GetModel() and e:EntIndex() > 0 and e ~= LocalPlayer() and visible(e:WorldSpaceCenter(), e:BoundingRadius()) then
			local c = e:GetClass()
			if (e:IsPlayer() and e:Alive()) or e:IsNPC() or e:IsNextBot() or c:find("^prop_") or c:find("^mb_ent") or c == "mb_chunk" or c == "mb_prop" or e:IsRagdoll() then
				if not IsValid(e:GetParent()) and e:GetModel():sub(1, 1) ~= "*" then
					if c == "mb_chunk" then -- comes later, see MB.DrawChunks
					elseif e.RenderOverride then e:RenderOverride() else e:DrawModel() end
					n = n + 1
					local w = (e:IsPlayer() or e:IsNPC()) and e:GetActiveWeapon()
					if IsValid(w) then w:DrawModel() end
				end
			end
		end
	end
	n = 0
	for i, p in ipairs(W.props) do
		if p.model and p.pos:DistToSqr(eye) < 2500 * 2500 and visible(p.pos, 120) and n < 80 then
			if p.ent == nil then
				local m = ClientsideModel(p.model, RENDERGROUP_OTHER)
				if IsValid(m) then
					m:SetPos(p.pos) m:SetAngles(p.ang) m:SetSkin(p.skin) m:SetNoDraw(true)
					p.ent = m
					ghosts[#ghosts + 1] = p
				else p.ent = false end
			end
			if IsValid(p.ent) then p.ent:DrawModel() n = n + 1 end
		end
	end
	if #ghosts > 300 then for _, p in ipairs(ghosts) do if IsValid(p.ent) then p.ent:Remove() end p.ent = nil end ghosts = {} end
end

--[[ Water. The engine has already painted it when we get to wipe the pixels of what is gone, so without this a hole that looks
     out over a lake would show its bare bottom. First a coat in the colour of the water, then the map's own water on top. ]]
local cvWater = CreateClientConVar("mb_water", "1", true, false, "Water behind holes: 1 like the map's, 0 plain", 0, 1)
local lakes, lakesOf
local function findWater(W)
	lakes, lakesOf = {}, W
	local at = {}
	for _, f in ipairs(W.water or {}) do
		local tex, p = f.ti.tex, f.pts
		local m = texOf(tex.name)
		if #p > 2 and not m:IsError() and m:GetShader():lower():find("^water") then
			local x, y, z = 0, 0, 0
			for _, q in ipairs(p) do x, y, z = x + q[1] / #p, y + q[2] / #p, z + q[3] / #p end
			local k = tex.id .. ":" .. floor(x / 1024) .. "," .. floor(y / 1024) .. "," .. floor(z / 256)
			local l = at[k]
			if not l then
				local c = m:GetVector("$fogcolor")
				l = { m = m, c = c and c.x + c.y + c.z > 0.01 and Color(min(c.x, 1) * 255, min(c.y, 1) * 255, min(c.z, 1) * 255) or Color(18, 58, 66), T = {},
					mn = { math.huge, math.huge, math.huge }, mx = { -math.huge, -math.huge, -math.huge } }
				at[k] = l
				lakes[#lakes + 1] = l
			end
			local a, b, c = p[1], p[2], p[3]
			local n
			for i = 3, #p do -- the first corners may lie in line
				c = p[i]
				n = Vector(c[1] - a[1], c[2] - a[2], c[3] - a[3]):Cross(Vector(b[1] - a[1], b[2] - a[2], b[3] - a[3]))
				if n:Length() > 1 then break end
				b = c
			end
			n = n:GetNormalized() -- corners run clockwise seen from the front
			local v = f.ti.v
			local s = Vector(v[1], v[2], v[3]):GetNormalized()
			local t = Vector(v[5], v[6], v[7]):GetNormalized()
			local function vert(q)
				for i = 1, 3 do l.mn[i], l.mx[i] = min(l.mn[i], q[i]), max(l.mx[i], q[i]) end
				return { pos = Vector(q[1], q[2], q[3]), normal = n, tangent = s, binormal = t, userdata = { s.x, s.y, s.z, 1 }, color = l.c,
					u = (q[1] * v[1] + q[2] * v[2] + q[3] * v[3] + v[4]) / tex.w, v = (q[1] * v[5] + q[2] * v[6] + q[3] * v[7] + v[8]) / tex.h }
			end
			for i = 2, #p - 1 do local T, j = l.T, #l.T T[j + 1], T[j + 2], T[j + 3] = vert(p[1]), vert(p[i]), vert(p[i + 1]) end
		end
	end
	for _, l in ipairs(lakes) do
		l.x, l.y, l.z = (l.mn[1] + l.mx[1]) / 2, (l.mn[2] + l.mx[2]) / 2, (l.mn[3] + l.mx[3]) / 2
		l.r = sqrt((l.mx[1] - l.mn[1]) ^ 2 + (l.mx[2] - l.mn[2]) ^ 2 + (l.mx[3] - l.mn[3]) ^ 2) / 2
	end
end
local function drawWater(eye, visible)
	local W = MB.World
	if lakesOf ~= W then
		for _, l in ipairs(lakes or {}) do drop(l.coat) drop(l.top) end
		findWater(W)
	end
	local fancy = cvWater:GetBool()
	for i = 1, #lakes do
		local l = lakes[i]
		if visible(l.x, l.y, l.z, l.r) then
			if not l.coat then l.coat, l.top, l.T = toMesh(l.T, white), toMesh(l.T, l.m), nil end
			render.OverrideDepthEnable(true, true)
			render.SetMaterial(white)
			for _, m in ipairs(l.coat) do m:Draw() end
			render.OverrideDepthEnable(false, false)
			if fancy then
				cam.PushModelMatrix(scaled(eye, 0.9998))
				render.SetMaterial(l.m)
				for _, m in ipairs(l.top) do m:Draw() end
				cam.PopModelMatrix()
			end
		end
	end
end

local cvShine = CreateClientConVar("mb_shine", "1", true, false, "Reflections on what is seen through holes", 0, 1)
local function shine(eye, list, k)
	if not cvShine:GetBool() then return end
	cam.PushModelMatrix(scaled(eye, k))
	local last
	for i = 1, #list do
		local u = list[i]
		if u.draws and (u.x - eye.x) ^ 2 + (u.y - eye.y) ^ 2 + (u.z - eye.z) ^ 2 < (1800 + u.r) ^ 2 then
			for _, d in ipairs(u.draws) do
				local m = d[2].shine
				if m and d[3] then
					if m ~= last then render.SetMaterial(m) last = m end
					d[3]:Draw()
				end
			end
		end
	end
	cam.PopModelMatrix()
end

-- The engine's sky hides nothing that lies behind it. Ours has to: otherwise earth and the backs of blocks beyond the edge of the
-- map would stand in the sky.
local function skyWall(eye, inView)
	local W = MB.World
	render.SetMaterial(white)
	render.OverrideColorWriteEnable(true, false)
	render.OverrideDepthEnable(true, true)
	for i = 1, #skyUnits do
		local u = skyUnits[i]
		if inView(u.x, u.y, u.z, u.r) then
			if not u.draws and not u.wip then build(W, u) end
			for _, m in ipairs(u.sky or {}) do m:Draw() end
		end
	end
	render.OverrideDepthEnable(false, false)
	render.OverrideColorWriteEnable(false, false)
end

local inside = false
local function draw(eye, fwd, fov)
	local W = MB.World
	local full = MB.cvDebug:GetBool()
	-- holes in front of the camera
	local cosv, sinv = math.cos(fov), math.sin(fov)
	local function inView(x, y, z, r)
		local dx, dy, dz = x - eye.x, y - eye.y, z - eye.z
		local along = dx * fwd.x + dy * fwd.y + dz * fwd.z
		local d2 = dx * dx + dy * dy + dz * dz
		if d2 < r * r then return true end
		local side = sqrt(max(d2 - along * along, 0))
		return side * cosv - along * sinv < r
	end
	local real = MB.Pic.on and not full
	if real then
		if #hurtUnits > 0 then skyWall(eye, inView) end
		MB.Pic.Draw(eye, hurtUnits, inView)
	end
	for i = #holes, 1, -1 do holes[i] = nil end
	for i = 1, #hurtUnits do
		local u = hurtUnits[i]
		if u.mask and (not real or u.list[1].disp) and inView(u.x, u.y, u.z, u.r) then
			holes[#holes + 1] = u
		end
	end
	local aside = render.GetRenderTarget() ~= nil -- the mirror picture of water, a camera screen: seen from odd places
	inside = not aside and not real and MB.GoneAt(eye.x, eye.y, eye.z, 4) ~= nil
	local blind = not full and not aside and (needAt ~= FrameNumber() or needSky) and (MB.LeafSolid(W, eye.x, eye.y, eye.z) or real and MB.Pic.gone > 0 and not seesSky(eye)) -- the engine paints no sky at all from here
	if #holes == 0 and not inside and not full and not blind then return end

	render.SetStencilWriteMask(255)
	render.SetStencilTestMask(255)
	if #holes > 0 or full then
		render.ClearStencil()
		render.SetStencilEnable(true)
		render.SetStencilReferenceValue(1)
		render.SetStencilCompareFunction(STENCIL_ALWAYS)
		render.SetStencilPassOperation(STENCIL_REPLACE)
		render.SetStencilFailOperation(STENCIL_KEEP)
		render.SetStencilZFailOperation(STENCIL_KEEP)
		if full then render.ClearStencilBufferRectangle(0, 0, ScrW(), ScrH(), 1) else
			render.OverrideColorWriteEnable(true, false)
			render.OverrideDepthEnable(true, false)
			render.SetMaterial(white)
			cam.PushModelMatrix(scaled(eye, 0.998))
			for _, u in ipairs(holes) do for _, m in ipairs(u.mask) do m:Draw() end end
			cam.PopModelMatrix()
			render.OverrideDepthEnable(false, false)
			render.OverrideColorWriteEnable(false, false)
		end

		render.SetStencilCompareFunction(STENCIL_EQUAL)
		render.SetStencilPassOperation(STENCIL_KEEP)
		render.ClearBuffersObeyStencil(9, 8, 7, 255, true)

		-- what can be seen through a hole lies inside the cone from the eye round it
		local cones = {}
		if not full then
			for _, c in ipairs(MB.Cuts) do
				if #cones > 40 then cones = nil break end
				local r = MB.CutReach(c)
				if inView(c.x, c.y, c.z, r) then
					local dx, dy, dz = c.x - eye.x, c.y - eye.y, c.z - eye.z
					local d = sqrt(dx * dx + dy * dy + dz * dz)
					if d < r * 1.03 then cones = nil break end
					local s = min(r / d, 1)
					cones[#cones + 1] = { dx / d, dy / d, dz / d, s, sqrt(1 - s * s), d - r }
				end
			end
		else cones = nil end
		local function through(x, y, z, r)
			if not inView(x, y, z, r) then return false end
			if not cones then return true end
			local dx, dy, dz = x - eye.x, y - eye.y, z - eye.z
			local d2 = dx * dx + dy * dy + dz * dz
			if d2 < r * r then return true end
			for i = 1, #cones do
				local c = cones[i]
				local along = dx * c[1] + dy * c[2] + dz * c[3]
				if along + r > c[6] and sqrt(max(d2 - along * along, 0)) * c[5] - along * c[4] < r then return true end
			end
			return false
		end
		for i = #seen, 1, -1 do seen[i] = nil end
		for k = 1, #cells do
			local c = cells[k]
			if through(c.x, c.y, c.z, c.r) then
				for i = 1, #c do
					local u = c[i]
					-- too small to see from here: left out
					if (u.x - eye.x) ^ 2 + (u.y - eye.y) ^ 2 + (u.z - eye.z) ^ 2 < (u.r * 400) ^ 2 and through(u.x, u.y, u.z, u.r) then
						if not u.draws and not u.wip then build(W, u) end
						if u.draws then seen[#seen + 1] = u end
					end
				end
			end
		end
		-- The backs of broken walls first: should two craters not quite close where they meet, there is wall behind the crack and never the void.
		lastMat = nil
		render.CullMode(MATERIAL_CULLMODE_CW)
		for i = 1, #seen do if seen[i].touched then drawUnit(seen[i], false) end end
		render.CullMode(MATERIAL_CULLMODE_CCW)
		lastMat = nil
		for i = 1, #seen do drawUnit(seen[i], false) end
		for i = 1, #seen do drawUnit(seen[i], true) end
		if not aside then shine(eye, seen, 0.9998) end

		-- light from flashlights and lamps
		cam.PushModelMatrix(scaled(eye, 0.9998))
		render.RenderFlashlights(function()
			if not MB.Lamps then MB.Lamps = true MB.Note("light: a flashlight shines on the holes") end
			for i = 1, #seen do
				local u = seen[i]
				if u.touched or (u.x - eye.x) ^ 2 + (u.y - eye.y) ^ 2 + (u.z - eye.z) ^ 2 < (900 + u.r) ^ 2 then
					for _, d in ipairs(u.draws) do if d[3] and MB.Pic.Use(d[2], d[2].flash) then d[3]:Draw() end end
				end
			end
		end)
		cam.PopModelMatrix()

		-- sky: where the map has sky surfaces, and nowhere else
		render.SetStencilPassOperation(STENCIL_INCRSAT)
		render.OverrideColorWriteEnable(true, false)
		render.SetMaterial(white)
		for i = 1, #seen do local s = seen[i].sky if s then for _, m in ipairs(s) do m:Draw() end end end
		render.OverrideColorWriteEnable(false, false)
		render.SetStencilPassOperation(STENCIL_KEEP)
		render.SetStencilCompareFunction(STENCIL_LESSEQUAL)
		render.SetStencilReferenceValue(2)
		paintSky(eye)
		render.SetStencilReferenceValue(1)
		render.SetStencilCompareFunction(STENCIL_EQUAL)

		drawBehind(eye, function(p, r) return through(p.x, p.y, p.z, r) end)
		if not aside then drawWater(eye, through) end
		render.SetStencilEnable(false)
	end

	-- The sides of the hole you are standing in: the engine has nothing there, not even a wall
	if inside then
		cam.PushModelMatrix(scaled(eye, 1.0008))
		local function near(flash)
			for i = 1, #hurtUnits do
				local u = hurtUnits[i]
				if inView(u.x, u.y, u.z, u.r) and (u.x - eye.x) ^ 2 + (u.y - eye.y) ^ 2 + (u.z - eye.z) ^ 2 < (1200 + u.r) ^ 2 then
					if flash then for _, d in ipairs(u.draws) do if d[3] and MB.Pic.Use(d[2], d[2].flash) then d[3]:Draw() end end
					else lastMat = nil drawUnit(u, false) drawUnit(u, true) end
				end
			end
		end
		near()
		cam.PopModelMatrix()
		cam.PushModelMatrix(scaled(eye, 1.0006))
		render.RenderFlashlights(function() near(true) end)
		cam.PopModelMatrix()
		local by = {}
		for i = 1, #hurtUnits do
			local u = hurtUnits[i]
			if inView(u.x, u.y, u.z, u.r) and (u.x - eye.x) ^ 2 + (u.y - eye.y) ^ 2 + (u.z - eye.z) ^ 2 < (1200 + u.r) ^ 2 then by[#by + 1] = u end
		end
		shine(eye, by, 1.0006)
	end

	-- Sky surfaces nothing stands in front of: mark them, then fill them in
	if blind then
		render.ClearStencil()
		render.SetStencilEnable(true)
		render.SetStencilReferenceValue(1)
		render.SetStencilCompareFunction(STENCIL_ALWAYS)
		render.SetStencilPassOperation(STENCIL_REPLACE)
		render.SetStencilFailOperation(STENCIL_KEEP)
		render.SetStencilZFailOperation(STENCIL_KEEP)
		render.OverrideColorWriteEnable(true, false)
		render.OverrideDepthEnable(true, false)
		render.SetMaterial(white)
		cam.PushModelMatrix(scaled(eye, 0.9995))
		for i = 1, #skyUnits do
			local u = skyUnits[i]
			if inView(u.x, u.y, u.z, u.r) then
				if not u.draws and not u.wip then build(W, u) end
				for _, m in ipairs(u.sky or {}) do m:Draw() end
			end
		end
		cam.PopModelMatrix()
		render.OverrideDepthEnable(false, false)
		render.OverrideColorWriteEnable(false, false)
		render.SetStencilCompareFunction(STENCIL_EQUAL)
		render.SetStencilPassOperation(STENCIL_KEEP)
		paintSky(eye)
		render.SetStencilEnable(false)
	end
end

hook.Add("PreDrawOpaqueRenderables", "mb_draw", function(depth, _, sky3d)
	if sky3d or peek then return end
	if depth then if MB.Pic.on and #hurtUnits > 0 then MB.Pic.DrawDepth(EyePos(), hurtUnits, white) end return end
	local W = MB.World
	if not W or not W.cats or (W.goneCount == 0 and not MB.cvDebug:GetBool()) then return end
	local v = render.GetViewSetup()
	local a = math.rad(v.fov or 90) / 2
	local asp = (v.width or ScrW()) / max(v.height or ScrH(), 1)
	local half = math.atan(math.tan(a) * sqrt(1 + 1 / (asp * asp))) -- corner to corner
	local t = SysTime()
	draw(EyePos(), EyeVector(), min(half * 1.05, 1.5))
	MB.DrawCracks(EyePos(), EyeVector())
	MB.DrawStress(EyePos(), EyeVector())
	MB.DrawSpill(EyePos(), EyeVector())
	MB.DrawTime = (MB.DrawTime or 0) * 0.95 + (SysTime() - t) * 0.05
end)

-- Broken glass: the engine is about to draw the whole pane, so block it where it's gone.
hook.Add("PreDrawTranslucentRenderables", "mb_glass", function(depth, _, sky3d)
	if depth or sky3d or peek or #hurtUnits == 0 then return end
	local eye = EyePos()
	local open
	for i = 1, #hurtUnits do
		local u = hurtUnits[i]
		if u.gmask then
			if not open then
				open = true
				render.SetMaterial(white)
				render.OverrideColorWriteEnable(true, false)
				render.OverrideDepthEnable(true, true)
				cam.PushModelMatrix(scaled(eye, 0.9995))
			end
			for _, m in ipairs(u.gmask) do m:Draw() end
		end
	end
	if open then
		cam.PopModelMatrix()
		render.OverrideDepthEnable(false, false)
		render.OverrideColorWriteEnable(false, false)
	end
end)
