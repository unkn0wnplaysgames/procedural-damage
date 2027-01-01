--[[ With the DLL: the picture. A surface of the map that a hole reaches is taken out of the engine's lists, so the engine shows
     what is behind it by itself: rooms, light, water, sky, shadows, reflections. What is left of that surface we draw,
     with the map's own material and the map's own light. ]]
local floor, abs, max, min, sqrt = math.floor, math.abs, math.max, math.min, math.sqrt
local cvWalls = CreateClientConVar("mb_dll_walls", "1", true, false, "With the DLL: let the engine draw what is behind holes", 0, 1)
local cvAll = CreateClientConVar("mb_dll_rooms", "1", true, false, "With the DLL: draw rooms the map thinks are out of sight", 0, 1)

local Pic = { on = false, gone = 0, left = {}, why = "not looked for yet" }
MB.Pic = Pic
local N, Shape

-- For the player's eyes: a DLL that is there but can't do its work must not go unnoticed.
function MB.Tell(what)
	timer.Simple(3, function() chat.AddText(Color(255, 170, 60), "[Procedural Damage] ", color_white, what) end)
end

-- The DLL is there but of no use: what the player can do about it. The addon works either way.
function MB.DllHint(why)
	if not MB.cvDll:GetBool() then return end
	local function has(side) return file.Exists("lua/bin/" .. side .. "_mapbreaker_win64.dll", "GAME") end
	local cl, sv = has("gmcl"), has("gmsv")
	if not cl and not sv then return end
	local still = " Everything still works without it."
	if jit.arch ~= "x64" then return "The DLL needs the 64-bit game, and this is the 32-bit one. In Steam: Garry's Mod > Properties > Betas > None, then start it normally." .. still end
	if not cl or not sv then return "Only one of the two DLL files is in garrysmod/lua/bin. It needs both gmcl_mapbreaker_win64.dll and gmsv_mapbreaker_win64.dll." .. still end
	if BRANCH and BRANCH ~= "unknown" and BRANCH ~= "public" and BRANCH ~= "main" then
		return "The DLL doesn't fit the \"" .. BRANCH .. "\" version of Garry's Mod. In Steam: Garry's Mod > Properties > Betas > None." .. still
	end
	if why and why:find("different version", 1, true) then return "Garry's Mod was updated and the DLL doesn't fit it yet. Look for a newer DLL on the GitHub page." .. still end
end
concommand.Add("mb_status", function()
	print("[Procedural Damage] You: version " .. MB.Version .. ", " .. tostring(jit.arch) .. ", game version " .. tostring(VERSIONSTR) .. " " .. tostring(BRANCH) .. "; map "
		.. (MB.Failed and "can't be read (" .. tostring(MB.Failed) .. ")" or MB.Ready and "ready" or "still being read") .. "; DLL: " .. tostring(MB.Pic.why or MB.DllWhy))
	local hint = MB.DllHint(MB.Pic.why)
	if hint then print("  " .. hint) end
	RunConsoleCommand("mb_status_server")
end)

---- The surfaces the map was compiled into ----

function MB.ReadFaces(W, faces, first, number)
	local edges, se, verts = W.lump(12), W.lump(13), W.lump(3)
	W.cut, W.cutPlane = {}, {}
	for i = first, min(first + number, #faces / 56) - 1 do
		local o = i * 56
		local ti = W.texinfo[MB.i16(faces, o + 10)]
		if ti and MB.i16(faces, o + 12) < 0 and bit.band(ti.flags, 0x2 + 0x4 + 0x8 + 0x80) == 0 then
			local pts, start, count = {}, MB.i32(faces, o + 4), MB.i16(faces, o + 8)
			for k = 0, count - 1 do
				local e = MB.i32(se, (start + k) * 4)
				local v = e >= 0 and MB.u16(edges, e * 4) or MB.u16(edges, -e * 4 + 2)
				pts[count - k] = { MB.f32(verts, v * 12), MB.f32(verts, v * 12 + 4), MB.f32(verts, v * 12 + 8) }
			end
			local x, y, z = 0, 0, 0
			local a = pts[1]
			for k = 2, #pts - 1 do
				local b, c = pts[k], pts[k + 1]
				local ux, uy, uz, vx, vy, vz = b[1] - a[1], b[2] - a[2], b[3] - a[3], c[1] - a[1], c[2] - a[2], c[3] - a[3]
				x, y, z = x + uy * vz - uz * vy, y + uz * vx - ux * vz, z + ux * vy - uy * vx
			end
			local l = sqrt(x * x + y * y + z * z)
			if l > 0.01 then
				x, y, z = x / l, y / l, z / l
				local D = { i = i, ti = ti, pts = pts, n = { x, y, z }, d = x * a[1] + y * a[2] + z * a[3], area = l / 2 }
				local mn, mx = { a[1], a[2], a[3] }, { a[1], a[2], a[3] }
				for _, p in ipairs(pts) do for k = 1, 3 do mn[k], mx[k] = min(mn[k], p[k]), max(mx[k], p[k]) end end
				D.mn, D.mx = mn, mx
				for i, key in ipairs({ floor(D.d / 2), "p" .. bit.rshift(MB.u16(faces, o), 1) }) do
					local set = i == 1 and W.cut or W.cutPlane
					local t = set[key]
					if t then t[#t + 1] = D else set[key] = { D } end
				end
			end
		end
		if i % 60 == 0 then MB.Breathe() end
	end
end

local function touching(a, b, m)
	local p, q, r, s = a.mn, a.mx, b.mn, b.mx
	return p[1] <= s[1] + m and q[1] >= r[1] - m and p[2] <= s[2] + m and q[2] >= r[2] - m and p[3] <= s[3] + m and q[3] >= r[3] - m
end
local function box(pts)
	local mn, mx = { math.huge, math.huge, math.huge }, { -math.huge, -math.huge, -math.huge }
	for _, p in ipairs(pts) do for k = 1, 3 do mn[k], mx[k] = min(mn[k], p[k]), max(mx[k], p[k]) end end
	return { mn = mn, mx = mx }
end
-- The planes through the edges of a flat polygon, facing outwards.
local function rims(o)
	if o.rims then return o.rims end
	local pts, n, out = o.pts, o.n or o, {}
	local cx, cy, cz = 0, 0, 0
	for _, p in ipairs(pts) do cx, cy, cz = cx + p[1] / #pts, cy + p[2] / #pts, cz + p[3] / #pts end
	for i = 1, #pts do
		local a, b = pts[i], pts[i % #pts + 1]
		local ex, ey, ez = b[1] - a[1], b[2] - a[2], b[3] - a[3]
		local x, y, z = ey * n[3] - ez * n[2], ez * n[1] - ex * n[3], ex * n[2] - ey * n[1]
		local l = sqrt(x * x + y * y + z * z)
		if l > 0.01 then
			x, y, z = x / l, y / l, z / l
			local d = x * a[1] + y * a[2] + z * a[3]
			if x * cx + y * cy + z * cz > d then x, y, z, d = -x, -y, -z, -d end
			out[#out + 1] = { x, y, z, d }
		end
	end
	o.rims = out
	return out
end
-- Splits a polygon along a flat outline: the part inside, and the parts outside.
local function along(pts, o)
	local cur, rest = pts, {}
	for _, e in ipairs(rims(o)) do
		local back, front = Shape.ByPlane(cur, e[1], e[2], e[3], e[4])
		if front then rest[#rest + 1] = front end
		cur = back
		if not cur then return nil, { pts } end
	end
	return cur, rest
end
local on
-- The compiled surfaces a side of a solid may have become. The compiler numbers the same plane in more than one way, so the place decides.
local function cutsOf(W, b, f)
	local s = f.s
	if s.cuts then return s.cuts end
	local out, seen = {}, {}
	local function try(list)
		for _, D in ipairs(list or {}) do
			if not seen[D] then
				seen[D] = true
				if touching(b, D, 0.3) and on(f, D) then out[#out + 1] = D end
			end
		end
	end
	if s.plane then try(W.cutPlane["p" .. bit.rshift(s.plane, 1)]) end
	try(W.cut[floor((f[4] - 0.2) / 2)])
	try(W.cut[floor((f[4] + 0.2) / 2)])
	s.cuts = out
	return out
end
Pic.CutsOf = cutsOf
function on(f, D)
	if f[1] * D.n[1] + f[2] * D.n[2] + f[3] * D.n[3] < 0.998 then return false end
	for _, p in ipairs(D.pts) do if abs(p[1] * f[1] + p[2] * f[2] + p[3] * f[3] - f[4]) > 0.4 then return false end end -- corners are rounded
	return true
end

-- Which of the compiled surfaces a piece of wall lies on, and what of it lies on none.
function Pic.Split(W, b, f, pts)
	local list = cutsOf(W, b, f)
	local cover, bare = {}, { pts }
	if #list == 0 then return cover, bare end
	local a = box(pts)
	for _, D in ipairs(list) do
		if touching(a, D, 0) and Pic.Mat(D) then
			local nxt = {}
			for _, p in ipairs(bare) do
				local got, rest = along(p, D)
				if got then
					if MB.CSG.Area(got) > 0.02 then cover[#cover + 1] = { D, got } end
					for _, r in ipairs(rest) do nxt[#nxt + 1] = r end
				else nxt[#nxt + 1] = p end
			end
			bare = nxt
			if #bare == 0 then break end
		end
	end
	for i = #bare, 1, -1 do if MB.CSG.Area(bare[i]) < 0.3 then table.remove(bare, i) end end
	return cover, bare
end

--[[ Hidden sides, where a solid leans against another one, have no surface in the map. They can only be seen where a hole took
     away what stood before them, so only that much of them is painted: b.open is the box around all of that. ]]
function Pic.Widen(b, lo, hi)
	if not Pic.on then return end
	local o = b.open
	if o then
		local a, z = o.mn, o.mx
		if lo[1] - 4 >= a[1] and lo[2] - 4 >= a[2] and lo[3] - 4 >= a[3] and hi[1] + 4 <= z[1] and hi[2] + 4 <= z[2] and hi[3] + 4 <= z[3] then return end
	end
	local mn, mx = {}, {}
	for k = 1, 3 do mn[k], mx[k] = lo[k] - 4, hi[k] + 4 if o then mn[k], mx[k] = min(mn[k], o.mn[k]), max(mx[k], o.mx[k]) end end
	b.open = { { 1, 0, 0, mx[1] }, { -1, 0, 0, -mn[1] }, { 0, 1, 0, mx[2] }, { 0, -1, 0, -mn[2] }, { 0, 0, 1, mx[3] }, { 0, 0, -1, -mn[3] }, mn = mn, mx = mx, n = (o and o.n or 0) + 1 }
	return true
end

-- The map's material together with the page of light this surface is on.
function Pic.Mat(D)
	if D.m ~= nil then return D.m end
	D.m = false
	local name, page, ox, oy, pw, ph, s0, t0 = N.Surface(D.i)
	if not page or name == "" or pw < 1 or ph < 1 then return false end
	local mat = Material(name)
	if mat:IsError() then return false end
	local v, tex = D.ti.v, D.ti.tex
	local n = D.n
	local function unit(x, y, z)
		local k = x * n[1] + y * n[2] + z * n[3]
		x, y, z = x - n[1] * k, y - n[2] * k, z - n[3] * k
		local l = max(sqrt(x * x + y * y + z * z), 0.0001)
		return Vector(x / l, y / l, z / l)
	end
	local blend = mat:GetShader():lower():find("transition", 1, true) ~= nil
	D.m = { lit = true, D = D, mat = mat, flash = mat, page = page, white = blend and Color(255, 255, 255, 0) or color_white,
		normal = Vector(n[1], n[2], n[3]), S = unit(v[1], v[2], v[3]), T = unit(v[5], v[6], v[7]),
		bu = math.floor((D.pts[1][1] * v[1] + D.pts[1][2] * v[2] + D.pts[1][3] * v[3] + v[4]) / tex.w), bv = math.floor((D.pts[1][1] * v[5] + D.pts[1][2] * v[6] + D.pts[1][3] * v[7] + v[8]) / tex.h),
		-- place on the page = luxel + k
		ku = ox - s0 + 0.5, kv = oy - t0 + 0.5, pw = pw, ph = ph }
	return D.m
end

function Pic.Lit(T, D, pts)
	local m, q, tex = D.m, D.ti.v, D.ti.tex
	local V = {}
	for i = 1, #pts do
		local p = pts[i]
		local x, y, z = p[1], p[2], p[3]
		V[i] = { pos = Vector(x, y, z), normal = m.normal, tangent = m.S, binormal = m.T, userdata = { m.S.x, m.S.y, m.S.z, 1 }, color = m.white,
			u = (x * q[1] + y * q[2] + z * q[3] + q[4]) / tex.w - m.bu, v = (x * q[5] + y * q[6] + z * q[7] + q[8]) / tex.h - m.bv,
			u1 = (x * q[9] + y * q[10] + z * q[11] + q[12] + m.ku) / m.pw, v1 = (x * q[13] + y * q[14] + z * q[15] + q[16] + m.kv) / m.ph }
	end
	for i = 2, #V - 1 do local k = #T T[k + 1], T[k + 2], T[k + 3] = V[1], V[i + 1], V[i] end
end

---- Taking surfaces out of the engine ----

local function leftover(D) -- what of it belongs to solids nobody touched
	if D.left then D.left[1]:Destroy() end
	D.left = nil
	Pic.left[D] = nil
	local polys = { D.pts }
	for b in pairs(D.owners) do
		for _, f in ipairs(b.base) do
			if on(f, D) then
				f.edge = f.edge or { pts = f.pts, n = f }
				local nxt = {}
				for _, p in ipairs(polys) do
					local _, rest = along(p, f.edge)
					for _, r in ipairs(rest) do if MB.CSG.Area(r) > 0.5 then nxt[#nxt + 1] = r end end
				end
				polys = nxt
			end
		end
	end
	if #polys == 0 then return end
	local T = {}
	for _, p in ipairs(polys) do Pic.Lit(T, D, p) end
	D.left = { MB.LazyMesh(T, D.m.mat), D.m }
	Pic.left[D] = true
end

-- Called when the new picture of a damaged solid is ready.
function Pic.Take(W, b)
	if not Pic.on or b.disp or b.glass or b.earthly or not (b.marks or b.fallen) then return end
	local n, k = #(b.marks or {}), #(b.fallen or {})
	if b.tookMarks == n and b.tookFell == k then return end
	local any
	for _, f in ipairs(b.base) do
		if f.s.draw and not f.s.sky then
			for _, D in ipairs(cutsOf(W, b, f)) do
				if not (D.owners and D.owners[b]) then
					local hit = false
					for i = (b.tookMarks or 0) + 1, n do if Shape.Near(b.marks[i], D) then hit = true break end end
					if not hit then for i = (b.tookFell or 0) + 1, k do if touching(b.fallen[i], D, 0.5) then hit = true break end end end
					f.edge = f.edge or { pts = f.pts, n = f }
					local part = hit and along(D.pts, f.edge)
					if part and MB.CSG.Area(part) > 0.05 and Pic.Mat(D) then
						D.owners = D.owners or {}
						D.owners[b] = true
						leftover(D)
						if not D.gone then
							D.gone, any = true, true
							Pic.gone = Pic.gone + 1
							N.Hide(D.i, true)
						end
					end
				end
			end
		end
	end
	b.tookMarks, b.tookFell = n, k
	if any and not N.Commit() then Pic.Stop("the map in memory has changed") end
end

function Pic.Reset()
	if not N or not MB.World then return end
	N.Reset()
	Pic.gone = 0
	for D in pairs(Pic.left) do D.left[1]:Destroy() D.left = nil end
	Pic.left = {}
	for _, t in pairs(MB.World.cut or {}) do for _, D in ipairs(t) do D.gone, D.owners = nil, nil end end
	for _, b in ipairs(MB.World.brushes) do b.tookMarks, b.tookFell = nil, nil end
end

---- On and off ----

local see
function Pic.Seeing() return see end
function Pic.SeeAll(want)
	want = want and cvAll:GetBool() or false
	if see ~= want and N then see = want N.SeeAll(want) end
end

-- The server half may still be loading, or the player may not be there yet: look again for a while before giving up.
local redo
local function later(W, again)
	if again >= 60 then W.lampLumps = nil return end
	timer.Create("mb_picture", 1, 1, function() if MB.World == W and not Pic.on then Pic.Start(W, again + 1) end end)
end
function Pic.Start(W, again)
	again = again or 0
	timer.Remove("mb_picture")
	local before = again > 0 and Pic.why
	local function say() if Pic.why ~= before then MB.Note("picture: " .. Pic.why) end end
	Shape = MB.Shape
	Pic.on, Pic.gone, Pic.left, Pic.failed = false, 0, {}, nil
	if not W.nums or not W.cut then Pic.why = "no surfaces" MB.Note("picture: " .. Pic.why) return end
	if not MB.Hosting() then Pic.why = "only in a game of your own" say() later(W, again) return end
	N = MB.NativeModule()
	if not N then
		Pic.why, W.lampLumps = MB.DllWhy, nil
		MB.Note("picture: " .. Pic.why)
		local hint = MB.DllHint()
		if hint then MB.Tell(hint) end
		return
	end
	MB.Look.Start(N)
	local ok, why = N.Open(W.nums.faces, W.nums.leafs)
	Pic.ready, see = ok, nil
	Pic.why = ok and "working" or why
	say()
	if not ok and why == "only in a game of your own" then later(W, again) end
	if not ok and why ~= "only in a game of your own" then MB.Tell(MB.DllHint(why) or "The DLL can't get at this map's picture (" .. tostring(why) .. "). Holes and shadows will look worse.") end
	if ok and cvWalls:GetBool() then
		Pic.on = true
		MB.Lamp.Start(N, W)
		if again > 0 then redo() end -- holes made meanwhile
	end
end

redo = function() -- everything damaged is painted again, now for the other way of drawing
	local W = MB.World
	if not W then return end
	for _, b in ipairs(W.brushes) do b.flat, b.open = nil, nil if b.looks then b.looks.kept = {} end end
	MB.PaintAgain()
end
function Pic.Stop(why)
	if not Pic.on then return end
	Pic.Reset()
	Pic.SeeAll(false)
	MB.Lamp.Pause()
	Pic.on, Pic.why = false, why
	MB.Note("picture: stopped: " .. why)
	if not why:find("switched off", 1, true) then MB.Tell("The DLL stopped drawing the map (" .. why .. "). Holes and shadows will look worse.") end
	redo()
end
cvars.AddChangeCallback("mb_dll_walls", function()
	if cvWalls:GetBool() then
		if Pic.ready and not Pic.on and not Pic.failed then
			Pic.on, Pic.why = true, "working"
			MB.Lamp.Start(N, MB.World)
			redo()
		end
	else Pic.Stop("switched off (mb_dll_walls 0)") end
end, "mb")
hook.Add("ShutDown", "mb_native", function() MB.Look.Stop() MB.Lamp.Stop() if N then N.Close() end Pic.on = false end)
concommand.Add("mb_dll_picture", function() print("[Procedural Damage] DLL, picture: " .. Pic.why, Pic.gone .. " surfaces taken out") end)

---- Drawing ----

-- The next mesh gets this material, and the light that goes with it.
function Pic.Use(m, mat)
	render.SetMaterial(mat or m.mat)
	if m.lit then
		if not N.Bind(m.page) then
			if not Pic.failed then
				Pic.failed = true
				timer.Simple(0, function() Pic.Stop("the light of the map can't be used with this version of the game") end)
			end
			return false
		end
	end
	return true
end

local function mine(u, m) return m.D.gone and m.D.owners[u.list[1]] end

--[[ What the engine doesn't have: the insides of holes, sides of walls that were never meant to be seen, and what is left of
     the surfaces taken out. All with normal depth, so nothing has to be wiped or painted over. ]]
function Pic.Draw(eye, units, inView)
	local list = {}
	for i = 1, #units do
		local u = units[i]
		if u.draws and not u.list[1].disp and not u.glass and inView(u.x, u.y, u.z, u.r) then list[#list + 1] = u end
	end
	if #list == 0 and not next(Pic.left) then return end
	local last
	local function pass(want)
		for i = 1, #list do
			for _, d in ipairs(list[i].draws) do
				local m = d[2]
				if want(m, list[i]) and (m == last or Pic.Use(m)) then last = m d[1]:Draw() end
			end
		end
	end
	local function rough(m) return not m.lit and not m.map end
	-- the backs first: should two craters not quite close where they meet, there is wall behind the crack
	render.CullMode(MATERIAL_CULLMODE_CW)
	pass(rough)
	render.CullMode(MATERIAL_CULLMODE_CCW)
	last = nil
	pass(rough)
	-- sides the map never had a surface for; a hair farther away than one that lies in the same place
	cam.PushModelMatrix(MB.Scaled(eye, 1.0003))
	last = nil
	pass(function(m) return m.map and not m.blend end)
	pass(function(m) return m.map and m.blend end)
	cam.PopModelMatrix()
	last = nil
	pass(function(m, u) return m.lit and mine(u, m) end)
	for D in pairs(Pic.left) do if Pic.Use(D.m) then D.left[1]:Draw() end end

	cam.PushModelMatrix(MB.Scaled(eye, 0.9998))
	render.RenderFlashlights(function()
		if not MB.Lamps then MB.Lamps = true MB.Note("light: a flashlight shines on the holes") end
		for i = 1, #list do
			local u = list[i]
			for _, d in ipairs(u.draws) do
				local m = d[2]
				if d[3] and (not m.lit or mine(u, m)) and Pic.Use(m, m.flash) then d[3]:Draw() end
			end
		end
		for D in pairs(Pic.left) do if Pic.Use(D.m) then D.left[1]:Draw() end end
	end)
	cam.PopModelMatrix()
end

-- The same for the shadows lamps and flashlights cast: only how far away things are matters.
function Pic.DrawDepth(eye, units, white)
	render.SetMaterial(white)
	cam.PushModelMatrix(MB.Scaled(eye, 1.004))
	for i = 1, #units do
		local u = units[i]
		if u.draws and not u.isSky and not u.list[1].disp and not u.glass and (u.x - eye.x) ^ 2 + (u.y - eye.y) ^ 2 + (u.z - eye.z) ^ 2 < (2500 + u.r) ^ 2 then
			for _, d in ipairs(u.draws) do if not d[2].lit or mine(u, d[2]) then d[1]:Draw() end end
		end
	end
	for D in pairs(Pic.left) do D.left[1]:Draw() end
	cam.PopModelMatrix()
end
