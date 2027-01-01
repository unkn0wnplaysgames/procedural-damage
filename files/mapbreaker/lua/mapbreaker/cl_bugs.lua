--[[ What lives in the ground: dig into earth and there are worms in it, beetles and ants run for cover, a fat grub or two,
     torn roots. After a while they have dug themselves in again. ]]
local rand, min, max, floor, sin, cos = math.Rand, math.min, math.max, math.floor, math.sin, math.cos
local cv = CreateClientConVar("mb_bugs", "1", true, false, "Worms, bugs and roots in dug up earth", 0, 1)
local MOST, ROOTS = 44, 70
local list, roots, waiting = {}, {}, {}
local mats = {}
local function mat(n) mats[n] = mats[n] or Material("mapbreaker/bug_" .. n) return mats[n] end

local tools = { pick = true, shovel = true, sledge = true, drill = true, blast = true, breach = true, smash = true, fail = true }

-- How light it is at a hole. The map knows no light where there used to be ground.
local function light(p, c)
	local l = render.GetLightColor(p)
	local r, g, b = MB.Gamma(l.x), MB.Gamma(l.y), MB.Gamma(l.z)
	if r + g + b < 0.12 and c then local L = MB.CutLight(c).a r, g, b = max(r, L[1] * 0.8), max(g, L[2] * 0.8), max(b, L[3] * 0.8) end
	return { min(max(r, 0.05), 1), min(max(g, 0.05), 1), min(max(b, 0.05), 1) }
end

-- Bare earth near a point: place and direction, or nothing.
local function ground(x, y, z, dx, dy, dz, far)
	local f, nx, ny, nz, stuck, _, b = MB.Sweep(x, y, z, x + dx * far, y + dy * far, z + dz * far)
	if f < 1 and not stuck and b and not b.sky and MB.Cat(MB.World, b) == "dirt" then return Vector(x + dx * far * f, y + dy * far * f, z + dz * far * f), Vector(nx, ny, nz), b end
end

-- Is this place where there used to be something? Only what was dug up shows its inhabitants, a lawn doesn't.
local function fresh(p, n) local q = p + n * 1.5 return MB.GoneAt(q.x, q.y, q.z, 0.5) ~= nil end

local function settle(c)
	local o = Vector(c.x, c.y, c.z)
	local dir = Vector(c.dx, c.dy, c.dz)
	local from
	for _, k in ipairs({ 0.35, 0.1, -0.1 }) do
		local p = o + dir * (c.depth * k)
		if not MB.SolidAt(p.x, p.y, p.z) and MB.GoneAt(p.x, p.y, p.z, 1) then from = p break end
	end
	if not from then return end
	local big = c.r > 40
	local want = big and math.random(4, 7) or c.r > 12 and math.random(1, 3) or math.random(0, 2)
	local wantRoots = big and 6 or math.random(0, 2)
	local reach = max(c.r, c.depth) * 2 + 10
	local L
	for _ = 1, 26 do
		if want + wantRoots <= 0 then break end
		local d = VectorRand():GetNormalized()
		local p, n = ground(from.x, from.y, from.z, d.x, d.y, d.z, reach)
		if p and fresh(p, n) then
			L = L or light(from, c)
			if wantRoots > 0 and n.z < 0.5 and math.random() < 0.5 then
				wantRoots = wantRoots - 1
				if #roots >= ROOTS then table.remove(roots, 1) end
				local r = { p = p, n = n, L = L, pts = {}, w = rand(0.15, 0.5) }
				local at, go = p - n * 0.5, n * rand(0.6, 1.2) + VectorRand() * 0.6
				local len = rand(3, 9)
				for i = 1, 6 do
					r.pts[i] = at
					at = at + go:GetNormalized() * len / 5
					go = go + VectorRand() * 0.35 - Vector(0, 0, 0.3)
				end
				roots[#roots + 1] = r
			elseif want > 0 then
				want = want - 1
				if #list >= MOST then table.remove(list, 1) end
				local k = math.random()
				local kind = k < 0.48 and "worm" or k < 0.66 and "beetle" or k < 0.82 and "ant" or k < 0.92 and "louse" or "grub"
				local now = CurTime()
				for i = 1, kind == "ant" and 3 or 1 do
					list[#list + 1] = { kind = kind, p = p, n = n, L = L, c = c, born = now + rand(0.1, 0.9), die = now + rand(16, 34), dir = d:Cross(n):GetNormalized(), seed = rand(0, 90),
						size = kind == "worm" and rand(6, 11) or kind == "beetle" and rand(1.3, 2) or kind == "ant" and rand(0.7, 0.95) or kind == "louse" and rand(0.9, 1.3) or rand(1.5, 2.1),
						speed = kind == "beetle" and rand(5, 11) or kind == "ant" and rand(9, 16) or kind == "louse" and rand(2, 4) or 0, look = 0 }
				end
			end
		end
	end
end

-- Called for every new hole whose ground came out.
function MB.Bugs(c)
	if not cv:GetBool() or not tools[c.kind] or c.r < 7 then return end
	if #waiting < 12 then waiting[#waiting + 1] = c end
end
function MB.ClearBugs() list, roots, waiting = {}, {}, {} end
function MB.BugCount() return #list, #roots end

-- Crawls along the surface, over bumps and round corners.
local function crawl(b, dt)
	b.look = b.look - dt
	if b.look > 0 then b.p = b.p + b.dir * b.speed * dt return end
	b.look = 0.09
	local p, n = b.p, b.n
	local wall, wn = ground(p.x + n.x * 0.6, p.y + n.y * 0.6, p.z + n.z * 0.6, b.dir.x, b.dir.y, b.dir.z, 1.6)
	if wall then b.p, b.n = wall, wn else
		local q = p + n * 2
		local at, an = ground(q.x, q.y, q.z, -n.x, -n.y, -n.z, 6)
		if at and fresh(at, an) then b.p, b.n, b.good = at, an, at else -- nothing under its feet
			b.p = b.good or p
			b.dir = -b.dir
			b.lost = (b.lost or 0) + 1
			if b.lost > 12 then b.die = min(b.die, CurTime() + 0.8) end
		end
	end
	b.dir = b.dir + VectorRand() * 0.35
	b.dir = (b.dir - b.n * b.dir:Dot(b.n)):GetNormalized()
	if b.dir:LengthSqr() < 0.5 then b.dir = b.n:Angle():Right() end
end

hook.Add("Think", "mb_bugs", function()
	if not MB.World or #list + #waiting == 0 then return end
	local c = table.remove(waiting, 1)
	if c then settle(c) end
	local now, dt = CurTime(), min(FrameTime(), 0.05)
	local eye = EyePos()
	for i = #list, 1, -1 do
		local b = list[i]
		if now > b.die then table.remove(list, i)
		elseif now > b.born and b.p:DistToSqr(eye) < 700 * 700 then
			if b.speed > 0 then crawl(b, dt)
			elseif (b.test or 0) < now then -- the ground it sits in may be dug away
				b.test = now + 0.4
				local q = b.p - b.n
				if not MB.SolidAt(q.x, q.y, q.z) then table.remove(list, i) end
			end
		end
	end
end)

local WHITE = Color(255, 255, 255)
local function tone(L, k, a) WHITE.r, WHITE.g, WHITE.b, WHITE.a = 255 * L[1] * k, 255 * L[2] * k, 255 * L[3] * k, a or 255 return WHITE end

hook.Add("PostDrawOpaqueRenderables", "mb_bugs", function(depth, _, sky3d)
	if depth or sky3d or MB.Peeking() or #list + #roots == 0 or not cv:GetBool() then return end
	local eye, fwd = EyePos(), EyeVector()
	local now = CurTime()
	local open
	local function see(p, far)
		local d = p - eye
		if d:Dot(fwd) < -8 or d:LengthSqr() > far * far then return false end
		if not open then open = true cam.PushModelMatrix(MB.Scaled(eye, 0.9985)) end
		return true
	end
	if #roots > 0 then
		render.SetColorMaterial()
		for _, r in ipairs(roots) do
			if see(r.p, 500) then
				local C = Color(120 * r.L[1], 92 * r.L[2], 62 * r.L[3])
				for i = 1, 5 do render.DrawBeam(r.pts[i], r.pts[i + 1], r.w * (1.15 - i * 0.18), 0, 1, C) end
			end
		end
	end
	for _, b in ipairs(list) do
		if now > b.born and see(b.p, 600) then
			-- comes out, and goes back in at the end
			local out = min((now - b.born) / 2, (b.die - now) / 2, 1)
			if b.kind == "worm" then
				local side = b.dir
				local up = b.n:Cross(side)
				local n = 9
				render.SetMaterial(mat("worm"))
				render.StartBeam(n)
				local len = b.size * out
				for i = 0, n - 1 do
					local s = i / (n - 1)
					-- one end stays in the ground, the rest hangs out and feels about
					local w = s * len
					local a = now * 1.7 + b.seed - s * 4.5
					local p = b.p - b.n * 0.5 + b.n * (sin(min(s * 2.2, 1.57)) * b.size * 0.22 * out) + side * (w * 0.75 + sin(a * 0.7) * s * 0.8) + up * (sin(a) * s * b.size * 0.16)
					p.z = p.z - s * s * len * 0.25 * (1 - math.abs(b.n.z))
					local thick = 0.55 * (s < 0.85 and 1 or 1 - (s - 0.85) * 4)
					render.AddBeam(p, thick, s, tone(b.L, 1))
				end
				render.EndBeam()
			else
				local wide = b.size * out
				local n = b.n
				local f = b.dir
				local r = f:Cross(n)
				local p = b.p + n * 0.25
				if b.kind == "grub" then -- curls and uncurls a little
					local a = sin(now * 1.3 + b.seed) * 0.25
					f = f * cos(a) + r * sin(a)
					r = f:Cross(n)
					p = p + n * 0.3
				end
				local u0, u1 = 0, 1
				if b.kind ~= "grub" then u0 = floor(now * b.speed * 1.6 + b.seed) % 2 * 0.5 u1 = u0 + 0.5 end
				render.SetMaterial(mat(b.kind))
				local C = tone(b.L, 1)
				mesh.Begin(MATERIAL_QUADS, 1)
				for i = 1, 4 do
					local x, y = (i == 2 or i == 3) and 1 or -1, i >= 3 and -1 or 1
					mesh.Position(p + r * (x * wide) + f * (y * wide))
					mesh.TexCoord(0, x > 0 and u1 or u0, y > 0 and 0 or 1)
					mesh.Color(C.r, C.g, C.b, 255)
					mesh.AdvanceVertex()
				end
				mesh.End()
			end
		end
	end
	if open then cam.PopModelMatrix() end
end)
