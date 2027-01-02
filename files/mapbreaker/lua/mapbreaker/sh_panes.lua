--[[ Mirrors, windows and glass doors that are things of their own and no part of the map: gm_construct's mirror is one.
     Each hit leaves cracks, and when it has had enough the whole pane comes down in shards. Mending the map puts it back. ]]
local min, max, rand = math.min, math.max, math.Rand
local brushy = { func_brush = true, func_wall = true, func_wall_toggle = true, func_lod = true, func_movelinear = true, func_door = true, func_door_rotating = true, func_illusionary = false }

-- Is this thing a sheet of glass? More than half of what can be seen of it has to be.
function MB.IsPane(e)
	if e.mbIsPane ~= nil then return e.mbIsPane end
	local c = e:GetClass()
	if c == "func_reflective_glass" then e.mbIsPane = true return true end
	if not brushy[c] then e.mbIsPane = false return false end
	local glass, all = 0, 0
	for _, s in ipairs(e:GetBrushSurfaces() or {}) do
		local m = s:GetMaterial()
		local name = m and m:GetName():lower() or ""
		if not s:IsNoDraw() and not name:find("tools/", 1, true) then
			local v, a = s:GetVertices(), 0
			for i = 3, #v do a = a + (v[i - 1] - v[1]):Cross(v[i] - v[1]):Length() end
			all = all + a
			if MB.Categorise(name) == "glass" then glass = glass + a end
		end
	end
	e.mbIsPane = all > 0 and glass > all * 0.5
	return e.mbIsPane
end

local CRACK, BREAK, MEND, MENDALL = 0, 1, 2, 3

if SERVER then
	util.AddNetworkString("mb_pane")

	local function prepare(e)
		if not IsValid(e) or not MB.IsPane(e) then return end
		-- "tell me about damage, but never die of it", so that other weapons can break it as well
		if (e:GetInternalVariable("m_takedamage") or 0) == 0 then e:SetSaveValue("m_takedamage", 1) end
	end
	local function all()
		for _, e in ents.Iterator() do prepare(e) end
	end
	hook.Add("InitPostEntity", "mb_panes", all)
	timer.Simple(5, all)
	hook.Add("OnEntityCreated", "mb_panes", function(e)
		if IsValid(e) and (brushy[e:GetClass()] or e:GetClass() == "func_reflective_glass") then timer.Simple(0, function() prepare(e) end) end
	end)

	local function toughness(e)
		local s = e:OBBMaxs() - e:OBBMins()
		local thin = min(s.x, s.y, s.z)
		local area = s.x * s.y * s.z / max(thin, 1)
		return math.Clamp(30 + area / 3000, 35, 120)
	end

	local function sendCrack(e, h, ply)
		net.Start("mb_pane")
		net.WriteUInt(CRACK, 2) net.WriteUInt(e:EntIndex(), 13) net.WriteVector(h[1]) net.WriteFloat(h[2]) net.WriteUInt(h[3], 16) net.WriteBool(ply ~= nil)
		if ply then net.Send(ply) else net.Broadcast() end
	end

	function MB.BreakPane(e, pos, dir, power)
		if e.mbShattered then return end
		e.mbShattered, e.mbCracks = true, nil
		net.Start("mb_pane")
		net.WriteUInt(BREAK, 2) net.WriteUInt(e:EntIndex(), 13)
		net.WriteVector(e:OBBMins()) net.WriteVector(e:OBBMaxs()) net.WriteVector(e:GetPos()) net.WriteAngle(e:GetAngles())
		net.WriteVector(pos) net.WriteVector(dir) net.WriteFloat(power or 1) net.WriteBool(e:GetClass() == "func_reflective_glass")
		net.Broadcast()
		e:SetNoDraw(true) e:SetNotSolid(true)
		local ph = e:GetPhysicsObject()
		if IsValid(ph) then ph:EnableCollisions(false) end
	end

	-- hurt: in points of damage
	function MB.PaneHit(e, pos, dir, hurt)
		if not MB.cvOn:GetBool() or e.mbShattered or hurt <= 0 then return end
		e.mbHurt = (e.mbHurt or 0) + hurt
		if e.mbHurt >= toughness(e) then return MB.BreakPane(e, pos, dir, math.Clamp(hurt / 40, 0.5, 3)) end
		e.mbCracks = e.mbCracks or {}
		if (e.mbCrackAt or 0) > CurTime() or #e.mbCracks >= 24 then return end -- the laser hits it all the time
		e.mbCrackAt = CurTime() + 0.06
		local h = { e:WorldToLocal(pos), math.Clamp(hurt * 0.9, 7, 60), math.random(1, 65535) }
		e.mbCracks[#e.mbCracks + 1] = h
		sendCrack(e, h)
	end

	hook.Add("EntityTakeDamage", "mb_panes", function(e, d)
		if not e.mbIsPane then return end
		e.mbToldAt = CurTime()
		local cv = d:IsBulletDamage() and MB.cvBullets or d:IsDamageType(DMG_CRUSH) and MB.cvProps or d:IsDamageType(DMG_CLUB) and MB.cvTools
		if cv and not cv:GetBool() then return end
		local pos, f = d:GetDamagePosition(), d:GetDamageForce()
		if pos:IsZero() then pos = e:WorldSpaceCenter() end
		pos = e:NearestPoint(pos)
		MB.PaneHit(e, pos, f:LengthSqr() > 0 and f:GetNormalized() or vector_up, d:GetDamage() * (d:IsExplosionDamage() and 2 or d:IsDamageType(DMG_CLUB) and 2.5 or 1))
		return true
	end)
	-- Bullets the engine didn't tell about
	function MB.PaneBullet(e, pos, dir, dmg)
		if not MB.IsPane(e) or not MB.cvBullets:GetBool() or (e.mbToldAt or -1) > CurTime() - 0.05 then return end
		MB.PaneHit(e, pos, dir, dmg)
	end
	-- Something heavy thrown against it
	function MB.PaneCrash(e, speed, mass, pos, dir)
		if not MB.IsPane(e) or speed < 150 then return end
		MB.PaneHit(e, pos, dir, min(mass, 300) * speed / 400)
	end

	function MB.MendPanes(pos, r)
		for _, e in ents.Iterator() do
			if (e.mbShattered or e.mbHurt) and (not pos or e:NearestPoint(pos):DistToSqr(pos) < r * r) then
				if e.mbShattered then
					e:SetNoDraw(false) e:SetNotSolid(false)
					local ph = e:GetPhysicsObject()
					if IsValid(ph) then ph:EnableCollisions(true) end
				end
				e.mbShattered, e.mbHurt, e.mbCracks = nil, nil, nil
				net.Start("mb_pane") net.WriteUInt(MEND, 2) net.WriteUInt(e:EntIndex(), 13) net.Broadcast()
			end
		end
	end
	hook.Add("PostCleanupMap", "mb_panes", function() -- these are new ones now
		all()
		net.Start("mb_pane") net.WriteUInt(MENDALL, 2) net.Broadcast()
	end)
	-- for somebody who has just joined
	function MB.SendPanes(ply)
		for _, e in ents.Iterator() do for _, h in ipairs(e.mbCracks or {}) do sendCrack(e, h, ply) end end
	end
	return
end

---- What it looks like ----

local lines = CreateMaterial("mb_panecrack", "UnlitGeneric", { ["$basetexture"] = "color/white", ["$vertexcolor"] = 1, ["$vertexalpha"] = 1, ["$translucent"] = 1, ["$nocull"] = 1 })
local shine = CreateMaterial("mb_shard", "UnlitGeneric", { ["$basetexture"] = "color/white", ["$vertexcolor"] = 1, ["$vertexalpha"] = 1, ["$translucent"] = 1, ["$nocull"] = 1, ["$envmap"] = "env_cubemap", ["$envmaptint"] = "[.35 .38 .4]" })
local panes, falls = {}, {}

-- Which way a box is thin, and the two other ways.
local function flatness(lo, hi)
	local s = hi - lo
	if s.x <= s.y and s.x <= s.z then return 1, 2, 3 elseif s.y <= s.z then return 2, 1, 3 end
	return 3, 1, 2
end

--[[ Cracks run out from the hit in jagged lines, and rings join them up. Given as thin strips, in the space of the pane:
     { x, y, x, y, width } each. ]]
function MB.PaneCracks(px, py, size, seed, x0, y0, x1, y1)
	local R = MB.Random(seed)
	local out, rays = {}, {}
	local n = math.floor(R(8, 14))
	local turn = R(0, 6.28)
	local function strip(ax, ay, bx, by, w)
		if ax < x0 or ax > x1 or ay < y0 or ay > y1 then return false end
		local inside = true
		-- ends at the edge of the pane
		local t = 1
		if bx > x1 then t = min(t, (x1 - ax) / (bx - ax)) elseif bx < x0 then t = min(t, (x0 - ax) / (bx - ax)) end
		if by > y1 then t = min(t, (y1 - ay) / (by - ay)) elseif by < y0 then t = min(t, (y0 - ay) / (by - ay)) end
		if t < 1 then bx, by, inside = ax + (bx - ax) * t, ay + (by - ay) * t, false end
		out[#out + 1] = { ax, ay, bx, by, w }
		return inside
	end
	for i = 1, n do
		local a = turn + (i + R(-0.3, 0.3)) / n * 6.2832
		local far, x, y, ray = size * R(0.6, 2), px, py, {}
		local steps = math.ceil(4 + R() * 3)
		for k = 1, steps do
			a = a + R(-0.22, 0.22)
			local l = far / steps
			local bx, by = x + math.cos(a) * l, y + math.sin(a) * l
			if not strip(x, y, bx, by, max(0.5 * (1 - k / (steps + 1)) * (size / 30) ^ 0.5, 0.12)) then break end
			x, y = bx, by
			ray[k] = { x, y }
		end
		rays[i] = ray
	end
	for k = 1, 3 do
		for i = 1, n do
			local a, b = rays[i][k], rays[i % n + 1][k]
			if a and b and R() < 0.85 - k * 0.15 then strip(a[1], a[2], b[1], b[2], 0.16) end
		end
	end
	return out
end

-- Cuts a pane up into shards: three- and four-cornered bits, smaller near the hit.
function MB.PaneShards(x0, y0, x1, y1, seed, most)
	local R = MB.Random(seed)
	local w, h = x1 - x0, y1 - y0
	local cell = max(math.sqrt(w * h / most), 5)
	local nx, ny = max(math.Round(w / cell), 1), max(math.Round(h / cell), 1)
	local P = {}
	for i = 0, nx do
		P[i] = {}
		for j = 0, ny do
			P[i][j] = { x0 + w * (i + (i > 0 and i < nx and R(-0.24, 0.24) or 0)) / nx, y0 + h * (j + (j > 0 and j < ny and R(-0.24, 0.24) or 0)) / ny }
		end
	end
	local out = {}
	for i = 1, nx do for j = 1, ny do
		local a, b, c, d = P[i - 1][j - 1], P[i][j - 1], P[i][j], P[i - 1][j]
		if R() < 0.5 then out[#out + 1] = { a, b, c } out[#out + 1] = { a, c, d } else out[#out + 1] = { a, b, d } out[#out + 1] = { b, c, d } end
	end end
	return out
end

local function addCrack(id, at, size, seed)
	local e = Entity(id)
	if not IsValid(e) then return end
	local p = panes[id]
	if not p then p = { e = e, tris = {} } panes[id] = p end
	local lo, hi = e:OBBMins(), e:OBBMaxs()
	local t, u, v = flatness(lo, hi)
	for _, side in ipairs({ lo[t] - 0.15, hi[t] + 0.15 }) do -- glass shows them on both sides
		for _, s in ipairs(MB.PaneCracks(at[u], at[v], size, seed, lo[u], lo[v], hi[u], hi[v])) do
			local dx, dy = s[3] - s[1], s[4] - s[2]
			local l = max(math.sqrt(dx * dx + dy * dy), 0.01)
			local ox, oy = -dy / l * s[5], dx / l * s[5]
			local function point(x, y) local q = Vector() q[t], q[u], q[v] = side, x, y return { pos = q, color = Color(235, 245, 250, 210), u = 0, v = 0 } end
			local a, b, c = point(s[1] - ox, s[2] - oy), point(s[1] + ox, s[2] + oy), point(s[3], s[4])
			p.tris[#p.tris + 1] = a p.tris[#p.tris + 1] = b p.tris[#p.tris + 1] = c
		end
	end
	if p.mesh then p.mesh:Destroy() end
	p.mesh = Mesh(lines)
	p.mesh:BuildFromTriangles(p.tris)
end

local function forget(id)
	local p = panes[id]
	if p and p.mesh then p.mesh:Destroy() end
	panes[id] = nil
end

local function comeDown(lo, hi, pos, ang, from, dir, power, mirror)
	local t, u, v = flatness(lo, hi)
	local mid = (lo[t] + hi[t]) / 2
	local near = max(EyePos():Distance(from), 1)
	if near > 7000 then return end
	local L = MB.PaneShards(lo[u], lo[v], hi[u], hi[v], math.random(1, 99999), near < 2500 and 110 or 50)
	local shards = {}
	local now = CurTime()
	for _, s in ipairs(L) do
		local cx, cy, k = 0, 0, #s
		for _, q in ipairs(s) do cx, cy = cx + q[1] / k, cy + q[2] / k end
		local c = Vector() c[t], c[u], c[v] = mid, cx, cy
		local pts = {}
		for i, q in ipairs(s) do local o = Vector() o[u], o[v] = (q[1] - cx) * 0.98, (q[2] - cy) * 0.98 o:Rotate(ang) pts[i] = o end
		c = LocalToWorld(c, angle_zero, pos, ang)
		local d = c:Distance(from)
		local push = max(1 - d / 160, 0) * power
		local tr = util.TraceLine({ start = c + dir * 2, endpos = c + dir * (2 + push * 40) - Vector(0, 0, 3000), mask = MASK_SOLID_BRUSHONLY })
		shards[#shards + 1] = { c = c, pts = pts, go = now + min(d / 900, 0.9) * rand(0.6, 1.2), vel = dir * (push * rand(90, 260)) + VectorRand() * (8 + 50 * push), spin = VectorRand():GetNormalized(), rate = rand(40, 200) * (0.5 + push), turn = 0,
			floor = tr.Hit and not tr.StartSolid and tr.HitPos.z + rand(0.2, 0.7) or c.z - 3000, a = rand(0.75, 1) }
	end
	local light = MB.Lit((LocalToWorld((lo + hi) / 2, angle_zero, pos, ang)))
	falls[#falls + 1] = { s = shards, light = light, mirror = mirror, die = now + 24, near = from, tink = 0 }
	if #falls > 6 then table.remove(falls, 1) end
	for i = 1, 3 do sound.Play("physics/glass/glass_sheet_break" .. i .. ".wav", from, 88, math.random(82, 104), 1) end
	MB.Dust(from, dir, 22, "glass", 8)
	for _ = 1, 24 do MB.LooseGib(from + VectorRand() * 14, rand(0.4, 1.3), "glass", dir * rand(40, 220) * power + VectorRand() * 90) end
end

net.Receive("mb_pane", function()
	local what = net.ReadUInt(2)
	if what == MENDALL then
		for id in pairs(panes) do forget(id) end
		falls = {}
		return
	end
	local id = net.ReadUInt(13)
	if what == CRACK then
		local at, size, seed, late = net.ReadVector(), net.ReadFloat(), net.ReadUInt(16), net.ReadBool()
		addCrack(id, at, size, seed)
		local e = Entity(id)
		if IsValid(e) and not late then
			local p = e:LocalToWorld(at)
			sound.Play("physics/glass/glass_sheet_impact_hard" .. math.random(1, 3) .. ".wav", p, 80, math.random(92, 108), 1)
			sound.Play("physics/glass/glass_strain" .. math.random(1, 4) .. ".wav", p, 72, math.random(95, 110), 0.8)
			for _ = 1, 5 do MB.LooseGib(p, rand(0.3, 0.7), "glass", VectorRand() * 90) end
		end
	elseif what == BREAK then
		local lo, hi, pos, ang, from, dir, power, mirror = net.ReadVector(), net.ReadVector(), net.ReadVector(), net.ReadAngle(), net.ReadVector(), net.ReadVector(), net.ReadFloat(), net.ReadBool()
		forget(id)
		comeDown(lo, hi, pos, ang, from, dir, power, mirror)
	else forget(id) end
end)

hook.Add("PostDrawTranslucentRenderables", "mb_panes", function(depth, sky, sky3d)
	if depth or sky3d or MB.Peeking() then return end
	if next(panes) then
		render.SetMaterial(lines)
		for id, p in pairs(panes) do
			if not IsValid(p.e) then forget(id)
			elseif not p.e:IsDormant() and not p.e:GetNoDraw() then
				cam.PushModelMatrix(p.e:GetWorldTransformMatrix())
				p.mesh:Draw()
				cam.PopModelMatrix()
			end
		end
	end
	if #falls == 0 then return end
	local now = CurTime()
	local dt = min(now - (falls.last or now), 0.05)
	falls.last = now
	render.SetMaterial(shine)
	for i = #falls, 1, -1 do
		local f = falls[i]
		if now > f.die then table.remove(falls, i) else
			local fade = min((f.die - now) / 3, 1)
			local n = 0
			for _, s in ipairs(f.s) do n = n + #s.pts - 2 end
			mesh.Begin(MATERIAL_TRIANGLES, n)
			for _, s in ipairs(f.s) do
				if now > s.go and not s.still then
					s.vel.z = s.vel.z - 600 * dt
					s.c = s.c + s.vel * dt
					s.turn = s.turn + s.rate * dt
					if s.c.z <= s.floor then
						s.c.z, s.still = s.floor, true
						-- lies flat on the ground
						local a, b = s.pts[2] - s.pts[1], s.pts[3] - s.pts[1]
						local lu, yaw = a:Length(), rand(0, 6.28)
						local au = a / max(lu, 0.01)
						local bu = b:Dot(au)
						local bv = (b - au * bu):Length()
						local cu, cv = (lu + bu) / 3, bv / 3
						local cs, sn = math.cos(yaw), math.sin(yaw)
						s.now = {}
						for k, q in ipairs({ { 0, 0 }, { lu, 0 }, { bu, bv } }) do local x, y = q[1] - cu, q[2] - cv s.now[k] = Vector(x * cs - y * sn, x * sn + y * cs, 0) end
						if f.tink < now then
							f.tink = now + 0.07
							sound.Play("physics/glass/glass_impact_bullet" .. math.random(1, 4) .. ".wav", s.c, 70, math.random(95, 130), 0.5)
						end
					end
				end
				local P = s.now
				if not P then
					P = s.pts
					if s.turn > 0 then
						local an = Angle() an:RotateAroundAxis(s.spin, s.turn)
						P = {}
						for k, q in ipairs(s.pts) do local o = Vector(q) o:Rotate(an) P[k] = o end
					end
				end
				-- shards catch the light as they turn
				local glint = s.still and 0.75 or 0.6 + 0.4 * math.abs(math.sin(math.rad(s.turn * 2) + s.a * 9))
				local c = 255 * f.light * glint * s.a
				local a = (f.mirror and 235 or 110) * fade
				for k = 1, 3 do
					mesh.Position(s.c + P[k]) mesh.TexCoord(0, 0, 0) mesh.Normal(vector_up) mesh.Color(c * 0.86, c * 0.94, c, a) mesh.AdvanceVertex()
				end
			end
			mesh.End()
		end
	end
end)
