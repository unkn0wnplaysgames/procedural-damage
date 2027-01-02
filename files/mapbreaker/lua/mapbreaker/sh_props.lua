--[[ Props are carved the same way as the map: a real hole in the model and in what you bump into.
     Never NPCs, ragdolls, turrets, players, vehicles or weapons. ]]
local CSG = MB.CSG
-- Middle of a cut-off piece of map: its entity sits there, on server and client alike.
function MB.DropCenter(d)
	if not d.mid then
		local x, y, z, n = 0, 0, 0, 0
		for _, t in ipairs(d.list) do
			local v = CSG.Volume(t[2])
			local a, b, c = CSG.Center(t[2])
			x, y, z, n = x + a * v, y + b * v, z + c * v, n + v
		end
		d.mid = Vector(x / n, y / n, z / n)
	end
	return d.mid
end

local ok = { prop_physics = true, prop_physics_multiplayer = true, prop_physics_override = true, prop_dynamic = true, prop_dynamic_override = true, mb_chunk = true, mb_prop = true }

function MB.Living(e) -- what this addon leaves alone
	if e:IsNPC() or e:IsNextBot() or e:IsRagdoll() then return true end
	local c = e:GetClass()
	return c:find("turret", 1, true) ~= nil or c:find("ragdoll", 1, true) ~= nil
end

-- Part of something built (a tank with ACF armour): its props belong together, and ACF decides when they break.
local function built(e) return MB.HasACF and e:GetClass() ~= "mb_chunk" and (IsValid(e:GetParent()) or e:IsConstrained()) end

function MB.CanCarve(e)
	return IsValid(e) and not built(e) and ok[e:GetClass()] and not MB.Living(e) and not e:IsVehicle() and not e:IsPlayer() and MB.cvCarve:GetBool() and MB.cvOn:GetBool()
		and not (e:GetModel() or "*"):find("^%*") and not (e:GetModel() or ""):find("turret", 1, true)
end

if SERVER then
	util.AddNetworkString("mb_prop")
	util.AddNetworkString("mb_propgone")

	local function solidsOf(e)
		local ph = e:GetPhysicsObject()
		if not IsValid(ph) or e:GetPhysicsObjectCount() ~= 1 then return end
		local list = ph:GetMeshConvexes()
		if not list or #list == 0 or #list > 80 then return end
		local out, vol = {}, 0
		for _, tris in ipairs(list) do
			local planes = {}
			local cx, cy, cz = 0, 0, 0
			for _, v in ipairs(tris) do cx, cy, cz = cx + v.pos.x, cy + v.pos.y, cz + v.pos.z end
			local mid = Vector(cx, cy, cz) / #tris
			for i = 1, #tris - 2, 3 do
				local a, b, c = tris[i].pos, tris[i + 1].pos, tris[i + 2].pos
				local n = (b - a):Cross(c - a)
				if n:LengthSqr() > 1e-6 then
					n:Normalize()
					local d = n:Dot(a)
					if n:Dot(mid) > d then n, d = -n, -d end
					local new = true
					for _, p in ipairs(planes) do if p[1] * n.x + p[2] * n.y + p[3] * n.z > 0.9995 and math.abs(p[4] - d) < 0.1 then new = false break end end
					if new then planes[#planes + 1] = { n.x, n.y, n.z, d } end
				end
			end
			local p = #planes >= 4 and #planes < 120 and CSG.FromPlanes(planes, 5000)
			if p then out[#out + 1] = p vol = vol + CSG.Volume(p) end
		end
		if #out > 0 and vol > 1 then return out, vol end
	end

	local function catOf(e)
		local ph = e:GetPhysicsObject()
		return IsValid(ph) and MB.SurfaceCat(ph:GetMaterial()) or "wood"
	end
	MB.PropCat = catOf

	local function corners(p)
		local pts = {}
		for _, f in ipairs(p) do
			for _, q in ipairs(f.pts) do
				local new = true
				for _, o in ipairs(pts) do if math.abs(o.x - q[1]) + math.abs(o.y - q[2]) + math.abs(o.z - q[3]) < 0.08 then new = false break end end
				if new and #pts < 127 then pts[#pts + 1] = Vector(q[1], q[2], q[3]) end
			end
		end
		return pts
	end

	-- one hole (cut), or everything; now: it just happened, so show some debris
	local function send(e, st, cut, now, ply)
		net.Start("mb_prop")
		net.WriteUInt(e:EntIndex(), 13)
		net.WriteString(e:GetModel())
		net.WriteString(st.cat)
		net.WriteBool(cut ~= nil)
		net.WriteBool(st.part == true)
		local cuts = cut and { cut } or st.cuts
		net.WriteUInt(#cuts, 8)
		for _, c in ipairs(cuts) do MB.WriteCut(c) end
		if not cut then
			local n = 0
			for _, p in ipairs(st.base) do n = n + #p end
			local full = n < 1500
			net.WriteUInt(full and #st.base or 0, 9)
			if full then
				for _, p in ipairs(st.base) do
					net.WriteUInt(#p, 8)
					for _, f in ipairs(p) do for k = 1, 4 do net.WriteFloat(f[k]) end end
				end
			end
		end
		-- what you bump into and hit now
		local far = 1
		for _, p in ipairs(st.pieces) do for k = 1, 3 do far = math.max(far, math.abs(p.mn[k]), math.abs(p.mx[k])) end end
		local k = 32000 / far
		net.WriteFloat(k)
		net.WriteUInt(#st.pieces, 8)
		for _, p in ipairs(st.pieces) do
			local pts = corners(p)
			net.WriteUInt(#pts, 7)
			for _, v in ipairs(pts) do net.WriteInt(math.Round(v.x * k), 16) net.WriteInt(math.Round(v.y * k), 16) net.WriteInt(math.Round(v.z * k), 16) end
		end
		net.WriteBool(now ~= nil)
		if now then
			net.WriteVector(e:LocalToWorld(Vector(now.x, now.y, now.z)))
			net.WriteVector(e:LocalToWorld(Vector(now.x - now.dx, now.y - now.dy, now.z - now.dz)))
			net.WriteFloat(now.r)
		end
		if ply then net.Send(ply) else net.Broadcast() end
	end

	local function shatter(e, dir)
		if e.mbDead then return end
		e.mbDead = true
		local a, b = e:GetModelRenderBounds()
		net.Start("mb_propgone")
		net.WriteVector(e:LocalToWorld(e:OBBCenter())) net.WriteVector(b - a) net.WriteAngle(e:GetAngles())
		net.WriteString(e.mbProp and e.mbProp.cat or catOf(e)) net.WriteNormal(dir) net.WriteVector(e:GetVelocity())
		net.SendPVS(e:GetPos())
		SafeRemoveEntityDelayed(e, 0.02)
	end

	MB.PropBreak = shatter

	-- Welds, ropes and the like hang on to the physics body, so they are taken off and put back round every change of it.
	local became = setmetatable({}, { __mode = "k" }) -- old prop -> ours, for links between two that broke at once
	local function holdLinks(e, from)
		local list = e.mbLinks
		if not list then
			list = {}
			for _, c in ipairs(constraint.GetTable(from)) do
				if c.Type and duplicator.ConstraintType[c.Type] then c.Constraint = nil list[#list + 1] = c end
			end
		end
		if constraint.HasConstraints(from) then constraint.RemoveAll(from) end
		if #list == 0 then return end
		for _, c in ipairs(list) do for _, l in pairs(c.Entity) do if l.Entity == from then l.Entity = e end end end
		if e.mbLinks then return true end
		e.mbLinks = list
		timer.Simple(0, function()
			if not IsValid(e) then return end
			e.mbLinks = nil
			for _, c in ipairs(list) do
				local by, fine = {}, true
				for _, l in pairs(c.Entity) do
					l.Entity = became[l.Entity] or l.Entity
					if l.World then elseif IsValid(l.Entity) then l.Index = l.Entity:EntIndex() by[l.Index] = l.Entity else fine = false end
				end
				if fine then ProtectedCall(function() duplicator.CreateConstraintFromTable(c, by) end) end
			end
			local ph = e:GetPhysicsObject()
			if IsValid(ph) and e.mbMove then ph:EnableMotion(true) ph:Wake() end
		end)
		return true
	end

	-- What the old body was doing, to hand it on to the new one.
	local function motion(e)
		local ph, m = e:GetPhysicsObject(), { vel = Vector(), spin = Vector() }
		if IsValid(ph) then
			m.vel, m.spin, m.mat, m.move, m.grav, m.drag, m.mass = ph:GetVelocity(), ph:GetAngleVelocity(), ph:GetMaterial(), ph:IsMotionEnabled(), ph:IsGravityEnabled(), ph:IsDragEnabled(), ph:GetMass()
		end
		if e.mbLinks then m.move = e.mbMove end
		if e:GetMoveType() ~= MOVETYPE_VPHYSICS then m.move = false end
		return m
	end

	-- Gives an entity of ours the shape its pieces have now.
	local function rebuild(e, st, m, from)
		local meshes = {}
		for _, p in ipairs(st.pieces) do
			local pts = corners(p)
			if #pts >= 4 then meshes[#meshes + 1] = pts end
		end
		if #meshes == 0 then return false end
		if e:IsPlayerHolding() then e:ForcePlayerDrop() end
		local linked = holdLinks(e, from or e)
		if not e:PhysicsInitMultiConvex(meshes) then return false end
		e:SetMoveType(MOVETYPE_VPHYSICS)
		e:SetSolid(SOLID_VPHYSICS)
		e:EnableCustomCollisions(true)
		local ph = e:GetPhysicsObject()
		if not IsValid(ph) then return false end
		ph:SetMass(math.Clamp(st.dens * st.left, 1, 50000))
		if m.mat then ph:SetMaterial(m.mat) end
		if m.grav ~= nil then ph:EnableGravity(m.grav) end
		if m.drag ~= nil then ph:EnableDrag(m.drag) end
		e.mbMove = m.move ~= false
		ph:EnableMotion(e.mbMove and not linked)
		if e.mbMove and not linked then
			ph:Wake()
			ph:SetVelocity(m.vel)
			ph:SetAngleVelocity(m.spin)
		end
		e:CollisionRulesChanged()
		return true
	end

	-- Same looks, place and owner.
	local function twin(e)
		local n = ents.Create("mb_prop")
		if not IsValid(n) then return end
		n:SetModel(e:GetModel())
		n:SetPos(e:GetPos()) n:SetAngles(e:GetAngles())
		n:Spawn()
		n:SetSkin(e:GetSkin() or 0)
		for i = 0, (e:GetNumBodyGroups() or 0) - 1 do n:SetBodygroup(i, e:GetBodygroup(i)) end
		n:SetMaterial(e:GetMaterial())
		for i = 0, math.min(#(e:GetMaterials() or {}), 32) - 1 do local s = e:GetSubMaterial(i) if s and s ~= "" then n:SetSubMaterial(i, s) end end
		n:SetColor(e:GetColor()) n:SetRenderMode(e:GetRenderMode()) n:SetRenderFX(e:GetRenderFX())
		n:SetCollisionGroup(e:GetCollisionGroup())
		if IsValid(e:GetCreator()) then n:SetCreator(e:GetCreator()) end
		n.PhysgunDisabled, n.mbHP = e.PhysgunDisabled, e.mbHP
		if e.CPPIGetOwner and n.CPPISetOwner then local o = e:CPPIGetOwner() if IsValid(o) then n:CPPISetOwner(o) end end
		return n
	end

	-- Props of the game itself always keep the hitbox of their model, so one of ours takes over.
	local function takeOver(e, st, m)
		local n = twin(e)
		if not n then return end
		if e:Health() > 0 then n.mbHP = e:Health() end
		n.mbProp = st
		if rebuild(n, st, m, e) == false then n:Remove() return end
		local par = e:GetParent()
		if IsValid(par) then n:SetParent(par, e:GetParentAttachment()) end
		for _, c in ipairs(e:GetChildren()) do
			local p, a = c:GetPos(), c:GetAngles()
			c:SetParent(n) c:SetPos(p) c:SetAngles(a)
		end
		undo.ReplaceEntity(e, n)
		cleanup.ReplaceEntity(e, n)
		became[e] = n
		e.mbDead = true
		e:SetNotSolid(true) e:SetNoDraw(true)
		e:Remove()
		return n
	end

	-- Pieces that still hang together.
	local function groups(P)
		local out, seen = {}, {}
		for _, s in ipairs(P) do
			if not seen[s] then
				local g, at = { s, vol = 0 }, 1
				seen[s] = true
				while g[at] do
					local a = g[at]
					g.vol = g.vol + CSG.Volume(a)
					for _, b in ipairs(P) do if not seen[b] and MB.Touching(a, b) then seen[b] = true g[#g + 1] = b end end
					at = at + 1
				end
				out[#out + 1] = g
			end
		end
		table.sort(out, function(a, b) return a.vol > b.vol end)
		return out
	end

	--[[ Cut a hole in a prop. pos and dir are in the world, dir points into it. ]]
	function MB.PropCut(e, pos, dir, kind, r, depth, att)
		if not MB.CanCarve(e) or e.mbDead or (e:GetInternalVariable("m_explodeDamage") or 0) > 0 or hook.Run("MapBreakerCanCarve", e, att) == false then return false end
		local st = e.mbProp
		if not st then
			local s, vol = solidsOf(e)
			if not s then return false end
			local ph = e:GetPhysicsObject()
			st = { pieces = s, base = s, vol = vol, left = vol, cuts = {}, cat = catOf(e), dens = (IsValid(ph) and ph:GetMass() or 50) / vol }
			st.whole = #groups(s) == 1 -- some models are loose parts to begin with
			e.mbProp = st
		end
		local fit = MB.Fit(kind, st.cat)
		if not fit or #st.cuts >= 60 then return false end
		local function q(v, s) return math.Round(v * s) / s end
		local p = e:WorldToLocal(pos)
		local d = (e:WorldToLocal(pos + dir) - p):GetNormalized()
		local cut = { x = q(p.x, 32), y = q(p.y, 32), z = q(p.z, 32), dx = q(d.x, 1024), dy = q(d.y, 1024), dz = q(d.z, 1024),
			r = q(math.Clamp(r, 1.5 / fit.w, 200), 16), depth = q(math.Clamp(depth, 2 / fit.d, 250), 16), seed = math.random(1, 2 ^ 30), kind = kind }
		local did = false
		local P = st.pieces
		for _, c in pairs(MB.Cutters(cut, fit)) do
			local nxt = {}
			for _, s in ipairs(P) do
				local rest = CSG.Subtract(s, c, c[1].s)
				if rest then
					did = true
					for _, o in ipairs(rest) do
						local a, b = o.mn, o.mx
						if math.min(b[1] - a[1], b[2] - a[2], b[3] - a[3]) > 0.25 and CSG.Volume(o) > st.vol * 0.0006 then nxt[#nxt + 1] = o end
					end
				else nxt[#nxt + 1] = s end
			end
			P = nxt
		end
		if not did then return false end
		local left = 0
		for _, s in ipairs(P) do left = left + CSG.Volume(s) end
		st.pieces, st.left = P, left
		if left < st.vol * 0.3 or left < 12 or #P == 0 or #P > 110 then shatter(e, dir) return true end
		st.cuts[#st.cuts + 1] = cut
		-- cut right through? Then every part goes its own way
		local others = {}
		if st.whole then
			local G = groups(P)
			if #G > 1 then
				for i = 2, #G do if G[i].vol > math.max(st.vol * 0.04, 20) and #others < 5 then others[#others + 1] = G[i] end end
				st.pieces, st.left = G[1], G[1].vol
				st.vol = st.vol * G[1].vol / left
				st.part = true
			end
		end
		local m = motion(e)
		local n = e
		if e:GetClass() ~= "mb_prop" and e:GetClass() ~= "mb_chunk" then n = takeOver(e, st, m)
		elseif rebuild(e, st, m) == false then n = nil end
		if not IsValid(n) then shatter(e, dir) return true end
		send(n, st, n == e and #st.cuts > 1 and not st.part and cut or nil, cut)
		for _, g in ipairs(others) do
			local o = n:GetClass() == "mb_prop" and twin(n)
			if o then
				local cuts = {}
				for i, c in ipairs(st.cuts) do cuts[i] = c end
				o.mbProp = { pieces = g, base = st.base, vol = g.vol, left = g.vol, cuts = cuts, cat = st.cat, dens = st.dens, whole = true, part = true }
				if rebuild(o, o.mbProp, { vel = m.vel + VectorRand() * 12, spin = m.spin, mat = m.mat, move = true, grav = m.grav, drag = m.drag }) then
					send(o, o.mbProp)
					local by = n:GetCreator()
					if IsValid(by) and by.AddCleanup then by:AddCleanup("props", o) end
					n:DeleteOnRemove(o) -- undoing the prop takes all of it away
				else o:Remove() end
			end
		end
		if n:GetClass() == "mb_chunk" and #others > 0 then
			for _, g in ipairs(others) do
				local x, y, z = CSG.Center(g[1])
				net.Start("mb_propgone")
				net.WriteVector(n:LocalToWorld(Vector(x, y, z))) net.WriteVector(Vector(g[1].mx[1] - g[1].mn[1], g[1].mx[2] - g[1].mn[2], g[1].mx[3] - g[1].mn[3])) net.WriteAngle(n:GetAngles())
				net.WriteString(st.cat) net.WriteNormal(dir) net.WriteVector(m.vel)
				net.SendPVS(n:GetPos())
			end
		end
		return true
	end

	function MB.PropBullet(e, pos, dir, dmg, gun)
		if not MB.cvBullets:GetBool() or not MB.CanCarve(e) then return end
		local cat = e.mbProp and e.mbProp.cat or catOf(e)
		local size = e:BoundingRadius()
		e.mbWear = (e.mbWear or 0) + dmg
		local G = MB.Guns[gun or "bullet"]
		local need = MB.Mats[cat].hp * 0.3 * G.hp
		if e.mbWear < need then return end
		e.mbWear = 0
		local k = math.Clamp(math.sqrt(dmg / G.ref), 0.75, 1.6)
		MB.PropCut(e, pos, dir, gun or "bullet", math.min(G.r * k, math.max(size * 0.22, 2)), math.min(G.d * k * 1.4, size))
	end

	function MB.PropTool(e, pos, dir, kind, r, depth, att, strength)
		if not MB.CanCarve(e) or not MB.cvTools:GetBool() then return end
		local cat = e.mbProp and e.mbProp.cat or catOf(e)
		local m = MB.Kinds[kind][cat] or 0
		MB.Chip(pos, -dir, cat, m < 0.2 and 1 or 4)
		if m < 0.2 then return cat, false end
		e.mbWorn = (e.mbWorn or 0) + strength * m
		if e.mbWorn >= 0.95 then
			e.mbWorn = 0
			local lim = e:BoundingRadius() * 0.55
			MB.PropCut(e, pos, dir, kind, math.min(r, lim), math.min(depth, lim * 1.6), att)
		end
		return cat, true
	end

	function MB.PropBlast(pos, r, kind, att, deep)
		if not MB.cvCarve:GetBool() then return end
		local n = 0
		for _, e in ipairs(ents.FindInSphere(pos, r * 1.1)) do
			if n >= 12 then break end
			if MB.CanCarve(e) and (e:GetInternalVariable("m_explodeDamage") or 0) == 0 then
				local at = e:NearestPoint(pos)
				local f = 1 - at:Distance(pos) / (r * 1.1)
				local size = r * 0.5 * f
				if size > 5 and not util.TraceLine({ start = pos, endpos = at, mask = MASK_SOLID_BRUSHONLY }).HitWorld then
					n = n + 1
					local dir = (e:WorldSpaceCenter() - at):GetNormalized()
					if dir:LengthSqr() < 0.5 then dir = Vector(0, 0, 1) end
					MB.PropCut(e, at, dir, kind, size, size * 1.1 * (deep or 1), att)
				end
			end
		end
	end

	function MB.SendProps(ply)
		for _, e in ents.Iterator() do if e.mbProp and #e.mbProp.cuts > 0 and not e.mbDead then send(e, e.mbProp, nil, nil, ply) end end
	end
	return
end

---- Client: the model with holes in it ----

local state = {} -- by entity index, so it survives leaving and entering view

-- The body traces and players on this side meet; the real one lives on the server.
function MB.SetBody(e, hull)
	e.mbHull = hull
	if #hull == 0 or not e:PhysicsInitMultiConvex(hull) then return end
	e:SetMoveType(MOVETYPE_VPHYSICS)
	e:SetSolid(SOLID_VPHYSICS)
	e:EnableCustomCollisions(true)
	local ph = e:GetPhysicsObject()
	if IsValid(ph) then ph:EnableMotion(false) ph:SetPos(e:GetPos()) ph:SetAngles(e:GetAngles()) end
end
function MB.FollowBody(e)
	if not e.mbHull then return end
	local ph = e:GetPhysicsObject()
	if not IsValid(ph) then return end
	local p, a = e:GetPos(), e:GetAngles()
	if p ~= e.mbAt or a ~= e.mbAng then
		e.mbAt, e.mbAng = p, a
		ph:EnableMotion(false)
		ph:SetPos(p) ph:SetAngles(a)
	end
end

local function boxOf(P)
	local ax, ay, az, bx, by, bz = math.huge, math.huge, math.huge, -math.huge, -math.huge, -math.huge
	for _, p in ipairs(P) do
		ax, ay, az, bx, by, bz = math.min(ax, p[1]), math.min(ay, p[2]), math.min(az, p[3]), math.max(bx, p[1]), math.max(by, p[2]), math.max(bz, p[3])
	end
	P.mn, P.mx = { ax, ay, az }, { bx, by, bz }
	return P
end
local function flatOf(P) -- which way a polygon faces
	local a = P[1]
	for i = 2, #P - 1 do
		local b, c = P[i], P[i + 1]
		local ux, uy, uz, vx, vy, vz = b[1] - a[1], b[2] - a[2], b[3] - a[3], c[1] - a[1], c[2] - a[2], c[3] - a[3]
		local x, y, z = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
		local l = math.sqrt(x * x + y * y + z * z)
		if l > 1e-6 then return x / l, y / l, z / l end
	end
end

-- Takes a hole out of the skin of a model.
local function carveSkin(polys, o)
	local S, out = MB.Shape, {}
	S.Surface(o)
	local h = math.max(5 * o.r / o.n, 0.5)
	for _, P in ipairs(polys) do
		local x, y, z
		if S.Near(o, P) then x, y, z = flatOf(P) end
		local done
		if x then
			local rest, inside = S.Frame({ P }, o, x, y, z, P[1][1] * x + P[1][2] * y + P[1][3] * z)
			if inside then
				local gone, kept = {}, {}
				for _, q in ipairs(inside) do
					for _, k in ipairs(S.Carve(S.Grid(q, x, y, z, h), { o }, nil, gone)) do kept[#kept + 1] = k end
				end
				if #gone > 0 then
					done = true
					for _, k in ipairs(rest) do out[#out + 1] = boxOf(k) end
					for _, k in ipairs(kept) do out[#out + 1] = boxOf(k) end
				end
			end
		end
		if not done then out[#out + 1] = P end
	end
	return out
end
MB.CarveSkin = carveSkin

-- Only what belongs to these pieces, for props that came apart.
local function ours(polys, pieces)
	local S, out = MB.Shape, {}
	local function isIn(x, y, z)
		for _, p in ipairs(pieces) do if CSG.Contains(p, x, y, z, 0.8) then return true end end
		return false
	end
	local function mid(P)
		local x, y, z = 0, 0, 0
		for _, v in ipairs(P) do x, y, z = x + v[1], y + v[2], z + v[3] end
		return isIn(x / #P, y / #P, z / #P)
	end
	for _, P in ipairs(polys) do
		local n = 0
		for _, v in ipairs(P) do if isIn(v[1], v[2], v[3]) then n = n + 1 end end
		local size = math.max(P.mx[1] - P.mn[1], P.mx[2] - P.mn[2], P.mx[3] - P.mn[3])
		if size < 3 then if mid(P) then out[#out + 1] = P end
		elseif n == #P and mid(P) then out[#out + 1] = P
		else
			local x, y, z = flatOf(P)
			if x then for _, q in ipairs(S.Grid(P, x, y, z, math.max(2, size / 24))) do if mid(q) then out[#out + 1] = boxOf(q) end end end
		end
	end
	return out
end

local function wipe(st) for _, d in ipairs(st.draws or {}) do d[1]:Destroy() end st.draws = nil end

local dirs = { Vector(1, 0, 0), Vector(-1, 0, 0), Vector(0, 1, 0), Vector(0, -1, 0), Vector(0, 0, 1), Vector(0, 0, -1) }
--[[ Pieces of map. The engine is not to be relied on for these: they begin inside a wall, where it believes nothing can be seen.
     So they are drawn here, all of them, the same way as the rubble. ]]
local chunks = {}
local turn = Matrix()
local function drawChunk(e, st, plain)
	turn:Identity() turn:Translate(e:GetPos()) turn:Rotate(e:GetAngles())
	cam.PushModelMatrix(turn)
	local over = e:GetMaterial()
	over = over ~= "" and Material(over) or nil
	local function all() for _, d in ipairs(st.draws) do render.SetMaterial(d[3] and d[2] or over or d[2]) d[1]:Draw() end end
	all()
	if not plain then render.RenderFlashlights(all) end
	cam.PopModelMatrix()
end
-- How bright it is round a piece. Its middle may well lie in the ground, where there is no light at all, so its corners are asked too.
local lights, lightFrame = 0, -1
local function lightOf(e, st)
	local lo, hi = e.mbLo, e.mbHi
	local mid = e:LocalToWorld((lo + hi) * 0.5)
	local r = (hi - lo):Length() * 0.5 + 6
	local L = {}
	local over, small = mid + Vector(0, 0, r), r < 22
	for i, d in ipairs(dirs) do
		local a = render.ComputeLighting(mid, d)
		local up = render.ComputeLighting(over, d)
		local b = small and up or render.ComputeLighting(mid + d * r, d)
		local dyn = render.ComputeDynamicLighting(mid, d)
		L[i] = Vector(math.max(a.x, b.x, up.x, 0.03) + dyn.x, math.max(a.y, b.y, up.y, 0.03) + dyn.y, math.max(a.z, b.z, up.z, 0.03) + dyn.z)
	end
	return L
end
hook.Add("PostDrawOpaqueRenderables", "mb_chunks", function(depth, _, sky3d)
	if depth or sky3d or MB.Peeking() or #chunks == 0 then return end
	local eye, fwd = EyePos(), EyeVector()
	local on = false
	for i = #chunks, 1, -1 do
		local e = chunks[i]
		local st = IsValid(e) and e.mbState
		if not IsValid(e) then table.remove(chunks, i)
		elseif st and st.draws and not e:IsDormant() and not e:GetNoDraw() then
			local lo, hi = e.mbLo, e.mbHi
			local r = math.max(lo:Length(), hi:Length())
			local to = e:GetPos() - eye
			if to:Dot(fwd) > -r and to:LengthSqr() < (2000 + r * 150) ^ 2 then
				if not on then on = true render.SuppressEngineLighting(true) end
				-- asking the engine for light is slow: pieces that lie still only now and then, and never many in one frame
				if not st.light or (st.litAt or 0) < RealTime() then
					if lightFrame ~= FrameNumber() then lightFrame, lights = FrameNumber(), 0 end
					if not st.light or lights < 3 then
						lights = lights + 1
						local p = e:GetPos()
						local moved = not st.litPos or st.litPos:DistToSqr(p) > 1
						st.litPos = p
						st.litAt = RealTime() + (moved and 0.15 or 1.2) * math.Rand(0.9, 1.1)
						st.light = lightOf(e, st)
					end
				end
				for k = 1, 6 do local l = st.light[k] render.SetModelLighting(k - 1, l.x, l.y, l.z) end
				local c = e:GetColor()
				render.SetColorModulation(c.r / 255, c.g / 255, c.b / 255)
				drawChunk(e, st)
				if not st.told then
					st.told = true
					local l, p = st.light[5], e:GetPos()
					MB.PieceNote("piece " .. e:GetDrop() .. " drawn at " .. math.Round(p.x) .. " " .. math.Round(p.y) .. " " .. math.Round(p.z) .. ", meshes " .. #st.draws .. ", " .. st.draws[1][2]:GetName()
						.. ", light " .. math.Round(l.x, 2) .. " " .. math.Round(l.y, 2) .. " " .. math.Round(l.z, 2) .. ", engine asked: " .. tostring(e.mbAsked == true))
				end
			end
		end
	end
	if on then render.SetColorModulation(1, 1, 1) render.SuppressEngineLighting(false) end
end)
-- What the engine asks for itself is only good for shadows.
function MB.ChunkShadow(e, flags)
	e.mbAsked = true
	local st = e.mbState
	if st and st.draws and bit.band(flags or 0, 0x48000000) ~= 0 then drawChunk(e, st, true) end -- STUDIO_SHADOWDEPTHTEXTURE, STUDIO_SSAODEPTHTEXTURE
end

local function drawCarved(self)
	local st = self.mbState
	if not st or not st.draws then self:DrawModel() return end
	local mid = self:WorldSpaceCenter()
	if not st.light or (st.litAt or 0) < RealTime() then
		st.litAt = RealTime() + 0.1
		st.light = st.light or {}
		for i, d in ipairs(dirs) do st.light[i] = render.ComputeLighting(mid, d) + render.ComputeDynamicLighting(mid, d) end
	end
	render.SuppressEngineLighting(true)
	for i = 1, 6 do local l = st.light[i] render.SetModelLighting(i - 1, l.x, l.y, l.z) end
	local c = self:GetColor()
	render.SetColorModulation(c.r / 255, c.g / 255, c.b / 255)
	cam.PushModelMatrix(self:GetWorldTransformMatrix())
	local over = self:GetMaterial()
	over = over ~= "" and Material(over) or nil
	local function all() for _, d in ipairs(st.draws) do render.SetMaterial(d[3] and d[2] or over or d[2]) d[1]:Draw() end end
	all()
	render.RenderFlashlights(all)
	cam.PopModelMatrix()
	render.SetColorModulation(1, 1, 1)
	render.SuppressEngineLighting(false)
end

local function remesh(e, st)
	wipe(st)
	st.draws = {}
	local function add(T, mat, own)
		for i = 1, #T, 30000 do
			local t = T
			if #t > 30000 then t = {} for k = i, math.min(i + 29999, #T) do t[#t + 1] = T[k] end end
			local m = Mesh(mat)
			m:BuildFromTriangles(t)
			st.draws[#st.draws + 1] = { m, mat, own }
		end
	end
	for _, s in ipairs(st.parts) do
		local T = {}
		for _, P in ipairs(s.polys) do
			for i, v in ipairs(P) do
				if not v.out then
					local q = v.src
					if q.pos.x == v[1] and q.pos.y == v[2] and q.pos.z == v[3] then v.out = q
					else v.out = { pos = Vector(v[1], v[2], v[3]), normal = Vector(v[4], v[5], v[6]), u = v[7], v = v[8], userdata = q.userdata, tangent = q.tangent, binormal = q.binormal, color = q.color } end
				end
			end
			for i = 2, #P - 1 do local k = #T T[k + 1], T[k + 2], T[k + 3] = P[1].out, P[i].out, P[i + 1].out end
		end
		add(T, s.mat)
	end
	local T = {}
	for _, b in ipairs(st.bowls) do
		local scale = 1 / math.Clamp(b.o.r * 3.2, 26, 120)
		for _, P in ipairs(b.polys) do
			local x, y, z = flatOf(P)
			if x then
				local f = P[1]
				local turn = x * f[4] + y * f[5] + z * f[6] > 0
				local ax, ay, az = math.abs(x), math.abs(y), math.abs(z)
				local V = {}
				for i, v in ipairs(P) do
					local u, w
					if az >= ax and az >= ay then u, w = v[1], v[2] elseif ax >= ay then u, w = v[2], v[3] else u, w = v[1], v[3] end
					V[i] = { pos = Vector(v[1], v[2], v[3]), normal = Vector(v[4], v[5], v[6]):GetNormalized(), u = u * scale, v = -w * scale, color = color_white }
				end
				for i = 2, #V - 1 do local k = #T T[k + 1], T[k + 2], T[k + 3] = V[1], turn and V[i + 1] or V[i], turn and V[i] or V[i + 1] end
			end
		end
	end
	add(T, MB.InsideFor(st.cat).flash, true)
end

local cache = {}
local function apply(e, st)
	if not IsValid(e) or e:GetModel() ~= st.model then return end
	if not st.parts then
		local key = st.model .. (e:GetSkin() or 0)
		local src = cache[key]
		if e:GetClass() == "mb_chunk" then src = e.mbParts end
		if not src then src = util.GetModelMeshes(st.model, 0, 0, e:GetSkin() or 0) or {} cache[key] = src end
		if e:GetClass() == "mb_chunk" and not e.mbParts then return end
		st.parts = {}
		for _, s in ipairs(src) do
			local polys = {}
			for i = 1, #s.triangles - 2, 3 do
				local P = {}
				for k = 0, 2 do
					local q = s.triangles[i + k]
					local n = q.normal or vector_up
					P[k + 1] = { q.pos.x, q.pos.y, q.pos.z, n.x, n.y, n.z, q.u or 0, q.v or 0, src = q }
				end
				polys[#polys + 1] = boxOf(P)
			end
			st.parts[#st.parts + 1] = { polys = polys, mat = isstring(s.material) and Material(s.material) or s.material }
		end
		st.done, st.bowls = 0, {}
	end
	local S = MB.Shape
	for i = st.done + 1, #st.cuts do
		local o = S.Blob(st.cuts[i], MB.Fit(st.cuts[i].kind, st.cat))
		for _, s in ipairs(st.parts) do s.polys = carveSkin(s.polys, o) end
		for _, b in ipairs(st.bowls) do if S.Near(b.o, o) then b.polys = S.Carve(b.polys, { o }, nil, nil, nil, true) end end
		local mine, before = {}, {}
		for k = 1, i - 1 do local q = S.Blob(st.cuts[k], MB.Fit(st.cuts[k].kind, st.cat)) if S.Near(q, o) then before[#before + 1] = q end end
		for _, p in ipairs(st.base or {}) do
			if S.Near(o, p) then for _, t in ipairs(S.Surface(o)) do local q = S.Within(t, p, -0.05) if q then mine[#mine + 1] = q end end end
		end
		st.bowls[#st.bowls + 1] = { o = o, polys = S.Carve(mine, before) }
	end
	st.done = #st.cuts
	if st.part and st.pieces and not st.sorted then
		st.sorted = true
		for _, s in ipairs(st.parts) do s.polys = ours(s.polys, st.pieces) end
		for _, b in ipairs(st.bowls) do for _, P in ipairs(b.polys) do boxOf(P) end b.polys = ours(b.polys, st.pieces) end
	end
	if st.hull and e.mbHull ~= st.hull then MB.SetBody(e, st.hull) end
	remesh(e, st)
	e.mbState = st
	if e:GetClass() ~= "mb_chunk" then e.RenderOverride = drawCarved end
	e:CallOnRemove("mb_prop", function(ent)
		local s = ent.mbState
		timer.Simple(0, function() if not IsValid(ent) and s then wipe(s) if state[s.index] == s then state[s.index] = nil end end end)
	end)
end

-- The flat sides round a handful of corners.
function MB.HullOf(pts)
	local planes = {}
	for i = 1, #pts - 2 do for j = i + 1, #pts - 1 do for k = j + 1, #pts do
		local a = pts[i]
		local n = (pts[j] - a):Cross(pts[k] - a)
		local l = n:Length()
		if l > 1e-4 then
			n = n * (1 / l)
			local d, lo, hi = n:Dot(a), 0, 0
			for _, q in ipairs(pts) do local e = n:Dot(q) - d lo, hi = math.min(lo, e), math.max(hi, e) if lo < -0.03 and hi > 0.03 then break end end
			if hi <= 0.03 or lo >= -0.03 then
				if hi > 0.03 then n, d = n * -1, -d end
				local new = true
				for _, p in ipairs(planes) do if p[1] * n.x + p[2] * n.y + p[3] * n.z > 0.9999 then new = false break end end
				if new then planes[#planes + 1] = { n.x, n.y, n.z, d + 0.02 } end
			end
		end
	end end end
	local lo, hi = Vector(pts[1].x, pts[1].y, pts[1].z), Vector(pts[1].x, pts[1].y, pts[1].z)
	for _, q in ipairs(pts) do lo.x, lo.y, lo.z, hi.x, hi.y, hi.z = math.min(lo.x, q.x), math.min(lo.y, q.y), math.min(lo.z, q.z), math.max(hi.x, q.x), math.max(hi.y, q.y), math.max(hi.z, q.z) end
	planes.mn, planes.mx = { lo.x, lo.y, lo.z }, { hi.x, hi.y, hi.z }
	return planes
end

-- A cut-off piece of map draws itself the same way.
function MB.ShowChunk(e, parts)
	e.mbParts = parts
	if not table.HasValue(chunks, e) then chunks[#chunks + 1] = e end
	local st = state[e:EntIndex()]
	if not st or st.model ~= e:GetModel() or st.parts then -- a number used before by another piece: start afresh
		if st then wipe(st) end
		st = { index = e:EntIndex(), model = e:GetModel(), cat = "concrete", cuts = {} }
		state[e:EntIndex()] = st
	end
	apply(e, st)
end

net.Receive("mb_prop", function()
	local index, model, cat, one, part = net.ReadUInt(13), net.ReadString(), net.ReadString(), net.ReadBool(), net.ReadBool()
	local st = state[index]
	if not st or not one or st.model ~= model then
		if st then wipe(st) end
		st = { index = index, model = model, cat = cat, cuts = {} }
		state[index] = st
	end
	st.part, st.cat = part, cat
	for _ = 1, net.ReadUInt(8) do st.cuts[#st.cuts + 1] = MB.ReadCut() end
	if not one then
		st.base = {}
		for i = 1, net.ReadUInt(9) do
			local planes = {}
			for k = 1, net.ReadUInt(8) do planes[k] = { net.ReadFloat(), net.ReadFloat(), net.ReadFloat(), net.ReadFloat() } end
			local p = CSG.FromPlanes(planes, 6000)
			if p then st.base[#st.base + 1] = p end
		end
	end
	local k = net.ReadFloat()
	st.hull = {}
	for i = 1, net.ReadUInt(8) do
		local pts = {}
		for j = 1, net.ReadUInt(7) do pts[j] = Vector(net.ReadInt(16) / k, net.ReadInt(16) / k, net.ReadInt(16) / k) end
		if #pts >= 4 then st.hull[#st.hull + 1] = pts end
	end
	if part then -- which part of the old prop is this?
		st.pieces, st.sorted = {}, false
		for _, pts in ipairs(st.hull) do st.pieces[#st.pieces + 1] = MB.HullOf(pts) end
	end
	apply(Entity(index), st)
	if net.ReadBool() then
		local at, out = net.ReadVector(), net.ReadVector()
		MB.PropDebris(at, out - at, net.ReadFloat(), cat)
	end
end)
hook.Add("NetworkEntityCreated", "mb_props", function(e)
	local st = state[e:EntIndex()]
	if st and not e.mbState then timer.Simple(0, function() if IsValid(e) then apply(e, st) end end) end
end)

net.Receive("mb_propgone", function()
	local pos, size, ang, cat, dir, vel = net.ReadVector(), net.ReadVector(), net.ReadAngle(), net.ReadString(), net.ReadNormal(), net.ReadVector()
	MB.PropShatter(pos, size, ang, cat, dir, vel)
end)
