AddCSLuaFile()
SWEP.Base = "mb_base"
SWEP.PrintName = "Laser Cutter"
SWEP.Category = "Procedural Damage"
SWEP.Spawnable = true
SWEP.SlotPos = 9
SWEP.Instructions = "Hold the left button and draw: the beam cuts right through whatever you aim at. Close an outline and the piece drops out.\nReload changes the shape: freehand, straight line, box or circle. For those, press at one end, drag, and let go."
SWEP.ViewModel = "models/weapons/c_pistol.mdl"
SWEP.HoldType = "pistol"
SWEP.Kind, SWEP.PropKind = "laser", "torch"
SWEP.Radius, SWEP.Depth, SWEP.Strength, SWEP.Damage = 9, 26, 0.26, 4
SWEP.Delay, SWEP.Reach = 0.06, 220
SWEP.DamageType = DMG_BURN
SWEP.Parts = { { "models/props_silo/welding_torch.mdl", Vector(5, 1.6, -2), Angle(0, 0, 180), 0.9 } }
SWEP.UseHands = false
SWEP.ViewParts = { { "models/props_silo/welding_torch.mdl", Vector(20, -8, -7), Angle(0, 0, 0), 0.9 } }

local shapes = { "Freehand", "Straight line", "Box", "Circle" }
local FREE, LINE, BOX, CIRCLE = 1, 2, 3, 4
local MOST = 60 -- longest single cut

---- The path of the beam, worked out alike by the server (to cut) and the client (to show it) ----

-- Where the aim meets the surface the shape was started on.
local function onPlane(src, dir, a, n, reach)
	local v = dir:Dot(n)
	if v > -0.05 then return end
	local t = (a - src):Dot(n) / v
	if t > 0 and t < reach * 1.4 then return src + dir * t end
end

local function axes(n)
	local up = math.abs(n.z) < 0.8 and Vector(0, 0, 1) or Vector(1, 0, 0)
	up = (up - n * up:Dot(n)):GetNormalized()
	return n:Cross(up), up
end

-- The corners of a shape dragged from a to b.
local function outline(shape, a, b, n)
	if shape == LINE then return { a, b } end
	local u, v = axes(n)
	local d = b - a
	local x, y = d:Dot(u), d:Dot(v)
	if shape == BOX then return { a, a + u * x, a + u * x + v * y, a + v * y, a } end
	local r, out = math.sqrt(x * x + y * y), {}
	local count = math.Clamp(math.floor(r * 0.9), 10, 24)
	for i = 0, count do
		local w = i / count * math.pi * 2
		out[i + 1] = a + u * (math.cos(w) * r) + v * (math.sin(w) * r)
	end
	return out
end
SWEP.Outline = function(_, ...) return outline(...) end

--[[ Freehand. Points come in as fast as the game runs; straight stretches become one cut.
     s: the stroke so far. cut(a, b, n) is called for every stretch that is done. ]]
local function put(s, cut, to)
	if s.last:DistToSqr(to) > 0.25 then
		cut(s.last, to, s.n)
		s.segs = s.segs or {}
		s.segs[#s.segs + 1] = { s.last, to, s.n }
	end
	s.last, s.pts, s.at = to, {}, CurTime()
end

--[[ A line that stops a finger's width short of an edge, or of another line, leaves a strip nobody sees, and the piece hangs on it.
     So the open ends of a stroke are led on to whatever is that close. segs: its stretches. old: those of earlier strokes. ]]
local NEAR = 14
local function nearest(p, a, b)
	local d = b - a
	local l = d:LengthSqr()
	return l > 0 and a + d * math.Clamp((p - a):Dot(d) / l, 0, 1) or a
end
local function tidy(s, cut)
	local segs, old = s.segs, s.old or {}
	s.segs, s.old = nil, old
	if not segs or #segs == 0 then return end
	if MB.World and segs[1][1]:DistToSqr(segs[#segs][2]) > 0.25 then
		local foot, count = {}, #segs
		for tail = 0, 1 do
			local first = segs[tail == 1 and count or 1]
			local p, n = first[tail + 1], first[3]
			local best, to = NEAR, nil
			local function try(a, b, m)
				if m:Dot(n) < 0.98 or math.abs((a - p):Dot(n)) > 1 then return end
				local q = nearest(p, a, b)
				local d = q:Distance(p)
				if d < best then best, to = d, q end
			end
			for _, o in ipairs(old) do try(o[1], o[2], o[3]) end
			local gone = 0 -- its own line counts too, but not the bit right behind the end
			for i = 1, count do
				local o = segs[tail == 1 and count + 1 - i or i]
				if gone > 25 then try(o[1], o[2], o[3]) end
				gone = gone + o[1]:Distance(o[2])
			end
			local way = first[tail + 1] - first[2 - tail]
			way:Normalize()
			for d = 2, math.min(best, NEAR), 0.5 do -- an edge: nothing below any more, or something in the way. The slot itself reaches 1 further
				local a, b = p + way * d - n * 1.5, p + way * d + n * 1.5
				local wall = MB.SolidAt(b.x, b.y, b.z)
				if wall or not MB.SolidAt(a.x, a.y, a.z) then
					to = p + way * (d + 2)
					if wall then foot[#foot + 1] = { p + way * math.max(d - 1, 0), way } end
					break
				end
			end
			if to and to:DistToSqr(p) > 0.25 then cut(p, to, n) segs[#segs + 1] = { p, to, n, link = true } end
		end
		-- a doorway: both ends stop at the floor, but the wall often goes on below it. So along the floor as well.
		local a, b = foot[1], foot[2]
		if b and a[2]:Dot(b[2]) > 0.7 and math.abs((b[1] - a[1]):Dot(a[2])) < 6 and a[1]:DistToSqr(b[1]) > 4 then
			cut(a[1], b[1], segs[1][3])
			segs[#segs + 1] = { a[1], b[1], segs[1][3], link = true }
		end
	end
	for _, o in ipairs(segs) do old[#old + 1] = o end
	while #old > 400 do table.remove(old, 1) end
	if s.done then s.done(segs, old) end
end

local function follow(s, p, n, cut)
	if not s.n or n:Dot(s.n) < 0.98 or math.abs((p - s.start):Dot(s.n)) > 1 then -- another surface: a new stroke
		if s.n and #s.pts > 0 then put(s, cut, s.pts[#s.pts]) end
		tidy(s, cut)
		s.n, s.start, s.last, s.pts, s.long, s.at = n, p, p, {}, 0, CurTime()
		for _, e in ipairs(s.ends or {}) do if e:DistToSqr(p) < 25 then s.start, s.last = e, e break end end -- go on where an older cut stopped
		return
	end
	local prev = s.pts[#s.pts] or s.last
	local step = p:Distance(prev)
	if step < 0.4 then
		if #s.pts > 0 and CurTime() - s.at > 0.3 then put(s, cut, prev) end
		return
	end
	s.long = s.long + step
	if s.long > 40 and p:DistToSqr(s.start) < 36 then -- back at the beginning: close it
		put(s, cut, prev)
		put(s, cut, s.start)
		tidy(s, cut)
		s.long = 0
		return
	end
	-- does a straight line still do?
	local d = p - s.last
	local l = d:Length()
	local bend = l > MOST
	if l > 0.1 then
		d = d * (1 / l)
		for _, q in ipairs(s.pts) do
			local e = q - s.last
			if (e - d * e:Dot(d)):LengthSqr() > 0.6 then bend = true break end
		end
	end
	if bend and #s.pts > 0 then put(s, cut, prev) end
	s.pts[#s.pts + 1] = p
	if CurTime() - s.at > 0.3 and p:DistToSqr(s.last) > 9 then put(s, cut, p) end
end
local function finish(s, cut)
	if not s.n then return end
	if #s.pts > 0 then put(s, cut, s.pts[#s.pts]) end
	if s.long > 40 and s.last:DistToSqr(s.start) < 14 * 14 then put(s, cut, s.start) end
	if s.long < 0.5 then cut(s.last, s.last + axes(s.n) * 1.5, s.n) end -- just a tap
	tidy(s, cut)
	s.ends = { s.start, s.last }
	s.n = nil
end
SWEP.Follow = function(_, ...) return follow(...) end
SWEP.Finish = function(_, ...) return finish(...) end

function SWEP:Shape() return math.Clamp(self:GetNWInt("mbShape", 1), 1, #shapes) end
function SWEP:PrimaryAttack() end -- see Think

function SWEP:Reload()
	if CLIENT or (self.nextShape or 0) > CurTime() then return end
	self.nextShape = CurTime() + 0.35
	self:SetNWInt("mbShape", self:Shape() % #shapes + 1)
	self:EmitSound("buttons/lightswitch2.wav", 55, 140)
end

if SERVER then
	-- Shortest way between two stretches that lie on the same surface.
	local function apart(p, q)
		local best = math.huge
		for i = 1, 2 do best = math.min(best, nearest(p[i], q[1], q[2]):Distance(p[i]), nearest(q[i], p[1], p[2]):Distance(q[i])) end
		if best > 1.6 then -- crossing in the middle?
			local u, v = axes(p[3])
			local function side(a, b, c) local d, e = b - a, c - a return d:Dot(u) * e:Dot(v) - d:Dot(v) * e:Dot(u) end
			if side(p[1], p[2], q[1]) * side(p[1], p[2], q[2]) < 0 and side(q[1], q[2], p[1]) * side(q[1], q[2], p[2]) < 0 then return 0 end
		end
		return best
	end
	local function meets(pt, me, list)
		for _, o in ipairs(list) do if o ~= me and nearest(pt, o[1], o[2]):DistToSqr(pt) < 2.6 then return true end end
		return false
	end

	--[[ The stretches that make up the closed outline a new stroke belongs to, if it is closed. ]]
	local function loop(segs, old)
		local n, on = segs[1][3], {}
		for _, o in ipairs(old) do if o[3]:Dot(n) > 0.98 and math.abs((o[1] - segs[1][1]):Dot(n)) < 1.5 then on[#on + 1] = o end end
		local set, list = {}, {}
		for _, o in ipairs(segs) do set[o] = true list[#list + 1] = o end
		local at = 1
		while list[at] do -- everything it hangs together with
			for _, o in ipairs(on) do if not set[o] and apart(list[at], o) < 1.6 then set[o] = true list[#list + 1] = o end end
			at = at + 1
		end
		local again = true
		while again do -- loose ends lead nowhere
			again = false
			for i = #list, 1, -1 do
				local o = list[i]
				local a, b = meets(o[1], o, list), meets(o[2], o, list)
				local cross = 0
				if not (a and b) then for _, k in ipairs(list) do if k ~= o and apart(o, k) < 1.6 then cross = cross + 1 end end end
				if not (a and b) and cross < 2 then table.remove(list, i) again = true end
			end
		end
		return #list > 1 and list or nil
	end

	-- Where a wall is too thick to cut through, the back of the piece is cut as well: thin strips behind the outline, across it.
	local function back(list, deep, cut)
		local n, org = list[1][3], list[1][1]
		local u, v = axes(n)
		local lines, lo, hi = {}, math.huge, -math.huge
		for _, o in ipairs(list) do
			local a, b = o[1] - org, o[2] - org
			local l = { a:Dot(u), a:Dot(v), b:Dot(u), b:Dot(v) }
			lines[#lines + 1] = l
			lo, hi = math.min(lo, l[2], l[4]), math.max(hi, l[2], l[4])
		end
		local count = math.Clamp(math.ceil((hi - lo) / 14), 1, 10)
		local h = (hi - lo) / count
		for i = 1, count do
			local v0, v1 = lo + (i - 1) * h, lo + i * h
			local left, right = math.huge, -math.huge
			for _, l in ipairs(lines) do
				local x0, y0, x1, y1 = l[1], l[2], l[3], l[4]
				if math.max(y0, y1) >= v0 and math.min(y0, y1) <= v1 then
					for _, y in ipairs({ y0, y1, v0, v1 }) do
						if y >= v0 and y <= v1 and y >= math.min(y0, y1) and y <= math.max(y0, y1) then
							local x = math.abs(y1 - y0) < 1e-3 and x0 or x0 + (x1 - x0) * (y - y0) / (y1 - y0)
							left, right = math.min(left, x), math.max(right, x)
							if math.abs(y1 - y0) < 1e-3 then left, right = math.min(left, x1), math.max(right, x1) end
						end
					end
				end
			end
			while left < right do
				local far = math.min(right, left + 290)
				local p = org - n * deep + u * (left - 0.5)
				cut(p + v * v0, p + v * v1, -u, far - left - 7) -- the cut itself adds 8
				left = far
			end
		end
	end
	SWEP.Loop, SWEP.Back = function(_, ...) return loop(...) end, function(_, ...) return back(...) end

	local function noise(self, on)
		if on then
			if not self.hum then self.hum = CreateSound(self, "ambient/energy/electric_loop.wav") end
			if not self.hum:IsPlaying() then self.hum:PlayEx(0.55, 130) end
		elseif self.hum and self.hum:IsPlaying() then self.hum:FadeOut(0.15) end
	end

	function SWEP:Think()
		local o = self:GetOwner()
		if not IsValid(o) or not o:IsPlayer() then return end
		local now = CurTime()
		local down = o:KeyDown(IN_ATTACK) and o:Alive()
		local function cut(a, b, n)
			local len = a:Distance(b)
			local parts = math.max(math.ceil(len / MOST), 1)
			for i = 1, parts do
				local p, q = LerpVector((i - 1) / parts, a, b), LerpVector(i / parts, a, b)
				local deep, solid = MB.LaserDeep(p, q, n)
				self.todo[#self.todo + 1] = { p, q, n, deep }
				if solid then self.thick = CurTime() end
			end
		end
		self.todo, self.stroke = self.todo or {}, self.stroke or {}
		self.stroke.done = function(segs, old) -- a stroke has ended: now what it cut out comes loose, all of it at once
			local todo = self.todo
			if self.thick and CurTime() - self.thick < 60 then
				local list = loop(segs, old)
				if list then
					local last = table.remove(todo)
					back(list, MB.LaserBack, function(a, b, n, deep) todo[#todo + 1] = { a, b, n, deep } end)
					todo[#todo + 1] = last
					self.thick = nil
				end
			end
			if #todo > 0 then todo[#todo].last = true end
		end
		noise(self, down or #self.todo > 0)
		if down ~= self:GetNW2Bool("mbOn") then self:SetNW2Bool("mbOn", down) end -- so that others see the beam
		-- shapes are cut stretch after stretch, as a machine would
		if #self.todo > 0 and (#self.todo > 1 or self.todo[1].last) and (self.nextCut or 0) <= now then -- the newest waits: it may turn out to be the last
			self.nextCut = now + 0.03
			local c = table.remove(self.todo, 1)
			MB.LaserCut(c[1], c[2], c[3], o, c[4], not c.last)
		end
		local shape = self:Shape()
		if down then
			local src, dir = o:GetShootPos(), o:GetAimVector()
			local tr = self:Aim()
			if (self.nextHit or 0) <= now then -- props, doors, bars
				self.nextHit = now + self.Delay
				if IsValid(tr.Entity) then self:Strike(self.Strength, true)
				elseif MB.World and shape == FREE then
					local bar = MB.BarAt(src, dir, tr.Hit and src:Distance(tr.HitPos) + 1 or self.Reach, 1.5)
					if bar then MB.BarHit(bar, "laser", self.Strength, dir, o) end
				end
			end
			local wall = tr.HitWorld and not tr.HitSky
			if shape == FREE then
				if wall then follow(self.stroke, tr.HitPos, tr.HitNormal, cut) elseif self.stroke.n then finish(self.stroke, cut) end
			elseif not self.from and not self.held and wall then self.from, self.fromN, self.fromShape = tr.HitPos, tr.HitNormal, shape end
			if self.from then self.to = onPlane(src, dir, self.from, self.fromN, self.Reach) or self.to end
		else
			if self.stroke.n then finish(self.stroke, cut) end
			if self.from and self.to and self.from:DistToSqr(self.to) > 9 then
				local pts = outline(self.fromShape, self.from, self.to, self.fromN)
				for i = 2, #pts do if pts[i]:DistToSqr(pts[i - 1]) > 0.25 then
					cut(pts[i - 1], pts[i], self.fromN)
					self.stroke.segs = self.stroke.segs or {}
					table.insert(self.stroke.segs, { pts[i - 1], pts[i], self.fromN })
				end end
				tidy(self.stroke, cut)
			end
			self.from, self.to = nil, nil
		end
		if not down and not self.stroke.n and not self.from and #self.todo > 0 then self.todo[#self.todo].last = true end
		self.held = down
		self:NextThink(now)
		return true
	end
	function SWEP:Drop()
		local todo = self.todo or {}
		if #todo > 0 then todo[#todo].last = true end
		for _, c in ipairs(todo) do MB.LaserCut(c[1], c[2], c[3], self:GetOwner(), c[4], not c.last) end
		self.todo = {}
		noise(self, false) self:SetNW2Bool("mbOn", false) self.stroke, self.from, self.to, self.held = {}, nil, nil, nil end
	function SWEP:Holster() self:Drop() return true end
	function SWEP:OnRemove() if self.hum then self.hum:Stop() end end
	function SWEP:OnDrop() self:Drop() end
	return
end

function SWEP:OnRemove() self:Clean() end

local glow, beam = Material("sprites/light_glow02_add"), Material("sprites/physbeama")
local purple, core, faint = Color(165, 35, 255), Color(235, 210, 255), Color(175, 65, 255, 170)
local mine = {} -- what I am drawing right now
local pressed = false
hook.Add("CreateMove", "mb_torch", function(cmd) pressed = cmd:KeyDown(IN_ATTACK) end)

hook.Add("PostDrawTranslucentRenderables", "mb_torch", function(d, s, s3)
	if d or s or s3 then return end
	local me = LocalPlayer()
	for _, p in player.Iterator() do
		local w = p:GetActiveWeapon()
		if IsValid(w) and w:GetClass() == "mb_torch" and p:Alive() then
			local down = w:GetNW2Bool("mbOn")
			if p == me then down = pressed end
			local tr = w:Aim()
			local own = p == me and not p:ShouldDrawLocalPlayer()
			local eye, ang = p:EyePos(), p:EyeAngles()
			if own then -- the outline that is about to be cut
				local shape = w:Shape()
				if down and shape ~= FREE then
					if not mine.a and tr.HitWorld and not mine.down then mine.a, mine.n = tr.HitPos, tr.HitNormal end
					if mine.a then
						local b = onPlane(p:GetShootPos(), p:GetAimVector(), mine.a, mine.n, w.Reach)
						if b then
							local pts = outline(shape, mine.a, b, mine.n)
							render.SetMaterial(beam)
							for i = 2, #pts do render.DrawBeam(pts[i - 1] + mine.n * 0.3, pts[i] + mine.n * 0.3, 1.4, 0, 1, faint) end
						end
					end
				else mine.a = nil end
				if down and shape == FREE and tr.HitWorld then
					-- until the server's cut arrives, the last bit is shown as a line
					mine.trail = mine.trail or {}
					local t = mine.trail
					if #t == 0 or t[#t].p:DistToSqr(tr.HitPos) > 1 then t[#t + 1] = { p = tr.HitPos, n = tr.HitNormal, t = CurTime() } end
				end
				local t = mine.trail
				if t then
					while t[1] and CurTime() - t[1].t > 0.6 do table.remove(t, 1) end
					render.SetMaterial(beam)
					for i = 2, #t do if t[i].p:DistToSqr(t[i - 1].p) < 900 and t[i].t - t[i - 1].t < 0.15 then render.DrawBeam(t[i - 1].p + t[i].n * 0.3, t[i].p + t[i].n * 0.3, 2, 0, 1, purple) end end
				end
				mine.down = down
			end
			if down then
				local from = own and eye + ang:Forward() * 22 + ang:Right() * 8 - ang:Up() * 6 or p:GetShootPos() + p:GetAimVector() * 24 + p:GetRight() * 5 - p:GetUp() * 6
				render.SetMaterial(beam)
				render.DrawBeam(from, tr.HitPos, math.Rand(2.2, 3.4), 0, 1, purple)
				render.DrawBeam(from, tr.HitPos, 0.8, 0, 1, core)
				render.SetMaterial(glow)
				render.DrawSprite(from, 5, 5, purple)
				if tr.Hit then
					local at, size = tr.HitPos + tr.HitNormal, math.Rand(12, 22)
					render.DrawSprite(at, size, size, purple)
					render.DrawSprite(at, size * 0.4, size * 0.4, core)
					local l = DynamicLight(p:EntIndex())
					if l then l.pos, l.r, l.g, l.b, l.brightness, l.decay, l.size, l.dietime = tr.HitPos + tr.HitNormal * 6, 150, 50, 255, 2, 1000, 140, CurTime() + 0.1 end
					if (w.nextSpark or 0) < CurTime() then
						w.nextSpark = CurTime() + 0.05
						local e = EffectData()
						e:SetOrigin(tr.HitPos) e:SetNormal(tr.HitNormal) e:SetMagnitude(1) e:SetScale(1) e:SetRadius(2)
						util.Effect("Sparks", e, true, true)
					end
				end
			end
		end
	end
end)

function SWEP:DrawHUD()
	local x, y = ScrW() / 2, ScrH() / 2 + 34
	draw.SimpleTextOutlined("Laser: " .. shapes[self:Shape()], "Trebuchet18", x, y, Color(205, 150, 255), TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP, 1, Color(0, 0, 0, 160))
	draw.SimpleTextOutlined("Reload: other shape", "Trebuchet18", x, y + 18, Color(220, 220, 220, 170), TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP, 1, Color(0, 0, 0, 120))
end
