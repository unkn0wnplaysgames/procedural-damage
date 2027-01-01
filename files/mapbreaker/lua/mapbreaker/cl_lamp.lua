--[[ With the DLL: light through holes, and no more shadows of things that are gone. The map's light was worked out when it was
     compiled. The DLL works out, on threads of its own, what sun, lamps and sky add now that a hole is there, and puts it into
     the map's light in memory. Lua hands over what changed and answers whether furniture stands in the way. ]]
local min = math.min
local cvLight = CreateClientConVar("mb_dll_light", "1", true, false, "With the DLL: light falls through holes, old shadows go", 0, 1)
local Lamp = { on = false, why = "not started", events = 0 }
MB.Lamp = Lamp
local K, world
local ready, opened, waiting, work = false, false, {}, nil
local LUMPS = { 1, 2, 3, 5, 6, 10, 12, 13, 14, 17, 18, 19, 26, 33 }

local function note(s) Lamp.why = s MB.Note("light: " .. s) end

-- While the map is being read: the parts the DLL wants to see
function Lamp.Read(W, leaf)
	if not util.IsBinaryModuleInstalled or not util.IsBinaryModuleInstalled("mapbreaker") then return end
	if not game.SinglePlayer() and IsValid(LocalPlayer()) and not MB.Hosting() then return end -- the player may not be there yet
	local L, hdr = { leaf = leaf }, render.GetHDREnabled()
	for _, i in ipairs(LUMPS) do L[i] = W.lump(i) end
	L[7] = W.lump(hdr and 58 or 7)
	if #L[7] == 0 then L[7] = W.lump(hdr and 7 or 58) end
	L[15] = W.lump(hdr and 54 or 15)
	if #L[15] == 0 then L[15] = W.lump(hdr and 15 or 54) end
	for ent in W.lump(0):gmatch("{(.-)}") do
		if ent:find('"light_environment"', 1, true) then L.spread = tonumber(ent:match('"SunSpreadAngle" "(.-)"') or "") break end
	end
	W.lampLumps = L
end

function Lamp.Start(N, W)
	if not cvLight:GetBool() then Lamp.why = "switched off (mb_dll_light 0)" return end
	if not N or not N.Lamp or not W then return end
	if K and world == W and not Lamp.failed then -- it was only resting
		if not Lamp.on then Lamp.on = true MB.ClearSpill() Lamp.All() end
		return
	end
	local L = W.lampLumps
	if not L or not W.light or #W.light == 0 then note("this map has none") return end
	if K then K.Clear() end
	K, world, Lamp.on, Lamp.failed = N.Lamp, W, true, nil
	ready, opened, waiting, work = false, false, {}, nil
	MB.ClearSpill()
	for i, s in pairs(L) do if type(i) == "number" then K.Lump(i, s) end end
	K.Load(L.spread or 0, L.leaf)
	W.lampLumps = nil
end

function Lamp.Stop()
	if K then K.Clear() end
	K, world, work, waiting, Lamp.on, ready, opened = nil, nil, nil, {}, false, false, false
end
-- The imitation from cl_spill stands in while this is off
local function imitate()
	MB.ClearSpill()
	for _, c in ipairs(MB.Cuts or {}) do MB.Spill(c) end
end
local function fail(why)
	Lamp.Stop()
	Lamp.failed = true
	imitate()
	note("stopped: " .. why)
	MB.Tell("The DLL can't change this map's light (" .. why .. "). Old shadows will stay.")
end

-- Everything repaired: the light the map came with
function Lamp.Reset()
	waiting = {}
	if work and opened then work = nil end
	if K and opened then K.Reset() end
end
function Lamp.Pause()
	Lamp.Reset()
	if Lamp.on then Lamp.on = false imitate() end
end
cvars.AddChangeCallback("mb_dll_light", function()
	if cvLight:GetBool() then if MB.Pic.on then Lamp.Start(MB.NativeModule(), MB.World) end else Lamp.Pause() Lamp.why = "switched off (mb_dll_light 0)" end
end, "mb")

function Lamp.Styles()
	if not K then return end
	for st, k in pairs(world.lamp or {}) do K.Style(st, k) end
end

---- What changed ----

local function add(e, b)
	if b.glass or b.sky or not b.pieces or not (b.hurt or b.earthly) then return end
	e[#e + 1] = { b, b.pieces } -- a cut makes new tables, so this stays as it is now
	local r = b.removed or {}
	for i = (b.lampSaw or 0) + 1, #r do e.gone[#e.gone + 1] = r[i] end
	b.lampSaw = #r
end
function Lamp.Changed(set)
	if not Lamp.on or not ready then return end
	local e = { gone = {} }
	for b in pairs(set) do add(e, b) end
	if #e > 0 then waiting[#waiting + 1] = e end
end
function Lamp.All() -- all damage there is, at once
	if not Lamp.on or not ready then return end
	waiting = {}
	local e = { gone = {} }
	for _, b in ipairs(world.brushes) do b.lampSaw = nil add(e, b) end
	if #e > 0 then waiting[1] = e end
end

local till = 0
local function rest() if SysTime() > till then coroutine.yield() end end
local earths = 0
local function send(e)
	local S, n = {}, 0
	local function put(v) n = n + 1 S[n] = v end
	put(#e)
	for _, q in ipairs(e) do
		local b, pieces = q[1], q[2]
		if b.earthly and not b.lampId then earths = earths + 1 b.lampId = earths end
		put(b.earthly and 2 or b.disp and 1 or 0)
		put(b.lampId or b.tri or b.id)
		put(#pieces)
		for _, p in ipairs(pieces) do
			for k = 1, 3 do put(p.mn[k]) end
			for k = 1, 3 do put(p.mx[k]) end
			put(0) put(#p)
			for i = 1, #p do local f = p[i] put(f[1]) put(f[2]) put(f[3]) put(f[4]) end
			rest()
		end
	end
	put(#e.gone)
	for _, p in ipairs(e.gone) do
		for k = 1, 3 do put(p.mn[k]) end
		for k = 1, 3 do put(p.mx[k]) end
		rest()
	end
	K.Event(S)
	Lamp.events = Lamp.events + 1
end

---- Furniture ----

local function hulls()
	local S, n, size = { 0 }, 0, {}
	for _, p in ipairs(world.props or {}) do
		local h = p.model and size[p.model]
		if p.model and h == nil then
			h = false
			local f = file.Open(p.model, "rb", "GAME")
			if f then
				f:Seek(104)
				local s = f:Read(24) or ""
				f:Close()
				if #s == 24 then
					h = {}
					for i = 0, 5 do h[i + 1] = MB.f32(s, i * 4) end
					if h[4] <= h[1] and h[5] <= h[2] and h[6] <= h[3] then h = false end
				end
			end
			size[p.model] = h
		end
		if h then
			local mn, mx = Vector(math.huge, math.huge, math.huge), Vector(-math.huge, -math.huge, -math.huge)
			for i = 0, 7 do
				local v = LocalToWorld(Vector(h[i % 2 * 3 + 1], h[math.floor(i / 2) % 2 * 3 + 2], h[math.floor(i / 4) * 3 + 3]), angle_zero, p.pos, p.ang)
				mn.x, mn.y, mn.z = min(mn.x, v.x), min(mn.y, v.y), min(mn.z, v.z)
				mx.x, mx.y, mx.z = math.max(mx.x, v.x), math.max(mx.y, v.y), math.max(mx.z, v.z)
			end
			for _, v in ipairs({ mn.x, mn.y, mn.z, mx.x, mx.y, mx.z }) do S[#S + 1] = v end
			n = n + 1
		end
		rest()
	end
	S[1] = n
	K.Props(S)
end

local asked, told = {}, {}
local ray = { start = Vector(), endpos = Vector(), mask = MASK_SOLID, collisiongroup = COLLISION_GROUP_WORLD }
local function answer()
	while SysTime() < till do
		local n = K.Asked(16, asked)
		if not n or n == 0 then return end
		for i = 0, n - 1 do
			local o = i * 6
			ray.start.x, ray.start.y, ray.start.z = asked[o + 1], asked[o + 2], asked[o + 3]
			ray.endpos.x, ray.endpos.y, ray.endpos.z = asked[o + 4], asked[o + 5], asked[o + 6]
			local tr = MB.TraceLine(ray)
			told[i + 1] = tr.HitWorld and tr.HitTexture == "**studio**" and 0 or 1
		end
		K.Tell(told, n)
	end
end

---- Every frame ----

local function step()
	if not opened then
		local r = K.Ready()
		if r < 0 then return fail("the map couldn't be read") end
		if r == 0 then return end
		local ok, why = K.Open(world.light)
		if not ok then return fail((tostring(why):gsub("^light: ", ""))) end
		opened = true
		Lamp.Styles()
		work = coroutine.create(function() hulls() ready = true note("falls through holes") Lamp.All() end)
	end
	till = SysTime() + 0.0007
	if not work and waiting[1] then
		local e = table.remove(waiting, 1)
		work = coroutine.create(function() send(e) end)
	end
	if work then
		local w = work
		local ok, err = coroutine.resume(w)
		if not ok then return fail(tostring(err)) end
		if work == w and coroutine.status(w) == "dead" then work = nil end
		return
	end
	local s = K.State()
	if s == 2 then answer() elseif s == 3 then
		K.Take()
		if not Lamp.said then
			local took, _, new = K.Stats()
			if new > 0 then Lamp.said = true MB.Note(("light: %d surfaces lit anew by a hole in %.2f s"):format(new, took)) end
		end
	end
end
hook.Add("Think", "mb_lamp", function() if K then step() end end)
hook.Add("PreRender", "mb_lamp", function()
	if not K or not opened then return end
	local _, n = K.State()
	if n > 0 and not K.Show(0.001) then fail("the map in memory has changed") end
end)

concommand.Add("mb_dll_lightinfo", function()
	print("[Procedural Damage] DLL, light: " .. Lamp.why)
	if K and opened then
		local took, rays, new, all, of = K.Stats()
		print(("last hole: %.2f s on the side, %d rays, %d surfaces changed; %d of %d surfaces have new light"):format(took, rays, new, all, of))
	end
end)
