--[[ What the wall looks like around a hole: skin knocked off, cracks running outwards, splintered wood, bent and bare metal.
     Painted on top of the surfaces, cut to exactly what is left of them. ]]
local min, max, abs, floor, sqrt = math.min, math.max, math.abs, math.floor, math.sqrt
local Shape = MB.Shape
local cvCracks = CreateClientConVar("mb_cracks", "1", true, false, "Cracks and flakes around holes", 0, 1)
local MOST = 190
local list, queue = {}, {}
local job, stop = nil, 0
local SMALL, WIDE, SOOT = 0.238, 0.36, 0.2 -- how far from the middle of the texture the edge of a hole lies
local sooty = { blast = 205, breach = 170, burn = 190 } -- what leaves the wall around it black, and how black

local names = { concrete = 1, rock = 1, brick = 1, tile = 1, plaster = 1, wood = "splinter", metal = "torn" }
local mats = {}
local function matOf(n)
	mats[n] = mats[n] or CreateMaterial("mbcrack1_" .. n, "UnlitGeneric", { ["$basetexture"] = "mapbreaker/" .. n, ["$translucent"] = 1, ["$vertexcolor"] = 1, ["$vertexalpha"] = 1, ["$model"] = 0, ["$color"] = "[4 4 4]" })
	return mats[n]
end
local tints = { concrete = { 1, 1, 1 }, rock = { 0.85, 0.82, 0.78 }, brick = { 0.98, 0.62, 0.48 }, tile = { 1.05, 1.03, 1 }, plaster = { 1.25, 1.22, 1.16 }, wood = { 1, 1, 1 }, metal = { 0.8, 0.8, 0.82 } }

local function clear(e)
	for _, m in ipairs(e.draws or {}) do m:Destroy() end
	e.draws = nil
end
function MB.Sooty(cut) return sooty[cut.kind] and cvCracks:GetBool() end
function MB.ClearCracks()
	for _, e in ipairs(list) do clear(e) end
	list, queue, job = {}, {}, nil
end
local function again(e) if not e.queued then e.queued = true queue[#queue + 1] = e end end
function MB.RedoCracks() for _, e in ipairs(list) do again(e) end end

local dark = setmetatable({}, { __index = function(t, k) t[k] = Color(70, 70, 70, k) return t[k] end })
local function paint(e)
	local W, b, f, o = MB.World, e.b, e.f, e.o
	local n = Vector(f[1], f[2], f[3])
	local m = matOf(e.tex)
	local EDGE = e.edge
	local ux, uy, uz, vx, vy, vz, ru, rv, R = e.ux, e.uy, e.uz, e.vx, e.vy, e.vz, e.ru, e.rv, 0.5 / EDGE
	local cu, cv = e.x * ux + e.y * uy + e.z * uz, e.x * vx + e.y * vy + e.z * vz
	local box = { { ux, uy, uz, cu + ru * R }, { -ux, -uy, -uz, -cu + ru * R }, { vx, vy, vz, cv + rv * R }, { -vx, -vy, -vz, -cv + rv * R } }
	local tint, T, memo = e.tint, {}, {}
	local cs, sn = math.cos(e.turn), math.sin(e.turn)
	local function vert(p)
		local x, y, z = p[1], p[2], p[3]
		local key = floor(x * 4 + 0.5) .. "," .. floor(y * 4 + 0.5) .. "," .. floor(z * 4 + 0.5)
		local v = memo[key]
		if v then return v end
		if SysTime() > stop then coroutine.yield() end
		if e.soot then
			local a, c = (x * ux + y * uy + z * uz - cu) / ru * EDGE, (x * vx + y * vy + z * vz - cv) / rv * EDGE
			v = { pos = Vector(x, y, z), normal = n, u = 0.5 + a * cs - c * sn, v = 0.5 + a * sn + c * cs, color = dark[e.soot] }
			memo[key] = v
			return v
		end
		local r, g, bl = MB.LightOn(W, f.s, x, y, z)
		if not r then r, g, bl = MB.LightNear(W, f.s, x, y, z) end
		if r then r, g, bl = MB.Gamma(r), MB.Gamma(g), MB.Gamma(bl) else local L = MB.CutLight(o.cut).a r, g, bl = L[1], L[2], L[3] end
		local a, c = (x * ux + y * uy + z * uz - cu) / ru * EDGE, (x * vx + y * vy + z * vz - cv) / rv * EDGE
		v = { pos = Vector(x, y, z), normal = n, u = 0.5 + a * cs - c * sn, v = 0.5 + a * sn + c * cs, color = MB.VertexColor(r * tint[1], g * tint[2], bl * tint[3], e.alpha) }
		memo[key] = v
		return v
	end
	for _, poly in ipairs(MB.FacePolys(b, e.i)) do
		local p = poly
		for _, s in ipairs(box) do p = p and Shape.Behind(p, s[1], s[2], s[3], s[4]) end
		for _, c in ipairs(p and Shape.Grid(p, f[1], f[2], f[3], e.soot and math.Clamp(e.rr, 24, 90) or math.Clamp(e.rr * 0.9, 10, 30)) or {}) do
			local V = {}
			for i = 1, #c do V[i] = vert(c[i]) end
			for i = 2, #V - 1 do local k = #T T[k + 1], T[k + 2], T[k + 3] = V[1], V[i + 1], V[i] end
		end
	end
	clear(e)
	if #T == 0 then return end
	local me = Mesh(m)
	me:BuildFromTriangles(T)
	e.draws, e.mat = { me }, m
end

function MB.Crack(cut, changed)
	if cut.kind == "snap" or cut.kind == "drop" or cut.kind == "laser" or not cvCracks:GetBool() then return end
	-- the ones next to it lose what this hole took away
	for _, e in ipairs(list) do if e.o.cut ~= cut and changed[e.b] and Shape.Near(e, cut.crackBox or { mn = { cut.x - cut.r * 1.6, cut.y - cut.r * 1.6, cut.z - cut.r * 1.6 }, mx = { cut.x + cut.r * 1.6, cut.y + cut.r * 1.6, cut.z + cut.r * 1.6 } }) then again(e) end end
	if cut.r < 3 or cut.kind == "torch" and cut.r < 5 then return end
	for b in pairs(changed) do
		local cat = MB.Cat(MB.World, b)
		local kind = names[cat]
		if kind and b.marks and not b.disp and not b.glass and not b.earthly then
			local o
			for i = #b.marks, 1, -1 do if b.marks[i].cut == cut then o = b.marks[i] break end end
			for i, f in ipairs(o and b.base or {}) do
				if f.s.draw then
					local off = f[1] * o.x + f[2] * o.y + f[3] * o.z - f[4]
					local ext = Shape.Ext(o, -f[1] * (off > 0 and 1 or -1), -f[2] * (off > 0 and 1 or -1), -f[3] * (off > 0 and 1 or -1)) / o.grow
					local k = 1 - (off / max(ext, 0.1)) ^ 2
					if k > 0.05 and #list < 2000 then
						k = sqrt(k)
						local head = abs(f[1] * o.dx + f[2] * o.dy + f[3] * o.dz)
						local e = { b = b, i = i, f = f, o = o, x = o.x - f[1] * off, y = o.y - f[2] * off, z = o.z - f[3] * off, tint = tints[cat], turn = 0 }
						if head > 0.75 then -- straight on: same form as the hole
							e.ux, e.uy, e.uz, e.vx, e.vy, e.vz = o.ux, o.uy, o.uz, o.vx, o.vy, o.vz
							local a, c = o.ux * f[1] + o.uy * f[2] + o.uz * f[3], o.vx * f[1] + o.vy * f[2] + o.vz * f[3]
							e.ux, e.uy, e.uz = e.ux - f[1] * a, e.uy - f[2] * a, e.uz - f[3] * a
							e.vx, e.vy, e.vz = e.vx - f[1] * c, e.vy - f[2] * c, e.vz - f[3] * c
							local l = sqrt(e.ux ^ 2 + e.uy ^ 2 + e.uz ^ 2) e.ux, e.uy, e.uz = e.ux / l, e.uy / l, e.uz / l
							l = e.vx * e.ux + e.vy * e.uy + e.vz * e.uz e.vx, e.vy, e.vz = e.vx - e.ux * l, e.vy - e.uy * l, e.vz - e.uz * l
							l = sqrt(e.vx ^ 2 + e.vy ^ 2 + e.vz ^ 2) e.vx, e.vy, e.vz = e.vx / l, e.vy / l, e.vz / l
							e.ru, e.rv = max(o.ru * k, 1.5), max(o.rv * k, 1.5)
						else
							e.ux, e.uy, e.uz, e.vx, e.vy, e.vz = MB.CSG.Basis(f[1], f[2], f[3])
							e.ru = max(ext * k, 1.5) e.rv = e.ru
							if off * off > ext * ext * 0.8 then e.ru = nil end
						end
						if e.ru then
							local seed = cut.seed % 1000
							if cat == "wood" then -- fibres run up and down
								if abs(e.vz) < abs(e.uz) then e.turn = math.pi / 2 end
							else e.turn = seed / 1000 * 6.283 end
							if e.ru ~= e.rv and cat ~= "wood" then e.turn = 0 end
							e.tex = kind == 1 and (seed % 2 == 0 and "crack1" or "crack2") or kind
							e.alpha = cat == "tile" and 215 or 255
							e.rr = max(e.ru, e.rv)
							if kind == 1 and e.rr > 13 then e.tex = "crack3" end
							e.edge = e.tex == "crack3" and WIDE or SMALL
							e.r = e.rr * 0.5 / e.edge * 1.42
							e.mn, e.mx = { e.x - e.r, e.y - e.r, e.z - e.r }, { e.x + e.r, e.y + e.r, e.z + e.r }
							local black = sooty[cut.kind]
							if black and e.rr > 5 then
								local s = { b = b, i = i, f = f, o = o, x = e.x, y = e.y, z = e.z, turn = seed / 1000 * 6.283, tint = e.tint, tex = "soot", edge = SOOT, soot = black, alpha = black, rr = e.rr,
									ux = e.ux, uy = e.uy, uz = e.uz, vx = e.vx, vy = e.vy, vz = e.vz, ru = e.rr, rv = e.rr }
								s.r = s.rr * 0.5 / SOOT * 1.42
								s.mn, s.mx = { s.x - s.r, s.y - s.r, s.z - s.r }, { s.x + s.r, s.y + s.r, s.z + s.r }
								list[#list + 1] = s -- first, so the fresh chips lie on top of it
								again(s)
							end
							list[#list + 1] = e
							again(e)
						end
					end
				end
			end
		end
	end
	while #list > MOST do -- small ones go first
		local at = 1
		for i = 1, min(#list, 60) do if list[i].rr < 9 then at = i break end end
		local e = table.remove(list, at)
		clear(e)
		e.dead = true
	end
end

hook.Add("Think", "mb_cracks", function()
	if not job and #queue == 0 or not MB.World or MB.Building() or MB.Cutting() then return end
	stop = SysTime() + 0.002
	while (job or #queue > 0) and SysTime() < stop do
		if not job then
			local e = table.remove(queue, 1)
			e.queued = nil
			if not e.dead then job = coroutine.create(function() paint(e) if e.dead then clear(e) end end) end
		end
		if job then
			local ok, err = coroutine.resume(job)
			if not ok then ErrorNoHalt("[Procedural Damage] " .. tostring(err) .. "\n") end
			if not ok or coroutine.status(job) == "dead" then job = nil end
		end
	end
end)

function MB.DrawCracks(eye, fwd)
	if #list == 0 or not cvCracks:GetBool() then return end
	local open
	for _, e in ipairs(list) do
		if e.draws then
			local dx, dy, dz = e.x - eye.x, e.y - eye.y, e.z - eye.z
			if dx * fwd.x + dy * fwd.y + dz * fwd.z > -e.r and dx * dx + dy * dy + dz * dz < (500 + e.rr * 130) ^ 2 and dx * e.f[1] + dy * e.f[2] + dz * e.f[3] < 0 then
				if not open then open = true cam.PushModelMatrix(MB.Scaled(eye, 0.9997)) render.OverrideDepthEnable(true, false) end
				render.SetMaterial(e.mat)
				e.draws[1]:Draw()
			end
		end
	end
	if open then render.OverrideDepthEnable(false, false) cam.PopModelMatrix() end
end
