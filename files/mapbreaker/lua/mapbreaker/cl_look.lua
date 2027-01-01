--[[ With the DLL: what a hole looks like is worked out by the DLL, on threads of its own, while the game goes on.
     Lua hands over the numbers, answers what only the game knows (light), and makes meshes of the finished triangles.
     Without the DLL cl_render does the same work itself. ]]
local min = math.min
local cvLook = CreateClientConVar("mb_dll_look", "1", true, false, "With the DLL: let it work out what holes look like", 0, 1)
local Look = { gen = 0 }
MB.Look = Look
local K -- what the DLL offers
local surfs = {}

function Look.Start(N)
	K = N and N.Look or nil
	Look.Clear()
	if K then MB.Note("holes: worked out by the DLL") end
end
function Look.Clear() -- a new map, or everything repaired
	surfs, Look.gen = {}, Look.gen + 1
	if K then K.Clear() end
end
function Look.Stop() if K then K.Clear() end K = nil end
function Look.On() return K ~= nil and cvLook:GetBool() end

---- Handing over ----

local burns = { blast = 0.3, breach = 0.3, torch = 0.5, laser = 0.25, burn = 0.85 }
local none = { 0.35, 0.34, 0.33 }
local function put(S, ...)
	local n = #S
	for i = 1, select("#", ...) do S[n + i] = (select(i, ...)) end
end
local function putCut(S, c, l)
	local a, b = l and l.a or none, l and l.b or none
	put(S, c.x, c.y, c.z, c.dx, c.dy, c.dz, c.depth, c.r, burns[c.kind] or 0, a[1], a[2], a[3], b[1], b[2], b[3])
end
local function putPoly(S, pts)
	local n = #S + 1
	S[n] = #pts
	for i = 1, #pts do local p = pts[i] S[n + 1], S[n + 2], S[n + 3] = p[1], p[2], p[3] n = n + 3 end
end
local function putSolid(S, p, slack)
	local a, b = p.mn, p.mx
	put(S, a[1], a[2], a[3], b[1], b[2], b[3], slack or 0, #p)
	for i = 1, #p do local f = p[i] put(S, f[1], f[2], f[3], f[4]) end
end

function Look.Blob(o)
	if o.gen == Look.gen then return o.nid end
	local S, a, b = {}, o.mn, o.mx
	put(S, o.box and 1 or 0, o.r, o.d, o.f, o.x, o.y, o.z, o.a, o.p, o.ux, o.uy, o.uz, o.vx, o.vy, o.vz, o.dx, o.dy, o.dz, o.ru, o.rv, o.s, o.grow, o.most, a[1], a[2], a[3], b[1], b[2], b[3])
	putCut(S, o.cut, o.cut.light)
	if o.box then
		putSolid(S, o.box)
		for i = 1, #o.box do putPoly(S, o.box[i].pts) end
	end
	o.gen, o.nid = Look.gen, K.Blob(S)
	return o.nid
end
-- Is this point in the hole? Below 0: yes.
function Look.Field(o, x, y, z)
	if not Look.On() then return MB.Shape.Field(o, x, y, z) end
	return K.Field(Look.Blob(o) or 0, x, y, z) or MB.Shape.Field(o, x, y, z)
end

-- Where a line runs through holes: { from, to, number of the hole in near, ... }, looked at every step.
function Look.Scan(P, d, a, z, step, near, fallen)
	if not Look.On() then return end
	local S = {}
	put(S, P[1], P[2], P[3], d[1], d[2], d[3], a, z, step, #near)
	for _, o in ipairs(near) do S[#S + 1] = Look.Blob(o) or 0 end
	S[#S + 1] = #(fallen or {})
	for _, f in ipairs(fallen or {}) do putSolid(S, f) end
	return K.Scan(S)
end

local function surf(D)
	if D.gen == Look.gen then return D.nid end
	local m, v, S = D.m, D.ti.v, { D.n[1], D.n[2], D.n[3] }
	for i = 1, 16 do S[3 + i] = v[i] end
	put(S, D.ti.tex.w, D.ti.tex.h, m.bu, m.bv, m.ku, m.kv, m.pw, m.ph)
	putPoly(S, D.pts)
	D.gen, D.nid = Look.gen, K.Surf(S)
	if D.nid then surfs[D.nid] = D end
	return D.nid
end

-- A new hole. e.squares: the pieces of each side it reaches. False if the DLL doesn't take it.
function Look.Dig(b, e, marks, slack)
	local near, o = {}, e.o
	for _, k in ipairs(marks) do if k == o or MB.Shape.Near(k, o) then near[#near + 1] = k end end
	local S = {}
	put(S, Look.Blob(o) or 0, b.glass and 1 or 0, #near)
	for _, k in ipairs(near) do S[#S + 1] = Look.Blob(k) or 0 end
	local n = 0
	for _ in pairs(e.squares) do n = n + 1 end
	S[#S + 1] = n
	for i, list in pairs(e.squares) do
		local f = (b.faces or b.base)[i]
		put(S, i, f[1], f[2], f[3], f.s.draw and 1 or 0, #list)
		for _, p in ipairs(list) do putPoly(S, p) end
	end
	local at = #S + 1
	S[at], n = 0, 0
	if not b.glass then
		for _, s in ipairs(b.solids or { b.base }) do if MB.Shape.Near(o, s) then n = n + 1 putSolid(S, s) end end
	end
	S[at] = n
	at, n = #S + 1, 0
	S[at] = 0
	for _, d in ipairs(b.fallen or {}) do if MB.Shape.Near(o, d) then n = n + 1 putSolid(S, d, slack(d)) end end
	S[at] = n
	e.nat, e.near = K.Dig(S), near
	return e.nat ~= nil
end
function Look.Redig(e, k)
	e.near[#e.near + 1] = k
	return K.Redig(e.nat, Look.Blob(k) or 0)
end
function Look.Drop(e) if e.nat and K then K.Drop(e.nat) end e.nat = nil end

-- Starts the colouring. The result is fetched with Look.Finish.
function Look.Paint(W, b, e, cat, base)
	local S, s = {}, W.sun
	put(S, s and 1 or 0)
	for i = 1, 6 do S[1 + i] = s and s[i] or 0 end
	local t = MB.InsideFor(cat).tint
	put(S, base, t and t[1] or 1, t and t[2] or 1, t and t[3] or 1, cat == "brick" and 1 or 0, b.lit and 1 or 0)
	if b.lit then putCut(S, b.lit, MB.CutLight(b.lit)) end
	S[#S + 1] = #e.near
	for _, k in ipairs(e.near) do S[#S + 1] = Look.Blob(k) or 0 putCut(S, k.cut, MB.CutLight(k.cut)) end
	local at, n = #S + 1, 0
	S[at] = 0
	for i in pairs(e.squares) do
		local f = (b.faces or b.base)[i]
		local q, mode, on = f.s, 0, {}
		if q.draw then
			if not b.glass and not MB.MatFor(q.ti.tex).glass then
				mode = 2
				if MB.Pic.on and not q.tri and not b.disp then
					mode = 1
					for _, D in ipairs(MB.Pic.CutsOf(W, b, f)) do
						if MB.Shape.Near(e.o, D) and MB.Pic.Mat(D) then on[#on + 1] = surf(D) end
					end
				end
			end
		elseif b.touched and not b.glass and not q.earth and not q.cut then mode = 3 end
		n = n + 1
		put(S, i, mode, #on)
		for _, id in ipairs(on) do S[#S + 1] = id end
	end
	S[at] = n
	e.wait = K.Paint(e.nat, S, e.anew or false)
	e.anew = nil
	return e.wait
end

---- Fetching ----

-- Waits for the DLL: until the next frame if this work is spread over frames, else right here.
local function settled(e)
	while true do
		local s = K.State(e.nat)
		if s ~= 1 then return s end
		if not MB.RestNow() then return K.Wait(e.nat) end
	end
end

-- These are used over and over: new tables each time would keep Lua's garbage collector busy, and that is felt as a hitch.
local asked, told, numbers = {}, {}, {}
local function light(W, e) -- light only the game knows
	local a = 0
	while true do
		local q, t = asked, told
		local n = K.Asked(e.nat, a, 24, q)
		if not n or n == 0 then return end
		for i = 0, n - 1 do
			local o = i * 6
			local s = MB.OpenSample(W, q[o + 1], q[o + 2], q[o + 3], q[o + 4], q[o + 5], q[o + 6])
			t[i * 4 + 1], t[i * 4 + 2], t[i * 4 + 3], t[i * 4 + 4] = s[1], s[2], s[3], s[4]
		end
		if K.Tell(e.nat, t, n) then return end
		a = a + n
		MB.Rest()
	end
end

local CHUNK = 64
local function triangles(e, g, surface, corners, count, T)
	local D = surface > 0 and surfs[surface]
	local m, w = D and D.m, D and 7 or 11
	local V, q = {}, numbers
	if m and not m.along then m.along = { m.S.x, m.S.y, m.S.z, 1 } end
	for a = 0, corners - 1, CHUNK do
		K.Fetch(e.nat, g, false, a * w, CHUNK * w, q)
		for i = 0, min(CHUNK, corners - a) - 1 do
			local o = i * w
			if m then
				V[a + i + 1] = { pos = Vector(q[o + 1], q[o + 2], q[o + 3]), normal = m.normal, tangent = m.S, binormal = m.T, userdata = m.along, color = m.white, u = q[o + 4], v = q[o + 5], u1 = q[o + 6], v1 = q[o + 7] }
			else
				V[a + i + 1] = { pos = Vector(q[o + 1], q[o + 2], q[o + 3]), normal = Vector(q[o + 4], q[o + 5], q[o + 6]), u = q[o + 7], v = q[o + 8], color = Color(q[o + 9], q[o + 10], q[o + 11]) }
			end
		end
		MB.Rest()
	end
	local n = #T
	for a = 0, count - 1, 384 do
		K.Fetch(e.nat, g, true, a, 384, q)
		for i = 1, min(384, count - a) do T[n + a + i] = V[q[i]] end
		MB.Rest()
	end
end

local function polygon(q, n) local p = {} for i = 1, n do p[i] = { q[i * 3 - 2], q[i * 3 - 1], q[i * 3] } end return p end

--[[ The finished triangles by material, or nil if the DLL gave up. bin, merge and outer are cl_render's. ]]
function Look.Finish(W, b, e, cat, bin, merge, outer)
	e.wait = nil
	if not K then return end
	local s = settled(e)
	if s == 2 then light(W, e) s = settled(e) end
	if s ~= 0 then return end
	local head = {}
	local groups, mine = K.Groups(e.nat, head)
	if not groups then return end
	local bins = { order = {} }
	for g = 1, groups do
		local id = head[g * 3 - 2]
		local D = id > 0 and surfs[id]
		triangles(e, g - 1, id, head[g * 3 - 1], head[g * 3], bin(bins, D and D.m or MB.InsideFor(cat)))
	end
	-- what lies on no compiled surface gets the light of the map from Lua; remembered as long as the polygon stays the same
	local kept, keep = e.outs or {}, {}
	for i = 0, mine - 1 do
		local q = {}
		local n, face, key = K.Mine(e.nat, i, q)
		local c = kept[key]
		if not c or c.t ~= b.touched then
			local f = (b.faces or b.base)[face]
			c = { order = {}, t = b.touched }
			outer(W, b, { f[1], f[2], f[3], f[4], pts = polygon(q, n), s = f.s, raw = true }, c)
			MB.Rest()
		end
		keep[key] = c
		merge(bins, c)
	end
	e.outs = keep
	K.Empty(e.nat)
	return bins
end

-- The parts of the sides that are gone, one by one: fan(polygon, face)
function Look.Mask(b, e, fan)
	if not K then return end
	K.Wait(e.nat)
	local i = 0
	while true do
		local q = {}
		local n, face = K.Mask(e.nat, i, q)
		if not n then return end
		fan(polygon(q, n), (b.faces or b.base)[face])
		i = i + 1
	end
end

-- What is left of one side around this hole.
function Look.Polys(e, face, out)
	if not K then return end
	K.Wait(e.nat)
	local i = 0
	while true do
		local q = {}
		local n, f = K.Poly(e.nat, i, q)
		if not n then return end
		if f == face then out[#out + 1] = polygon(q, n) end
		i = i + 1
	end
end
