--[[ Props near a hole stop colliding with the engine's map and collide with copies of what is left of it instead.
     The copies ("mb_solid") exist only for them. ]]
local CSG = MB.CSG

--[[ MB.Copies: which kind of copy the physics of this game really takes notice of (see mb_solid), found out by trying it, a moment
     after the first player is in. False: none of them. Then everything simply keeps to the map as it came, so that nothing ever
     falls through a floor; a piece that can't get out of its hole stays in it until somebody pulls it out. ]]
--[[ The engine keeps a list of all solids that are about to touch each other, with room for 65532. One more and the game crashes. A wall
     full of holes consists of hundreds of solids, so as one body next to some pieces of many solids it fills that list. Cut up into
     bodies of a few dozen, only those really close by count. It is also quicker: what didn't change is left as it is. ]]
local PER = 40
local copied = {} -- owners that have copies at the moment: { owner = solid }
local function dropCopies(o)
	for _, c in pairs(o.solids or {}) do if IsValid(c.e) then c.e:Remove() end end
	for _, e in ipairs(o.worn or {}) do if IsValid(e) then e:Remove() end end
	o.solids, o.worn, o.built, o.stale = nil, nil, nil, nil
	copied[o] = nil
end
-- budget: stops when that time is up and returns false; the next call goes on. Until all of it is there the old ones stay.
local function build(b, budget)
	if not MB.Copies then return true end
	local stop = SysTime() + (budget or math.huge)
	local owner = b.patch or b
	local list = b.patch and b.patch.all or { b }
	local all, lo, hi = {}, { math.huge, math.huge, math.huge }, { -math.huge, -math.huge, -math.huge }
	for _, m in ipairs(list) do
		for k = 1, 3 do lo[k], hi[k] = math.min(lo[k], m.mn[k]), math.max(hi[k], m.mx[k]) end
		for _, p in ipairs(MB.Pieces(m)) do
			local a, c = p.mn, p.mx
			if c[1] - a[1] > 0.7 and c[2] - a[2] > 0.7 and c[3] - a[3] > 0.7 then all[#all + 1] = p end
		end
	end
	local cells = {}
	local function divide(set, lo, hi, key, deep)
		if #set == 0 then return end
		if #set <= PER or deep > 16 then cells[key] = set return end
		local k = 1
		for i = 2, 3 do if hi[i] - lo[i] > hi[k] - lo[k] then k = i end end
		local mid = (lo[k] + hi[k]) / 2
		local one, two = {}, {}
		for _, p in ipairs(set) do local t = (p.mn[k] + p.mx[k]) / 2 < mid and one or two t[#t + 1] = p end
		local a, c = { lo[1], lo[2], lo[3] }, { hi[1], hi[2], hi[3] }
		a[k], c[k] = mid, mid
		divide(one, lo, c, key .. "a", deep + 1)
		divide(two, a, hi, key .. "b", deep + 1)
	end
	divide(all, lo, hi, "", 0)
	local old, now, worn = owner.solids or {}, {}, owner.worn or {}
	for key, c in pairs(old) do
		local set = cells[key]
		local same = set and #set == c.n and IsValid(c.e)
		if same then for _, p in ipairs(set) do if not c.has[p] then same = false break end end end
		if same then now[key], cells[key] = c, nil elseif IsValid(c.e) then worn[#worn + 1] = c.e end
	end
	owner.solids, owner.worn = now, worn
	copied[owner] = b
	local made = 0
	for key, set in pairs(cells) do
		if made > 0 and SysTime() > stop then return false end
		made = made + 1
		local has, mesh, top = {}, {}, -math.huge
		local first = set[1]
		local mid = Vector((first.mn[1] + first.mx[1]) / 2, (first.mn[2] + first.mx[2]) / 2, (first.mn[3] + first.mx[3]) / 2)
		for _, p in ipairs(set) do
			has[p] = true
			top = math.max(top, p.mx[3])
			local pts, n = {}, 0
			for i = 1, #p do
				for _, q in ipairs(p[i].pts) do
					local new = true
					for j = 1, n do local o = pts[j] if math.abs(o[1] - q[1]) + math.abs(o[2] - q[2]) + math.abs(o[3] - q[3]) < 0.1 then new = false break end end
					if new then n = n + 1 pts[n] = q end
				end
			end
			if n >= 4 then
				for i = 1, n do pts[i] = Vector(pts[i][1] - mid.x, pts[i][2] - mid.y, pts[i][3] - mid.z) end
				mesh[#mesh + 1] = pts
			end
		end
		if #mesh > 0 then
			local e = ents.Create("mb_solid")
			if IsValid(e) then
				e:SetPos(mid)
				e.mesh, e.mbTop = mesh, top
				e:Spawn()
				now[key] = { e = e, n = #set, has = has }
			end
		end
	end
	for _, e in ipairs(worn) do if IsValid(e) then e:Remove() end end
	owner.worn, owner.built, owner.stale = nil, true, nil
	return true
end

-- Walls hit again and again are rebuilt once in a while, not for every hole.
local stale, restAt = {}, 0
local near = {} -- props that live by our collisions at the moment
local bodies, listAt = {}, 0 -- everything that could come to a hole
local function wanted(o, b)
	local a, c = { b.mn[1], b.mn[2], b.mn[3] }, { b.mx[1], b.mx[2], b.mx[3] }
	for _, m in ipairs(o.all or {}) do for k = 1, 3 do a[k], c[k] = math.min(a[k], m.mn[k]), math.max(c[k], m.mx[k]) end end
	for e in pairs(near) do
		if IsValid(e) then
			local p, r = e:GetPos(), e:BoundingRadius() + 150
			if p.x > a[1] - r and p.x < c[1] + r and p.y > a[2] - r and p.y < c[2] + r and p.z > a[3] - r and p.z < c[3] + r then return true end
		end
	end
	for _, e in ipairs(ents.FindByClass("mb_chunk")) do -- pieces on their way out of a hole count as well
		local p, r = e:GetPos(), e:BoundingRadius() + 150
		if p.x > a[1] - r and p.x < c[1] + r and p.y > a[2] - r and p.y < c[2] + r and p.z > a[3] - r and p.z < c[3] + r then return true end
	end
	return false
end
-- Copies nobody is near to any more go, a few looked at each time.
local sweepAt, sweepKey = 0, nil
local function tidy()
	if CurTime() < sweepAt then return end
	sweepAt = CurTime() + 0.5
	for _ = 1, 6 do
		if sweepKey and not copied[sweepKey] then sweepKey = nil end
		local o, b = next(copied, sweepKey)
		sweepKey = o
		if not o then return end
		if wanted(o, b) then o.alone = nil
		else
			o.alone = o.alone or CurTime()
			if CurTime() - o.alone > 8 then
				sweepKey, o.alone = nil, nil
				dropCopies(o)
				return
			end
		end
	end
end
local function refresh()
	local t = SysTime()
	tidy()
	if t < restAt then return end
	for o, b in pairs(stale) do
		stale[o] = nil
		if o.stale and not wanted(o, b) then -- nobody there: made again when somebody is
			dropCopies(o)
		elseif o.stale then
			if not build(b, 0.006) then stale[o] = b end
			local spent = SysTime() - t
			if spent > 0.05 then MB.Slow("wall physics", spent) end
			restAt = SysTime() + math.Clamp(spent * 4, 0.1, 0.8)
			return
		end
	end
end

local function prepare(W) -- terrain slabs share one entity per patch of ground
	for _, b in ipairs(W.brushes) do
		if b.patch then b.patch.all = b.patch.all or {} table.insert(b.patch.all, b) end
	end
end
hook.Add("MapBreakerReady", "mb_physics", function() prepare(MB.World) end)

function MB.ClearSolids()
	stale, copied, sweepKey = {}, {}, nil
	for _, e in ipairs(ents.FindByClass("mb_solid")) do e:Remove() end
	if not MB.World then return end
	for _, b in ipairs(MB.World.brushes) do
		b.solids, b.worn, b.built, b.stale = nil, nil, nil, nil
		if b.patch then b.patch.solids, b.patch.worn, b.patch.built, b.patch.stale = nil, nil, nil, nil end
	end
end

-- Two ways to make a thing ignore the map as it came: our ShouldCollide hook, or the engine's own list of pairs that don't touch.
local function ignoreWorld(e, on, pair)
	if not pair then e:SetCustomCollisionCheck(true) e:CollisionRulesChanged() return end
	if on and not IsValid(e.mbPair) then
		local a, b = e:GetPhysicsObject(), game.GetWorld():GetPhysicsObject()
		if not IsValid(a) or not IsValid(b) then return end
		local c = ents.Create("logic_collision_pair")
		if not IsValid(c) then return end
		c:SetKeyValue("startdisabled", 1)
		c:SetPhysConstraintObjects(a, b)
		c:Spawn() c:Activate()
		c:Input("DisableCollisions")
		e:DeleteOnRemove(c)
		e.mbPair = c
	elseif not on and IsValid(e.mbPair) then
		e.mbPair:Input("EnableCollisions")
		e.mbPair:Remove()
		e.mbPair = nil
	end
end

-- 0: an ordinary frozen prop, to compare with; 20: such a prop with a body of ours; 21: our thing with a prop's body. These only tell where the trouble is.
local ways = { { 1 }, { 5 }, { 6 }, { 7 }, { 8 }, { 5, true }, { 0 }, { 20 }, { 21 } }
local tries = 0
function MB.TestCopies(pos, done)
	pos = pos + Vector(0, 0, 300)
	local plates, cubes, track = {}, {}, {}
	local function slab(x, y, z) local m = {} for i = 0, 7 do m[#m + 1] = Vector(i % 2 == 0 and -x or x, math.floor(i / 2) % 2 == 0 and -y or y, i < 4 and -z or z) end return m end
	for i, way in ipairs(ways) do
		local at = pos + Vector((i - 5) * 70, 0, 0)
		local plain = way[1] == 0 or way[1] == 20
		local p = ents.Create(plain and "prop_physics" or "mb_solid")
		p.mbTest = i
		if plain then p:SetModel("models/hunter/plates/plate1x1.mdl") else p.kind, p.mesh = way[1], { slab(20, 20, 4) } end
		p:SetPos(at)
		p:Spawn()
		if plain then
			if way[1] == 20 then p:PhysicsInitMultiConvex({ slab(20, 20, 4) }) p:SetMoveType(MOVETYPE_VPHYSICS) p:SetSolid(SOLID_VPHYSICS) end
			p:SetNoDraw(true) p:DrawShadow(false)
			local ph = p:GetPhysicsObject()
			if IsValid(ph) then ph:EnableMotion(false) end
		end
		plates[i] = p
		local q = ents.Create("prop_physics")
		q.mbTest, q.mbNear = i, true -- touches nothing but its plate
		q:SetModel("models/hunter/blocks/cube025x025x025.mdl")
		q:SetPos(at + Vector(0, 0, 13))
		q:Spawn()
		q:SetNoDraw(true) q:DrawShadow(false)
		ignoreWorld(q, true, way[2])
		local ph = q:GetPhysicsObject()
		if IsValid(ph) then ph:SetMaterial("default_silent") ph:Wake() end
		cubes[i] = q
	end
	for _, t in ipairs({ 0.25, 0.5, 0.75 }) do
		timer.Simple(t, function() for i = 1, #ways do if IsValid(cubes[i]) then track[i] = (track[i] or "") .. math.floor(cubes[i]:GetPos().z - pos.z) .. "," end end end)
	end
	timer.Simple(1, function()
		local good, told = nil, {}
		for i, way in ipairs(ways) do
			local p, q = plates[i], cubes[i]
			local up = IsValid(q) and q:GetPos().z - pos.z
			local ok = up and up > 0 and up < 20 and IsValid(p)
			if ok and way[1] > 0 and way[1] < 20 then good = good or i end
			local t = way[1] .. (way[2] and "p" or "h") .. (ok and " holds" or " no") .. " " .. (track[i] or "") .. (up and math.floor(up) or "gone")
			if not ok and IsValid(p) and IsValid(q) then -- who says no?
				for name, f in pairs(hook.GetTable().ShouldCollide or {}) do
					local fine, r = pcall(f, q, p)
					if not fine then t = t .. " [" .. tostring(name) .. " fails]" elseif r ~= nil then t = t .. " [" .. tostring(name) .. " " .. tostring(r) .. "]" end
				end
				t = t .. " solid " .. p:GetSolid() .. "/" .. q:GetSolid() .. " flags " .. p:GetSolidFlags() .. "/" .. q:GetSolidFlags() .. " group " .. p:GetCollisionGroup() .. "/" .. q:GetCollisionGroup()
			end
			told[i] = t
		end
		for i = 1, #ways do
			if IsValid(plates[i]) then plates[i]:Remove() end
			if IsValid(cubes[i]) then cubes[i]:Remove() end
		end
		MB.Slow("copies of the map: " .. table.concat(told, ", "))
		done(good and { kind = ways[good][1], pair = ways[good][2] } or false)
	end)
end
timer.Create("mb_copies", 2, 0, function()
	if not MB.World or not MB.Ready then return end
	for _, p in player.Iterator() do
		if p:Alive() then
			timer.Remove("mb_copies")
			local function try()
				tries = tries + 1
				if not IsValid(p) then return end
				MB.TestCopies(p:GetPos(), function(k)
					MB.Copies = k
					if not k and tries < 3 then timer.Simple(3, try) end
				end)
			end
			try()
			return
		end
	end
end)
hook.Add("PlayerSpawn", "mb_physics", function(p) p:SetCustomCollisionCheck(true) end) -- people never touch the copies

-- When none of the copies hold, props still have to get into holes. Then they ignore the map while they are at one, and
-- MB.KeepOut (sh_bodies) keeps them out of what is left of it.

function MB.CollisionsChanged(changed, lo, hi)
	for b in pairs(changed) do
		local o = b.patch or b
		if o.built then o.stale = true stale[o] = b end
	end
	-- wake what was leaning on the wall
	for _, e in ipairs(ents.FindInBox(Vector(lo[1] - 20, lo[2] - 20, lo[3] - 20), Vector(hi[1] + 20, hi[2] + 20, hi[3] + 20))) do
		local ph = e:GetPhysicsObject()
		if IsValid(ph) and e:GetClass() ~= "mb_solid" and not e:IsPlayer() then
			if e:IsRagdoll() then for _, l in ipairs(MB.Bodies(e)) do l:Wake() end else ph:Wake() end
		end
	end
end

---- Cut-off pieces of map ----

--[[ How a piece leaves its hole. It fits so snugly that the physics alone would jam or fling it, so on the way out it passes
     through the walls round it (its collisions are off, mbFree), straight and without turning, and is let go at rest where it is clear:
     out of a wall towards whoever cut it; down through a floor or from a ceiling when there is room below.
     A block cut out of the ground stays lying in its pit until somebody picks it up. ]]
local leaving = {}
local still = Vector()

-- The room in front of a piece in a direction, and how thick the piece is that way.
local function roomFor(d, way, most)
	local lo, hi = math.huge, -math.huge
	local mn, mx = Vector(math.huge, math.huge, math.huge), Vector(-math.huge, -math.huge, -math.huge)
	for _, t in ipairs(d.list) do
		for _, f in ipairs(t[2]) do for _, q in ipairs(f.pts) do
			local k = q[1] * way.x + q[2] * way.y + q[3] * way.z
			lo, hi = math.min(lo, k), math.max(hi, k)
			mn.x, mn.y, mn.z, mx.x, mx.y, mx.z = math.min(mn.x, q[1]), math.min(mn.y, q[2]), math.min(mn.z, q[3]), math.max(mx.x, q[1]), math.max(mx.y, q[2]), math.max(mx.z, q[3])
		end end
	end
	local thick = hi - lo
	local far = most or thick + 1.5
	local room = far
	-- from the front of a few of its solids, spread over the whole of it: their middles, and near their edges
	local function look(x, y, z)
		local k = hi + 0.6 - (x * way.x + y * way.y + z * way.z)
		x, y, z = x + way.x * k, y + way.y * k, z + way.z * k
		local f, _, _, _, inside = MB.Sweep(x, y, z, x + way.x * far, y + way.y * far, z + way.z * far)
		if inside then room = 0 elseif f < 1 then room = math.min(room, f * far) end
		for at = 0, room, 8 do -- nor out into the nothing behind the map
			local px, py, pz = x + way.x * at, y + way.y * at, z + way.z * at
			if MB.LeafSolid(MB.World, px, py, pz) and not MB.GoneAt(px, py, pz, 0.1) then room = math.max(at - 8, 0) break end
		end
	end
	local step = math.max(math.floor(#d.list / 24), 1)
	for i = 1, #d.list, step do
		local p = d.list[i][2]
		local x, y, z = CSG.Center(p)
		look(x, y, z)
		local seen = 0
		for _, f in ipairs(p) do
			local q = f.pts[1 + seen % #f.pts]
			if seen < 8 and room > 0 then
				seen = seen + 1
				look(q[1] + (x - q[1]) * 0.12, q[2] + (y - q[2]) * 0.12, q[3] + (z - q[3]) * 0.12)
			end
		end
	end
	return room, thick, mn, mx
end

-- The one place where a piece's collisions go off and on. The engine does this by itself; asking a hook for it each time can upset
-- the physics of the whole map.
local function pass(e, on)
	e.mbFree = on or nil
	local ph = e:GetPhysicsObject()
	if IsValid(ph) then ph:EnableCollisions(not on) ph:Wake() end
end

local function letGo(e)
	leaving[e] = nil
	if not IsValid(e) then return end
	pass(e, false)
	e.mbCalm = CurTime() + 6
	local ph = e:GetPhysicsObject()
	if IsValid(ph) then ph:EnableGravity(true) end
end

-- Out of its hole or not: only one that is clear of the walls, or has our copies of them to lean on, is let go.
local function settle(e, clear)
	if clear or MB.Copies then letGo(e) return end
	leaving[e] = nil
	local ph = e:GetPhysicsObject()
	e.mbHome = { e:GetPos(), e:GetAngles() }
	pass(e, true)
	if IsValid(ph) then ph:EnableGravity(true) ph:EnableMotion(false) end
end

-- Which way out, how far and how long.
local function wayOut(d, out)
	local w = {}
	if math.abs(out.z) < 0.5 then
		local room, thick, mn, mx = roomFor(d, out)
		if room < thick * 0.5 then -- something is in front of it: maybe the other side is free
			local other = roomFor(d, -out)
			if other > room then room, out = other, -out end
		end
		local far = math.min(room - 0.5, thick + 1.5)
		if far < 0.5 then return w end
		-- whatever it is about to stand on may be a little higher than its foot
		local lift, mid = 0, (mn.z + mx.z) / 2
		for i = -1, 1 do
			for _, k in ipairs({ 0.55, 1 }) do
				local x, y = (mn.x + mx.x) / 2 + out.x * far * k - out.y * i * (mx.y - mn.y) * 0.4, (mn.y + mx.y) / 2 + out.y * far * k + out.x * i * (mx.x - mn.x) * 0.4
				local f, _, _, _, inside = MB.Sweep(x, y, mid, x, y, mn.z - 1)
				if f < 1 and not inside then lift = math.max(lift, mid + (mn.z - 1 - mid) * f - mn.z + 0.3) end
			end
		end
		w.move = out * far + Vector(0, 0, math.min(lift, 12))
		w.long = math.Clamp(far / 45, 0.35, 1.1)
		w.clear = far > thick
	else
		local room, thick = roomFor(d, Vector(0, 0, -1))
		if room >= math.min(6, thick) then w.fall, w.long, w.clear = math.max(room - 0.5, 0), 3, room > thick end -- else it lies on something and stays there
	end
	return w
end

-- One cut can leave a big piece with slivers all round it. They come out as one, the way the biggest goes: otherwise they would
-- end up inside each other and be thrown apart.
local party = {}
local function leave(e, d, out)
	local ph = e:GetPhysicsObject()
	if not IsValid(ph) or leaving[e] then return end
	if party.cut ~= d.cut or party.at ~= CurTime() then party = { cut = d.cut, at = CurTime(), vol = 0 } end
	if d.vol > party.vol then party.vol, party.way = d.vol, wayOut(d, out) end
	party[#party + 1] = e
	leaving[e] = { from = e:GetPos(), ang = e:GetAngles(), at = CurTime(), party = party }
	pass(e, true)
	ph:EnableGravity(false)
end

hook.Add("Tick", "mb_leave", function()
	local now, dt = CurTime(), math.max(engine.TickInterval(), 0.005)
	for e, g in pairs(leaving) do
		local ph = IsValid(e) and e:GetPhysicsObject()
		if not IsValid(ph) then leaving[e] = nil
		elseif g.held then
			local gone = e:GetPos():DistToSqr(g.from) > g.size ^ 2
			if gone or not e:IsPlayerHolding() and now > g.at + 0.3 then
				if not gone then -- let go of half way out: back into its place, not stuck in the wall
					e:SetPos(g.from) e:SetAngles(g.ang)
					ph:SetVelocityInstantaneous(still)
				else e.mbHome = nil end
				settle(e, gone)
			end
		elseif e:IsPlayerHolding() then g.held, g.at, g.size = true, now, e:BoundingRadius() * 0.8 ph:EnableGravity(true)
		else
			ph:SetAngleVelocityInstantaneous(still)
			local t = now - g.at
			if g.party then -- everybody is here: off they go
				local w = g.party.way
				g.party, g.move, g.fall, g.long, g.clear = nil, w.move, w.fall, w.long, w.clear
				if g.fall then ph:EnableGravity(true) end
			end
			if not g.long then settle(e, false)
			elseif g.fall then
				if g.from.z - e:GetPos().z >= g.fall - math.abs(ph:GetVelocity().z) * dt or t > g.long then -- before it is in the floor, not after
					e.mbHome = nil
					settle(e, g.clear)
				end
			elseif t >= g.long then
				ph:SetVelocityInstantaneous(still)
				e.mbHome = nil
				settle(e, g.clear)
			else
				local k = math.min((t + dt) / g.long, 1)
				k = k * k * (3 - 2 * k)
				local v = (g.from + g.move * k - e:GetPos()) / dt
				if v:Length() > 400 then v = v:GetNormalized() * 400 end
				ph:SetVelocityInstantaneous(v)
			end
		end
	end
end)

-- Lifting a block out of its pit: the walls of the pit let it pass until it is out.
local function grabbed(_, e)
	if not IsValid(e) or not e.mbHome or leaving[e] then return end
	local ph = e:GetPhysicsObject()
	if not IsValid(ph) then return end
	if e:GetPos():DistToSqr(e.mbHome[1]) > 12 * 12 then e.mbHome = nil return end
	leaving[e] = { from = e.mbHome[1], ang = e.mbHome[2], at = CurTime(), held = true, size = e:BoundingRadius() * 0.8 }
	pass(e, true)
	ph:EnableMotion(true)
end
hook.Add("OnPhysgunPickup", "mb_leave", grabbed)
hook.Add("GravGunOnPickedUp", "mb_leave", grabbed)
local chunks = {}
MB.Chunks = chunks

--[[ After a repair the map is worked out anew, and with it the list of what fell off. Pieces that are still there keep lying where they
     are; only those whose hole was mended go. Returns the ones that are new. ]]
function MB.KeepChunks(before)
	local function same(a, b) return a and b and math.abs(a.vol - b.vol) < a.vol * 0.02 + 5 and MB.DropCenter(a):DistToSqr(MB.DropCenter(b)) < 4 end
	local of, new, stays = {}, {}, {}
	local bits = {} -- what broken slabs left behind goes by the slab
	for _, e in ipairs(ents.FindByClass("mb_chunk")) do
		local d = e.drop
		if d and d.of then bits[d.of] = bits[d.of] or {} table.insert(bits[d.of], e) elseif d then of[d] = e end
	end
	for _, d in ipairs(MB.Drops) do
		local old
		for _, o in ipairs(before) do if not stays[o] and same(o, d) then old = o break end end
		if old then
			stays[old] = true
			local e = of[old]
			if IsValid(e) then -- one that was deleted stays deleted
				e.drop = d
				e:SetDrop(d.index)
			end
			for _, b in ipairs(bits[old] or {}) do
				local i = b.drop.index - old.index
				for _, s in ipairs(MB.Parts(d)) do if s.index - d.index == i then b.drop = s b:SetDrop(s.index) end end
			end
		else new[#new + 1] = d end
	end
	for d, e in pairs(of) do if not stays[d] then e:Remove() end end
	for d, list in pairs(bits) do if not stays[d] then for _, e in ipairs(list) do e:Remove() end end end
	return new
end

-- A lump knocked out of a wall or the ground. It starts just outside of the hole, on the side it is thrown to, and flies.
local lumps, LUMPS = {}, 18
local debris, DEBRIS = {}, 48
local shards, SHARDS = {}, 32 -- what broke up while falling: the oldest bits go first
local function throwLump(d, att)
	local c, at = d.cut, MB.DropCenter(d)
	local dir = Vector(c.dx, c.dy, c.dz)
	local blast = c.kind == "blast" or c.kind == "breach"
	local out = (c.kind == "smash" or blast and d.lump % 3 == 0) and dir or -dir -- mostly back to where the blow came from, some out of the far side
	local size = d.vol ^ (1 / 3)
	local function free(way)
		for k = 0, c.depth + 40, 4 do
			local p = at + way * k
			if not MB.GoneInBox(p.x - size, p.y - size, p.z - size, p.x + size, p.y + size, p.z + size) then
				if MB.SolidAt(p.x, p.y, p.z) or MB.LeafSolid(MB.World, p.x, p.y, p.z) then return end
				local f, _, _, _, stuck = MB.Sweep(p.x, p.y, p.z, p.x, p.y, p.z + 0.1, -size * 0.6, -size * 0.6, -size * 0.6, size * 0.6, size * 0.6, size * 0.6)
				if f == 1 and not stuck then return p end
			end
		end
	end
	local p = free(out)
	if not p then out = -out p = free(out) end
	if not p then return end -- deep in a cave: the loose rubble has to do
	for i = #lumps, 1, -1 do if not IsValid(lumps[i]) then table.remove(lumps, i) end end
	while #lumps >= LUMPS do table.remove(lumps, 1):Remove() end
	local e = ents.Create("mb_chunk")
	e.drop = d
	e:SetPos(p)
	e:Spawn()
	if not IsValid(e) then return end
	if IsValid(att) and att:IsPlayer() and e.CPPISetOwner then e:CPPISetOwner(att) end
	local ph = e:GetPhysicsObject()
	if IsValid(ph) then
		local away = at - Vector(c.x, c.y, c.z)
		away = away - dir * away:Dot(dir)
		away:Normalize()
		local speed = blast and math.Rand(230, 420) * math.Clamp(1.25 - size / 24, 0.6, 1.1) or c.kind == "smash" and math.Rand(120, 240) or math.Rand(70, 130)
		local v = (out + away * math.Rand(0.2, 0.7) + VectorRand() * 0.25) * speed
		if c.kind == "shovel" then -- over the shoulder, to one side
			local side = dir:Cross(vector_up)
			if side:LengthSqr() < 0.1 then side = VectorRand() side.z = 0 end
			side:Normalize()
			v = side * (d.lump % 2 == 0 and 1 or -1) * math.Rand(60, 120) + out * math.Rand(50, 100)
		end
		v.z = v.z + math.Rand(30, blast and 130 or 80)
		ph:Wake()
		ph:SetVelocity(v)
		ph:AddAngleVelocity(VectorRand() * (blast and 500 or 220))
	end
	lumps[#lumps + 1], chunks[#chunks + 1], bodies[#bodies + 1] = e, e, e
	return e
end

-- Small pieces are kicked along by whoever walks through them.
local walkers = {}
local function findWalkers()
	for i = #walkers, 1, -1 do walkers[i] = nil end
	for _, p in player.Iterator() do
		local v = p:GetVelocity()
		if v:Length2DSqr() > 60 * 60 and p:Alive() and p:GetMoveType() == MOVETYPE_WALK then walkers[#walkers + 1] = { p:GetPos(), v } end
	end
end
local function kick(e, ph)
	local at = e:GetPos()
	for _, w in ipairs(walkers) do
		local d = at - w[1]
		if d.z > -12 and d.z < 40 and d:Length2DSqr() < (18 + e:BoundingRadius() * 0.3) ^ 2 then
			d.z = 0
			d:Normalize()
			local v = Vector(w[2].x, w[2].y, 0)
			local k = math.Clamp(40 / ph:GetMass(), 0.08, 1)
			ph:Wake()
			ph:AddVelocity((v * 0.7 + d * 60 + Vector(0, 0, 45)) * k)
			return
		end
	end
end

-- Every new piece passes here: the oldest make room, and the more there are, the simpler the new ones are to the physics.
local function room()
	for i = #chunks, 1, -1 do if not IsValid(chunks[i]) then table.remove(chunks, i) end end
	while #chunks >= MB.cvChunks:GetInt() do table.remove(chunks, 1):Remove() end
	local n = 0
	for _, e in ipairs(chunks) do n = n + (e.mbSolids or 1) end
	return n > 160 and 1 or n > 90 and 3 or n > 50 and 6 or nil
end
local function admit(e, att)
	if IsValid(att) and att:IsPlayer() and e.CPPISetOwner then e:CPPISetOwner(att) end
	if e.mbLight then
		for i = #shards, 1, -1 do if not IsValid(shards[i]) then table.remove(shards, i) end end
		while #shards >= SHARDS do table.remove(shards, 1):Remove() end
		shards[#shards + 1] = e
	end
	local d = e.drop
	if d and (d.of or d.cut and d.cut.kind == "drop") then -- what collapses leave behind: of the older half the smallest makes room
		for i = #debris, 1, -1 do if not IsValid(debris[i]) then table.remove(debris, i) end end
		while #debris >= DEBRIS do
			local w = 1
			for i = 2, math.ceil(#debris / 2) do if debris[i].drop.vol < debris[w].drop.vol and not debris[i]:IsPlayerHolding() then w = i end end
			table.remove(debris, w):Remove()
		end
		debris[#debris + 1] = e
	end
	chunks[#chunks + 1], bodies[#bodies + 1] = e, e
end

---- A slab that hits the ground breaks up ----

util.AddNetworkString("mb_thud")
local breaking, thudAt, thuds = {}, 0, 0
local function thud(pos, d, speed, broke)
	local now = CurTime()
	if now > thudAt then thudAt, thuds = now + 0.25, 0 end
	thuds = thuds + 1
	if thuds > 7 and not broke then return end
	net.Start("mb_thud", true)
	net.WriteVector(pos)
	net.WriteUInt(math.Clamp(math.floor(d.vol ^ (1 / 3)), 1, 255), 8)
	net.WriteUInt(math.Clamp(math.floor(speed), 0, 1023), 10)
	net.WriteString(d.cat)
	net.WriteBool(broke)
	net.SendPVS(pos)
end
-- Called by the physics, in the middle of its work: nothing may be made or removed here.
function MB.Landed(e, data)
	local d, speed = e.drop, data.Speed
	if not d or speed < 120 or d.vol < 1200 or e.mbFree or e.mbBroke then return end
	local o = data.HitEntity
	local firm = o == game.GetWorld() or IsValid(o) and (o.mbSolid or o:GetClass():find("^func_") or o.drop and o.drop.vol > d.vol * 0.5)
	if firm and speed > (d.cat == "wood" and 380 or 240) and MB.Breaks(d) and not e:IsPlayerHolding() and not (e.mbProp and e.mbProp.cuts[1]) then
		e.mbBroke = true
		breaking[#breaking + 1] = { e = e, pos = data.HitPos, v = data.OurOldVelocity, speed = speed }
		return
	end
	local now = CurTime()
	if now < (e.mbThud or 0) then return end
	e.mbThud = now + 0.3
	thud(data.HitPos, d, speed, false)
end
local function shatter(b)
	local e = b.e
	local ph = IsValid(e) and not e:IsPlayerHolding() and e:GetPhysicsObject()
	if not IsValid(ph) then return end
	local d = e.drop
	local parts = MB.Parts(d)
	if #parts < 2 then return end
	local mid, ang, now = MB.DropCenter(d), e:GetAngles(), ph:GetVelocity()
	local tall = d.vol ^ (1 / 3)
	local places = {}
	for i, s in ipairs(parts) do places[i] = e:LocalToWorld(MB.DropCenter(s) - mid) end
	thud(b.pos, d, b.speed, true)
	local att = e.CPPIGetOwner and e:CPPIGetOwner()
	local wasNear = e.mbNear and near[e] and MB.Copies
	e:Remove()
	for i, s in ipairs(parts) do
		local most = room()
		local c = ents.Create("mb_chunk")
		if IsValid(c) then
			c.drop, c.mbMost = s, most
			c.mbNear = wasNear or nil
			c:SetPos(places[i])
			c:SetAngles(ang)
			c:Spawn()
			local p = IsValid(c) and c:GetPhysicsObject()
			if IsValid(p) then
				-- what is on top comes down after the rest, all of it spreads a little
				local side = places[i] - b.pos
				local up = math.Clamp(side.z / tall, 0, 1)
				side.z = 0
				side:Normalize()
				p:Wake()
				p:SetVelocity(now * 0.4 + side * math.Rand(15, 55) * math.Clamp(b.speed / 350, 0.6, 1.6) + Vector(0, 0, math.min(b.v.z, 0) * 0.45 * up))
				p:AddAngleVelocity(VectorRand() * math.Rand(10, 60))
				c.mbCalm = CurTime() + 4.4
			end
			if IsValid(c) then
				admit(c, att)
				if wasNear then near[c], c.mbNearAt = true, CurTime() ignoreWorld(c, true, MB.Copies.pair) end
			end
		end
	end
end
hook.Add("Tick", "mb_break", function()
	local b = table.remove(breaking, 1)
	if not b then return end
	b.waited = (b.waited or 0) + 1 -- what it breaks into is worked out on the way down; if that isn't done yet, a moment more
	if IsValid(b.e) and b.e.drop and not b.e.drop.parts and b.waited < 15 then breaking[#breaking + 1] = b else shatter(b) end
end)

-- While a slab slips out from between its neighbours (mbSlip): until one of its corners is about to get into something.
local sliding = {}
local function slide(e, d)
	local mid, pts = MB.DropCenter(d), {}
	local step = math.max(math.floor(#d.list / 12), 1)
	for i = 1, #d.list, step do
		local p = d.list[i][2]
		local c = Vector(CSG.Center(p))
		local low, high
		for _, f in ipairs(p) do for _, q in ipairs(f.pts) do
			if not low or q[3] < low[3] then low = q end
			if not high or q[3] > high[3] then high = q end
		end end
		for _, q in ipairs({ low, high }) do pts[#pts + 1] = c + (Vector(q[1], q[2], q[3]) - c) * 0.9 - mid end
		pts[#pts + 1] = c - mid
	end
	sliding[e] = { pts = pts, from = e:GetPos(), till = CurTime() + 0.5 }
end
hook.Add("Tick", "mb_slide", function()
	if not next(sliding) then return end
	local now, dt = CurTime(), engine.TickInterval()
	for e, s in pairs(sliding) do
		if not IsValid(e) then sliding[e] = nil else
			local stop = now > s.till or e:IsPlayerHolding()
			if not stop and e:GetPos():DistToSqr(s.from) > 36 then
				local ahead = e:GetVelocity() * (dt * 1.5)
				for _, q in ipairs(s.pts) do
					local p = e:LocalToWorld(q) + ahead
					if MB.SolidAt(p.x, p.y, p.z) then stop = true break end
				end
			end
			if stop then sliding[e] = nil e.mbSlip = nil e:CollisionRulesChanged() end
		end
	end
end)

-- Comes apart without having hit anything: burnt through, or stuck in what still stands.
local function crumble(e)
	if not IsValid(e) or e.mbBroke or e.mbFree or not MB.Breaks(e.drop) or e:IsPlayerHolding() or e.mbProp and e.mbProp.cuts[1] then return end
	e.mbBroke = true
	local p = e:GetPos()
	breaking[#breaking + 1] = { e = e, pos = p - Vector(0, 0, e.drop.vol ^ (1 / 3) / 2), v = e:GetVelocity(), speed = 250 }
end

-- Returns true when it has to wait: the walls round it aren't ready yet.
function MB.SpawnChunk(d, att, now)
	if MB.cvChunks:GetInt() == 0 then return end
	if d.lump then return throwLump(d, att) end
	if d.vol < 700 and d.cut.kind == "laser" then -- a crumb the beam left on something far behind what was cut out: nobody would ever find it
		for _, o in ipairs(MB.Drops) do
			if o.cut == d.cut and o.vol > d.vol * 4 and MB.DropCenter(o):DistToSqr(MB.DropCenter(d)) > (150 + o.vol ^ (1 / 3)) ^ 2 then return end
		end
	end
	local mn, mx = { math.huge, math.huge, math.huge }, { -math.huge, -math.huge, -math.huge }
	for _, t in ipairs(d.list) do for k = 1, 3 do mn[k], mx[k] = math.min(mn[k], t[2].mn[k]), math.max(mx[k], t[2].mx[k]) end end
	-- the ground it is about to land on has to be there first
	local till, all = SysTime() + 0.02, true
	for _, b in ipairs(MB.BrushesIn(MB.World, { mn[1] - 60, mn[2] - 60, mn[3] - 100 }, { mx[1] + 60, mx[2] + 60, mx[3] + 60 })) do
		local o = b.patch or b
		if not o.built or o.stale then
			if SysTime() > till then all = false break end -- the rest as it gets there
			if not build(b, 0.008) then all = false if o.built then o.stale = true stale[o] = b end end
		end
	end
	if not all and MB.Copies and not now then return true end
	local most = room()
	if d.cut.told ~= #MB.Cuts then d.cut.told = #MB.Cuts MB.Slow("piece of " .. #d.list .. " parts comes loose") end
	local e = ents.Create("mb_chunk")
	e.drop, e.mbMost = d, d.cut.burnt and math.min(most or 4, 4) or most
	e:SetPos(MB.DropCenter(d))
	all = all and MB.Copies and d.cut.kind ~= "laser"
	if all then
		e.mbNear = true -- it lives by what is left of the walls right from the start
		-- it still touches the walls all round and the pieces beside it: sorting that out stalls the physics
		if d.cut.kind == "drop" then e.mbSlip, e.mbFoot, e.mbCalm = d.cut, mn[3] + 6, CurTime() + 4.4 end
	end
	e:Spawn()
	if not IsValid(e) then return end
	admit(e, att)
	if all then
		near[e], e.mbNearAt = true, CurTime()
		ignoreWorld(e, true, MB.Copies.pair)
		if e.mbSlip then slide(e, d) end
	end
	local ph = e:GetPhysicsObject()
	if IsValid(ph) then
		ph:Wake()
		local c = d.cut
		local out, from = Vector(-c.dx, -c.dy, -c.dz), e:GetPos()
		e.mbHome = { from, e:GetAngles() }
		if c.kind == "laser" or not MB.Copies then leave(e, d, out) else
			local dir, blast = Vector(c.dx, c.dy, c.dz), c.kind == "blast" or c.kind == "breach"
			local away = from - Vector(c.x, c.y, c.z)
			local far = away:Length()
			away:Normalize()
			if blast then -- the nearer and the lighter, the faster
				ph:SetVelocity((dir * 0.8 + away * 0.6) * 300 * math.Clamp(math.sqrt(250 / ph:GetMass()), 0.12, 1.2) * math.Clamp(1.3 - far / (c.r * 4), 0.25, 1) + Vector(0, 0, 20))
				ph:AddAngleVelocity(VectorRand() * math.Clamp(6000 / ph:GetMass(), 4, 90))
			elseif c.kind == "drop" then -- tips over, away from what held it last
				away = from - (c.last or Vector(c.x, c.y, c.z))
				away.z = 0
				if away:LengthSqr() < 4 then away = VectorRand() away.z = 0 end
				away:Normalize()
				local lean = math.Clamp(600 / ph:GetMass(), 0.5, 1.3)
				ph:SetVelocity(away * 16 * lean + Vector(0, 0, -12))
				ph:AddAngleVelocity(vector_up:Cross(away) * 20 * lean + VectorRand() * 4)
				if c.burnt then timer.Simple(math.Rand(0.35, 0.8), function() crumble(e) end) end
				timer.Simple(3, function() -- wedged between what still stands: that grinds it to pieces
					local p = IsValid(e) and e:GetPhysicsObject()
					if IsValid(p) and not p:IsAsleep() and p:GetVelocity():LengthSqr() < 200 * 200 then crumble(e) end
				end)
			else
				ph:SetVelocity((dir + away * 0.5) * 22 * math.Clamp(400 / ph:GetMass(), 0.3, 1.5))
				ph:AddAngleVelocity(VectorRand() * 12)
			end
			timer.Simple(0.6, function() -- jammed?
				if IsValid(e) and not e:IsPlayerHolding() and e:GetPos():DistToSqr(from) < 4 then leave(e, d, out) end
			end)
		end
		timer.Simple(3, function()
			if IsValid(e) and (not d.shard or d.index % 4 == 1) then MB.Slow("piece " .. d.index .. " (" .. e.mbBody .. ") has moved " .. math.floor(e:GetPos():Distance(from)) .. " units") end
		end)
	end
	return e
end

--[[ Whatever happens, a piece doesn't end up inside the map or in the nothing below it, and doesn't shoot off right after it came out.
     One that sinks in is put back where it last was all right; if that keeps happening it simply stays there. ]]
local function lost(p)
	return MB.SolidAt(p.x, p.y, p.z, -1) ~= nil or MB.LeafSolid(MB.World, p.x, p.y, p.z) and not MB.GoneAt(p.x, p.y, p.z, 0.1)
end
local guardAt, turn = 0, 0
hook.Add("Tick", "mb_guard", function()
	local now = CurTime()
	for _, e in ipairs(chunks) do
		if IsValid(e) and e.mbCalm and not e.mbFree then
			local ph = e:GetPhysicsObject()
			if now > e.mbCalm or e:IsPlayerHolding() then e.mbCalm = nil
			elseif IsValid(ph) then
				local v = ph:GetVelocity()
				local side = math.sqrt(v.x * v.x + v.y * v.y)
				local most = now < e.mbCalm - 4.5 and 60 or 250 -- later on something may have hit it
				if side > most or v.z > most then
					local k = side > most and most / side or 1
					ph:SetVelocityInstantaneous(Vector(v.x * k, v.y * k, math.min(v.z, most)))
				end
			end
		end
	end
	if not MB.World then return end
	if now >= guardAt then guardAt = now + 0.1 findWalkers() end
	-- each of them about ten times a second, but never all in the same tick
	turn = turn + 1
	local every = math.max(math.floor(0.1 / engine.TickInterval() + 0.5), 1)
	for i = turn % every + 1, #chunks, every do
		local e = chunks[i]
		local ph = IsValid(e) and not e.mbFree and e:GetPhysicsObject()
		if #walkers > 0 and e.mbLight and IsValid(ph) and ph:IsMotionEnabled() then kick(e, ph) end
		if IsValid(ph) and not ph:IsAsleep() and ph:IsMotionEnabled() then
			local p = e:GetPos()
			if e.mbLight or e.drop and (e.drop.shard or e.drop.of) then -- loose bits that hardly move any more come to rest: a heap of them may tremble for minutes
				local q = e.mbRestAt
				if not q or q:DistToSqr(p) > 2.5 or e:IsPlayerHolding() or not e.mbLight and ph:GetAngleVelocity():LengthSqr() > 64 then e.mbRestAt, e.mbRests = p, 0 else
					e.mbRests = e.mbRests + 1
					if e.mbRests >= 12 and not lost(p) then e.mbRests = 0 ph:Sleep() continue end
				end
			end
			if e:IsPlayerHolding() or not lost(p) then
				local lo, hi = MB.BodyBox(e)
				if not lost(p) and not lost(Vector(p.x, p.y, (lo.z * 3 + hi.z) / 4)) then e.mbGood, e.mbGoodAng, e.mbLost = p, e:GetAngles(), nil end
			elseif e.mbGood then
				e.mbLost = (e.mbLost or 0) + 1
				if e.mbLost >= 3 then
					e.mbBack = (e.mbBack or 0) + 1
					MB.Slow("piece " .. (e.drop and e.drop.index or 0) .. " sank into the map at " .. math.floor(p.x) .. " " .. math.floor(p.y) .. " " .. math.floor(p.z) .. ", put back " .. e.mbBack)
					if e.mbBack >= 2 and e.drop and (e.drop.of or e.drop.shard) then -- one of many that came down: it broke for good
						thud(e.mbGood, e.drop, 200, true)
						e:Remove()
						continue
					end
					e:SetPos(e.mbGood) e:SetAngles(e.mbGoodAng)
					ph:SetVelocityInstantaneous(still) ph:SetAngleVelocityInstantaneous(still)
					e.mbLost = nil
					e.mbWorld = true -- from now on it keeps to the map as it came
					if e.mbBack >= 4 then ph:EnableMotion(false) end
				end
			elseif e.mbLight and e.drop and e.drop.shard and not e.mbFree then -- a bit that came into being inside a wall: nobody ever sees it
				e.mbLost = (e.mbLost or 0) + 1
				if e.mbLost >= 8 then e:Remove() end
			end
		end
	end
end)

-- Pieces that jam can keep the physics busy for seconds. If the game stalls again and again while some are moving, they hold still
-- for a moment. One stall is no reason: a piece must never be left hanging in the hole it was cut from.
local lastTick, stalls, held = SysTime(), {}, nil
hook.Add("Tick", "mb_stall", function()
	local now = SysTime()
	local gap = now - lastTick
	lastTick = now
	if held and now > held.till then
		for _, ph in ipairs(held) do if IsValid(ph) then ph:EnableMotion(true) ph:Wake() end end
		held = nil
	end
	if gap > 0.09 and gap < 2 then -- the first signs of it: rubble that hardly moves any more lies still now instead of trembling on
		for _, e in ipairs(chunks) do
			local ph = IsValid(e) and e.mbFrom and CurTime() - e:GetCreationTime() > 2.5 and e:GetPhysicsObject()
			if IsValid(ph) and not ph:IsAsleep() and ph:GetVelocity():LengthSqr() < 30 * 30 and not e:IsPlayerHolding() then ph:Sleep() end
		end
	end
	if gap < 0.4 then return end
	local moving = {}
	for _, e in ipairs(chunks) do
		local ph = IsValid(e) and e:GetPhysicsObject()
		if IsValid(ph) and ph:IsMotionEnabled() and not ph:IsAsleep() then moving[#moving + 1] = ph end
	end
	if #moving == 0 then return end
	MB.Slow("stall with " .. #moving .. " loose pieces moving", gap)
	stalls[#stalls + 1] = now
	while stalls[1] and now - stalls[1] > 8 do table.remove(stalls, 1) end
	if #stalls < 3 or held then return end
	stalls = {}
	for _, ph in ipairs(moving) do ph:EnableMotion(false) end
	moving.till = now + 1.5
	held = moving
end)

local nextCheck, told = 0, 0
local function movable(e) return not e:IsPlayer() and not e:IsWorld() and not e.mbSolid and e:GetMoveType() == MOVETYPE_VPHYSICS end
hook.Add("OnEntityCreated", "mb_physics", function() listAt = math.min(listAt, CurTime() + 0.05) end)
hook.Add("Tick", "mb_physics", function()
	local W = MB.World
	if not W then return end
	refresh()
	if MB.Copies == nil or W.goneCount == 0 and not next(near) then return end
	if not MB.Copies then
		local dt = engine.TickInterval()
		for e in pairs(near) do
			if IsValid(e) then MB.KeepOut(e, dt) end
		end
	end
	local now = CurTime()
	if CurTime() < nextCheck then return end
	nextCheck = CurTime() + 0.045
	local holes = #MB.Cuts
	if now > listAt then -- what there is to look after changes seldom
		listAt, bodies = now + 0.4, {}
		for _, e in ents.Iterator() do if movable(e) then bodies[#bodies + 1] = e end end
	end
	-- only look at things by the holes
	local seen, began = {}, SysTime()
	local ahead = began
	if W.goneCount > 0 or next(near) then
		for _, e in ipairs(bodies) do
			local ph = IsValid(e) and e:GetPhysicsObject()
			-- asleep at its hole, and no new hole since: nothing can have changed
			if near[e] and IsValid(ph) and e.mbAtHole == holes and ph:IsAsleep() and not e:IsRagdoll() and not e.mbFree and not e.mbWorld then seen[e] = true continue end
			if IsValid(ph) and not e.mbTest and not e.mbFree and not e.mbWorld and (near[e] or not ph:IsAsleep() or e:IsRagdoll()) and (e:GetMoveType() == MOVETYPE_VPHYSICS) and not IsValid(e:GetParent()) then
				local a, b = MB.BodyBox(e)
				local piece = e:GetClass() == "mb_chunk"
				if piece and not MB.Copies then continue end
				local v = e:GetVelocity() * 0.07
				local m = piece and 1 or 24 -- early enough that it never bumps into the wall that isn't there any more
				local ax, ay, az = a.x - m + math.min(v.x, 0), a.y - m + math.min(v.y, 0), a.z - m + math.min(v.z, 0)
				local bx, by, bz = b.x + m + math.max(v.x, 0), b.y + m + math.max(v.y, 0), b.z + m + math.max(v.z, 0)
				-- A piece of map only lives by our copies while it touches a hole. Everything else goes on doing so for a moment after it left the hole:
				-- the fewer changes, the better for the engine.
				local hole = MB.GoneInBox(ax, ay, az, bx, by, bz)
				if hole then e.mbNearAt = now end
				e.mbAtHole = hole and holes or nil
				if hole or not piece and near[e] and now - (e.mbNearAt or 0) < 1.5 then
					seen[e] = true
					local late = false
					if MB.Copies and (hole or not ph:IsAsleep()) then
						for _, br in ipairs(MB.BrushesIn(W, { ax - 40, ay - 40, az - 40 }, { bx + 40, by + 40, bz + 40 })) do
							if not (br.patch or br).built then
								-- it keeps to the map as it came until all of it is there: a few at a time
								if not near[e] and SysTime() - began > 0.006 then late = true break end
								local t = SysTime()
								local all = build(br, 0.005)
								t = SysTime() - t
								if t > 0.05 then MB.Slow("new wall physics", t) end
								if not all and not near[e] then late = true break end
							end
						end
					end
					if late then seen[e], e.mbAtHole = nil, nil end
				end
				if piece and v.z < -14 and SysTime() - ahead < 0.003 then
					local down = math.min(v.z * 5, 0)
					for _, br in ipairs(MB.BrushesIn(W, { ax - 30, ay - 30, az + down }, { bx + 30, by + 30, az })) do
						if (br.hurt or br.touched) and not (br.patch or br).built then build(br, 0.003) break end
					end
					ahead = ahead - 0.001
				end
			end
		end
	end
	for e in pairs(seen) do
		if not near[e] then
			near[e] = true
			e.mbNear = true
			if told < 12 and e:GetClass() ~= "mb_chunk" then told = told + 1 MB.Slow(e:GetClass() .. " comes to a hole") end
			ignoreWorld(e, true, MB.Copies and MB.Copies.pair)
			for _, ph in ipairs(MB.Bodies(e)) do ph:Wake() end
		end
	end
	for e in pairs(near) do
		if not seen[e] and not MB.Copies and IsValid(e) and not e:IsRagdoll() and not e:IsPlayerHolding() and MB.BringBack(e) then continue end
		if not seen[e] then
			near[e] = nil
			if IsValid(e) then e.mbNear, e.mbRound, e.mbFreePos, e.mbSunk = nil, nil, nil, nil ignoreWorld(e, false, IsValid(e.mbPair)) end
		end
	end
end)

-- The answer for two things must never change unless the engine is told at once (CollisionRulesChanged), or the physics of the whole
-- map can break. So: who hits our copies of the map is settled once per thing, and the only thing that ever changes is mbNear / mbIn.
local function hits(o)
	if o.mbHits == nil then
		local c = o:GetClass()
		o.mbHits = not (o:IsPlayer() or o:IsNPC() or o:IsNextBot() or o:IsWeapon() or c:find("^func_") or c:find("door") or c:find("^mb_solid"))
	end
	return o.mbHits
end
hook.Add("ShouldCollide", "mb_physics", function(a, b)
	if a.mbTest or b.mbTest then return a.mbTest == b.mbTest end
	if a:IsWorld() then a, b = b, a end
	if b:IsWorld() then
		if a.mbNear or a.mbIn then return false end
		return
	end
	if a.mbSolid then a, b = b, a end
	if b.mbSolid and not hits(a) then return false end
	if a.mbFrom and b.mbFrom then return false end -- what comes down in collapses would only wedge: a heap that lies into itself costs nothing
	if a.mbSlip and (b.mbSolid and (b.mbTop or 0) > a.mbFoot or b.mbSlip == a.mbSlip) then return false end
	if a.mbLight and (b:IsNPC() or b:IsNextBot()) or b.mbLight and (a:IsNPC() or a:IsNextBot()) then return false end -- flying bits hurt nobody
end)

---- The engine only sends and draws what it thinks you can see. Tell it about the holes. ----

hook.Add("SetupPlayerVisibility", "mb_pvs", function(ply)
	local cuts = MB.Cuts
	if #cuts == 0 then return end
	local eye = ply:EyePos()
	if (ply.mbPvsAt or 0) < CurTime() then
		ply.mbPvsAt = CurTime() + 0.3
		local list = {}
		for i = 1, #cuts do
			local c = cuts[i]
			if c.r > 9 then
				local d = (c.x - eye.x) ^ 2 + (c.y - eye.y) ^ 2 + (c.z - eye.z) ^ 2
				if d < 2500 * 2500 then list[#list + 1] = { d, c } end
			end
		end
		table.sort(list, function(a, b) return a[1] < b[1] end)
		local out = {}
		for i = 1, #list do
			if #out >= 14 then break end
			local c = list[i][2]
			for _, s in ipairs({ 1, -1 }) do -- the open air at both ends
				local far = s == 1 and c.depth + 20 or c.r * 0.5 + 6
				local p = Vector(c.x + c.dx * far * s, c.y + c.dy * far * s, c.z + c.dz * far * s)
				local new = util.IsInWorld(p)
				if new then for _, o in ipairs(out) do if o:DistToSqr(p) < 90 * 90 then new = false break end end end
				if new then out[#out + 1] = p end
			end
		end
		ply.mbPvs = out
	end
	for _, p in ipairs(ply.mbPvs or {}) do AddOriginToPVS(p) end
end)

---- Things lying in a hole have to be sent to the players, too: see mb_beacon. ----

local lit = {}
function MB.Sunken(e) -- is its middle, or its foot, where the engine still sees solid ground?
	local W = MB.World
	local a, b = e:WorldSpaceAABB()
	local x, y = (a.x + b.x) * 0.5, (a.y + b.y) * 0.5
	for _, z in ipairs({ (a.z + b.z) * 0.5, a.z + 1 }) do
		if MB.LeafSolid(W, x, y, z) and MB.GoneAt(x, y, z, 6) then return true end
	end
	return false
end
function MB.Beacons()
	local W = MB.World
	if not W or W.goneCount == 0 and not next(lit) then return end
	local now = CurTime()
	for _, e in ents.Iterator() do
		local c = e:GetClass()
		if c ~= "mb_solid" and c ~= "mb_chunk" and c ~= "mb_beacon" and (e:GetMoveType() == MOVETYPE_VPHYSICS or e:IsPlayer() or e:IsNPC() or e:IsNextBot() or e:IsWeapon()) and not IsValid(e:GetParent()) and not IsValid(e:GetOwner())
			and W.goneCount > 0 and MB.Sunken(e) then
			local l = lit[e]
			if not l or not IsValid(l.b) then
				local b = ents.Create("mb_beacon")
				if IsValid(b) then
					b:SetPos(e:GetPos())
					b:Spawn()
					b:SetParent(e)
					l = { b = b }
					lit[e] = l
				end
			end
			if l then l.at = now end
		end
	end
	for e, l in pairs(lit) do
		if not IsValid(e) or now - l.at > 3 then
			if IsValid(l.b) then l.b:Remove() end
			lit[e] = nil
		end
	end
end
timer.Create("mb_beacons", 0.15, 0, MB.Beacons)
