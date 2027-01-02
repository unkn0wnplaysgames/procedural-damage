-- The light the map was compiled with, so what you see through a hole looks like the rest of the map.
local floor, min, max, abs, rshift, band = math.floor, math.min, math.max, math.abs, bit.rshift, bit.band
local GAMMA = 1 / 2.2

function MB.ReadLightLumps(W)
	local hdr = render.GetHDREnabled()
	local faces, light = W.lump(hdr and 58 or 7), W.lump(hdr and 53 or 8)
	if #faces == 0 or #light == 0 then faces, light = W.lump(hdr and 7 or 58), W.lump(hdr and 8 or 53) end
	W.light, W.faces, W.faceByIndex = light, {}, {}
	W.sun = nil
	for ent in W.lump(0):gmatch("{(.-)}") do
		if ent:find('"light_environment"', 1, true) then
			local function key(k) return ent:match('"' .. k .. '" "(.-)"') end
			local function four(s) local t = {} for n in (s or ""):gmatch("%-?[%d%.]+") do t[#t + 1] = tonumber(n) end return t[4] and t end
			local c = four(key("_light"))
			local h = hdr and four(key("_lightHDR"))
			if h and h[1] >= 0 then c = h end
			local ang = {} for n in (key("angles") or ""):gmatch("%-?[%d%.]+") do ang[#ang + 1] = tonumber(n) end
			local pitch, yaw = tonumber(key("pitch") or "") or -(ang[1] or 90), math.rad(ang[2] or 0)
			pitch = math.rad(-abs(pitch))
			if c and pitch < -0.03 then
				local k = c[4] / 255 * (hdr and tonumber(key("_lightscaleHDR") or "") or 1)
				local s = { -math.cos(pitch) * math.cos(yaw), -math.cos(pitch) * math.sin(yaw), -math.sin(pitch) }
				for i = 1, 3 do s[3 + i] = (max(c[i], 0) / 255) ^ 2.2 * k end
				if s[4] + s[5] + s[6] > 0.02 then W.sun = s end
			end
			break
		end
	end
	-- lamps that start switched off
	local off = {}
	for ent in W.lump(0):gmatch("{(.-)}") do
		local st = tonumber(ent:match('"style" "(%d+)"') or "")
		if st and st >= 32 and (tonumber(ent:match('"spawnflags" "(%d+)"') or "0") or 0) % 2 == 1 then off[st] = true end
	end
	MB.Breathe()
	local all = {}
	for i = 0, #faces / 56 - 1 do
		local o = i * 56
		local ti = W.texinfo[MB.i16(faces, o + 10)]
		local f = { ti = ti, ofs = MB.i32(faces, o + 20), s0 = MB.i32(faces, o + 28), t0 = MB.i32(faces, o + 32), w = MB.i32(faces, o + 36), h = MB.i32(faces, o + 40) }
		if f.ofs >= 0 and #light > 0 and ti then
			local st = {}
			for k = 0, 3 do local v = faces:byte(o + 17 + k) if v == 255 then break end st[#st + 1] = v end
			f.styles = st
			all[#all + 1] = f
			W.faceByIndex[i] = f
			if MB.i16(faces, o + 12) < 0 then
				local k = rshift(MB.u16(faces, o), 1)
				local t = W.faces[k]
				if t then t[#t + 1] = f else W.faces[k] = { f } end
			end
		end
		if i % 100 == 0 then MB.Breathe() end
	end
	--[[ A face can have several layers of light (often the sun is one of its own); they add up.
	     Bumpy surfaces store four pictures per layer instead of one, which shows in the room the face takes up. ]]
	table.sort(all, function(a, b) return a.ofs < b.ofs end)
	MB.Breathe()
	for i, f in ipairs(all) do
		local size, k = (f.w + 1) * (f.h + 1) * 4, i + 1
		while all[k] and all[k].ofs == f.ofs do k = k + 1 end
		local room = (all[k] and all[k].ofs or #light) - f.ofs
		local step = room >= size * 4 * #f.styles and #f.styles > 0 and size * 4 or size
		f.more = {}
		for n, st in ipairs(f.styles) do
			if f.ofs + step * (n - 1) + size <= #light then f.more[#f.more + 1] = f.ofs + step * (n - 1) f.style = f.style or {} f.style[#f.more] = st end
		end
		f.styles = nil
		if i % 200 == 0 then MB.Breathe() end
	end

	W.lamp = {} -- style -> how bright it is now, where that isn't 1
	for st in pairs(off) do W.lamp[st] = 0 end
	for st, k in pairs(MB.Lamps or {}) do W.lamp[st] = k end

	-- furniture the map is built from, to show it behind walls the engine thinks are closed
	W.props = {}
	local gl = W.lump(35)
	if #gl > 4 then
		for i = 0, MB.i32(gl, 0) - 1 do
			local o = 4 + i * 16
			if gl:sub(o + 1, o + 4) == "prps" then
				local f = file.Open("maps/" .. game.GetMap() .. ".bsp", "rb", "GAME")
				local ok, err = pcall(function()
					f:Seek(MB.i32(gl, o + 8))
					local s = MB.LumpDecompress(f:Read(MB.i32(gl, o + 12)) or "")
					local n = MB.i32(s, 0)
					local names = {}
					for k = 0, n - 1 do names[k] = s:sub(5 + k * 128, 4 + k * 128 + 128):match("^[^%z]+") end
					local p = 4 + n * 128
					p = p + 4 + MB.i32(s, p) * 2
					local count = MB.i32(s, p)
					p = p + 4
					local size = floor((#s - p) / max(count, 1))
					for k = 0, count - 1 do
						local q = p + k * size
						W.props[#W.props + 1] = { pos = Vector(MB.f32(s, q), MB.f32(s, q + 4), MB.f32(s, q + 8)), ang = Angle(MB.f32(s, q + 12), MB.f32(s, q + 16), MB.f32(s, q + 20)),
							model = names[MB.u16(s, q + 24)], skin = MB.i32(s, q + 32) }
					end
				end)
				f:Close()
				if not ok then W.props = {} end
			end
		end
	end
end

local function luxel(light, o, scale)
	local r, g, b, e = light:byte(o + 1, o + 4)
	if not e then return 0, 0, 0 end
	if e >= 128 then e = e - 256 end
	local k = 2 ^ e / 255
	return r * k, g * k, b * k
end

local function sample(W, f, s, t)
	local w, h = f.w, f.h
	s, t = max(min(s, w), 0), max(min(t, h), 0)
	local s0, t0 = min(floor(s), max(w - 1, 0)), min(floor(t), max(h - 1, 0))
	local fs, ft = s - s0, t - t0
	local s1, t1 = min(s0 + 1, w), min(t0 + 1, h)
	local L, row = W.light, w + 1
	local a, b, c, d = (1 - fs) * (1 - ft), fs * (1 - ft), (1 - fs) * ft, fs * ft
	local R, G, B = 0, 0, 0
	local lamp, styles = W.lamp, f.style
	for n, o in ipairs(f.more) do
	local on = lamp[styles[n]] or 1
	if on > 0 then
	local r0, g0, b0 = luxel(L, o + (t0 * row + s0) * 4)
	local r1, g1, b1 = luxel(L, o + (t0 * row + s1) * 4)
	local r2, g2, b2 = luxel(L, o + (t1 * row + s0) * 4)
	local r3, g3, b3 = luxel(L, o + (t1 * row + s1) * 4)
	R, G, B = R + (r0 * a + r1 * b + r2 * c + r3 * d) * on, G + (g0 * a + g1 * b + g2 * c + g3 * d) * on, B + (b0 * a + b1 * b + b2 * c + b3 * d) * on
	end
	end
	return R, G, B
end

-- Linear light on a map surface at a point, or nil if the engine never lit it.
function MB.LightOn(W, side, x, y, z, u, v)
	if side.face then
		local f = W.faceByIndex[side.face]
		if f and u then return sample(W, f, u * f.w, v * f.h) end
		return
	end
	local list = W.faces[rshift(side.plane, 1)]
	if not list then return end
	local was = side.last -- neighbours nearly always lie on the same face
	if was then
		local q = was.ti.v
		local s = x * q[9] + y * q[10] + z * q[11] + q[12] - was.s0
		local t = x * q[13] + y * q[14] + z * q[15] + q[16] - was.t0
		if s >= 0 and t >= 0 and s <= was.w and t <= was.h then return sample(W, was, s, t) end
	end
	local best, bd, bs, bt = nil, 1.6, 0, 0
	for i = 1, #list do
		local f = list[i]
		local q = f.ti.v
		local s = x * q[9] + y * q[10] + z * q[11] + q[12] - f.s0
		local t = x * q[13] + y * q[14] + z * q[15] + q[16] - f.t0
		local d = max(-s, s - f.w, -t, t - f.h, 0) + (f.ti == side.ti and 0 or 0.4)
		if d < bd then best, bd, bs, bt = f, d, s, t if d == 0 then side.last = f break end end
	end
	if best then return sample(W, best, bs, bt) end
end

--[[ Something stood here when the light was baked, so this strip of floor or wall never got any. It gets what its
     neighbours have: right next to one exactly the same, in between a smooth change from one to the other. ]]
function MB.LightNear(W, side, x, y, z)
	local list = not side.face and W.faces[rshift(side.plane, 1)]
	if not list then return end
	local R, G, B, all = 0, 0, 0, 0
	for i = 1, #list do
		local f = list[i]
		local q = f.ti.v
		local s = x * q[9] + y * q[10] + z * q[11] + q[12] - f.s0
		if s > -14 and s < f.w + 14 then
			local t = x * q[13] + y * q[14] + z * q[15] + q[16] - f.t0
			if t > -14 and t < f.h + 14 then
				local a, b = max(-s, s - f.w, 0), max(-t, t - f.h, 0)
				local d = a * a + b * b
				if d < 196 then
					local w = (1 - d / 196) ^ 2 / (d + 0.02)
					local r, g, bl = sample(W, f, s, t)
					R, G, B, all = R + r * w, G + g * w, B + bl * w, all + w
				end
			end
		end
	end
	if all > 0 then return R / all, G / all, B / all end
end

local function gamma(c) return c <= 0 and 0 or c ^ GAMMA end
MB.Gamma = gamma

--[[ Surfaces that were never meant to be seen have no light in the map. What they'd really get now that they lie open:
     the light in the air before them, and the sun if nothing is left in its way. Linear, or nil. ]]
local skies, skyCount, skyAt = {}, 0, 0
local ray = { start = Vector(), endpos = Vector(), mask = MASK_SOLID_BRUSHONLY }
-- { r, g, b, 1 if the sun gets there }
function MB.OpenSample(W, x, y, z, nx, ny, nz)
	if skyAt ~= #MB.Cuts or skyCount > 6000 then skies, skyCount, skyAt = {}, 0, #MB.Cuts end
	-- one number for the place and the way it faces (this is asked for every corner: text would take longer than all the rest)
	local k = (((floor(x / 8) + 8192) * 16384 + floor(y / 8) + 8192) * 16384 + floor(z / 8) + 8192) * 27 + (floor(nx + 0.5) + 1) * 9 + (floor(ny + 0.5) + 1) * 3 + floor(nz + 0.5) + 1
	local t = skies[k]
	if t == nil then
		t = { 0, 0, 0, 0 }
		for _, d in ipairs({ 6, 24 }) do
			local p = Vector(x + nx * d, y + ny * d, z + nz * d)
			if MB.SolidAt(p.x, p.y, p.z) then break end
			if not MB.LeafSolid(W, p.x, p.y, p.z) then
				local c = render.GetLightColor(p)
				if c.x + c.y + c.z > t[1] + t[2] + t[3] then t[1], t[2], t[3] = c.x, c.y, c.z end
			end
		end
		local s = W.sun
		if s and nx * s[1] + ny * s[2] + nz * s[3] > 0.02 then
			ray.start = Vector(x + nx * 0.8, y + ny * 0.8, z + nz * 0.8)
			if not MB.SolidAt(ray.start.x, ray.start.y, ray.start.z) then
				ray.endpos = ray.start + Vector(s[1], s[2], s[3]) * 20000
				local tr = util.TraceLine(ray)
				if tr.HitSky then t[4] = 1 end
			end
		end
		skies[k], skyCount = t, skyCount + 1
	end
	return t
end
function MB.OpenLight(W, x, y, z, nx, ny, nz)
	local t = MB.OpenSample(W, x, y, z, nx, ny, nz)
	local s, on = W.sun, 0
	if t[4] > 0 then on = max(nx * s[1] + ny * s[2] + nz * s[3], 0) end
	if on > 0 then return t[1] + s[4] * on, t[2] + s[5] * on, t[3] + s[6] * on end
	return t[1], t[2], t[3]
end

-- Light for the inside of a hole: from the open air at both of its ends.
function MB.CutLight(cut)
	if cut.light then return cut.light end
	local pos, dir = Vector(cut.x, cut.y, cut.z), Vector(cut.dx, cut.dy, cut.dz)
	local function at(p)
		if MB.LeafSolid(MB.World, p.x, p.y, p.z) then return end
		local c = render.GetLightColor(p)
		if c.x + c.y + c.z > 0.001 then return { gamma(c.x), gamma(c.y), gamma(c.z) } end
	end
	-- best guess first: how bright were the surfaces at both ends?
	local function face(p, facing, reach)
		local W, best, bd = MB.World, nil, reach
		for _, br in ipairs(MB.BrushesIn(W, { p.x - 2, p.y - 2, p.z - 2 }, { p.x + 2, p.y + 2, p.z + 2 })) do
			for _, f in ipairs(br.base and not br.earthly and br.base or {}) do
				if f.s.draw and not f.s.tri then
					local n = f[1] * dir.x + f[2] * dir.y + f[3] * dir.z
					if n * facing > 0.6 then
						local far = abs(f[1] * p.x + f[2] * p.y + f[3] * p.z - f[4])
						if far < bd then
							local q = Vector(f[1], f[2], f[3]) * (f[4] - (f[1] * p.x + f[2] * p.y + f[3] * p.z)) + p
							local r, g, b = MB.LightOn(W, f.s, q.x, q.y, q.z)
							if r then best, bd = { gamma(r) * 0.92, gamma(g) * 0.92, gamma(b) * 0.92 }, far end
						end
					end
				end
			end
		end
		return best
	end
	local a, b = face(pos, -1, 6), face(pos + dir * cut.depth * 0.5, 1, cut.depth)
	for _, d in ipairs({ 8, 24, 50 }) do a = a or at(pos - dir * d) end
	for _, d in ipairs({ cut.depth + 6, cut.depth + 30 }) do b = b or at(pos + dir * d) end
	if not a then -- deep in the ground: what is left of the light of the hole before
		local bd = 1e9
		for _, c in ipairs(MB.Cuts) do
			if c.light and c ~= cut then
				local d = (c.x - cut.x) ^ 2 + (c.y - cut.y) ^ 2 + (c.z - cut.z) ^ 2
				if d < bd and d < 400 * 400 then bd = d a = { c.light.a[1] * 0.93, c.light.a[2] * 0.93, c.light.a[3] * 0.93 } end
			end
		end
	end
	a = a or b or { 0.35, 0.34, 0.33 }
	for k = 1, 3 do a[k] = max(a[k], 0.17) end
	cut.light = { a = a, b = b or { a[1] * 0.6, a[2] * 0.6, a[3] * 0.6 } }
	return cut.light
end

-- The server tells which of the map's switchable lights are on, and how bright.
net.Receive("mb_lamps", function()
	local t = {}
	for _ = 1, net.ReadUInt(6) do local st = net.ReadUInt(6) t[st] = net.ReadFloat() end
	MB.Lamps = t
	local W = MB.World
	if not W or not W.lamp then return end
	local new = false
	for st, k in pairs(t) do if abs((W.lamp[st] or 1) - k) > 0.03 then new = true W.lamp[st] = k end end
	if new then MB.Relight() MB.Lamp.Styles() end
end)
