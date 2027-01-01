AddCSLuaFile()
-- A piece that was cut off the map: a physics object with its real shape, weight and textures.
ENT.Type = "anim"
ENT.PrintName = "Piece of map"
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.DoNotDuplicate = true

function ENT:SetupDataTables() self:NetworkVar("Int", 0, "Drop") end

local MOST, FEW = 10, 3 -- solids in a body: big pieces, loose bits. The engine has to look at every one against every one (see build in sv_physics)
local WAYS = {}
for x = -1, 1 do for y = -1, 1 do for z = -1, 1 do
	local n = math.abs(x) + math.abs(y) + math.abs(z)
	if n > 0 and n < 3 then WAYS[#WAYS + 1] = Vector(x, y, z) end
end end end
-- Too many solids: neighbours become one, where that fills the least air.
local function gather(mesh, vols, most)
	local function group(list)
		local lo, hi, v = Vector(math.huge, math.huge, math.huge), Vector(-math.huge, -math.huge, -math.huge), 0
		for _, i in ipairs(list) do
			v = v + vols[i]
			for _, q in ipairs(mesh[i]) do lo.x, lo.y, lo.z, hi.x, hi.y, hi.z = math.min(lo.x, q.x), math.min(lo.y, q.y), math.min(lo.z, q.z), math.max(hi.x, q.x), math.max(hi.y, q.y), math.max(hi.z, q.z) end
		end
		local s = hi - lo
		return { list = list, s = s, waste = #list > 1 and s.x * s.y * s.z - v or -1 }
	end
	local all = {}
	for i = 1, #mesh do all[i] = i end
	local groups = { group(all) }
	while #groups < most do
		local w
		for i, g in ipairs(groups) do if g.waste > 0 and (not w or g.waste > groups[w].waste) then w = i end end
		if not w then break end
		local g = groups[w]
		local k = g.s.x >= g.s.y and g.s.x >= g.s.z and "x" or g.s.y >= g.s.z and "y" or "z"
		local at = {}
		for _, i in ipairs(g.list) do
			local lo, hi = math.huge, -math.huge
			for _, q in ipairs(mesh[i]) do lo, hi = math.min(lo, q[k]), math.max(hi, q[k]) end
			at[i] = lo + hi
		end
		table.sort(g.list, function(a, b) if at[a] ~= at[b] then return at[a] < at[b] end return a < b end)
		local one, two, half = {}, {}, math.floor(#g.list / 2)
		for n, i in ipairs(g.list) do local t = n <= half and one or two t[#t + 1] = i end
		groups[w], groups[#groups + 1] = group(one), group(two)
	end
	local out = {}
	for _, g in ipairs(groups) do
		if #g.list == 1 then out[#out + 1] = mesh[g.list[1]] else
			local pts, has = {}, {}
			for _, w in ipairs(WAYS) do
				local best, far
				for _, i in ipairs(g.list) do for _, q in ipairs(mesh[i]) do
					local d = q.x * w.x + q.y * w.y + q.z * w.z
					if not far or d > far then best, far = q, d end
				end end
				if not has[best] then
					has[best] = true
					local new = true
					for _, o in ipairs(pts) do if o:DistToSqr(best) < 0.01 then new = false break end end
					if new then pts[#pts + 1] = best end
				end
			end
			if #pts >= 4 then out[#out + 1] = pts end
		end
	end
	return out
end
local function isLight(d) return (d.lump or d.shard) and d.vol < 16000 end
-- Its solid parts round its middle, a hair smaller so that it doesn't jam in its own hole.
local function hull(d, most)
	local mid, mesh, vols = MB.DropCenter(d), {}, {}
	local cut = d.cut or {}
	-- cut out by laser it has hardly any room to move, so its body is a little slimmer sideways
	local slim = cut.kind == "laser" and 0.8 or 0
	local along = Vector(cut.dx or 0, cut.dy or 0, cut.dz or 0)
	-- what the laser cut into many bits is put together again: far less work for the physics
	local of, solids = {}, {}
	for _, t in ipairs(d.list) do
		local l = of[t[1]]
		if not l then l = {} of[t[1]] = l of[#of + 1] = l end
		l[#l + 1] = t[2]
	end
	for _, l in ipairs(of) do
		if #l > 1 and #l <= 250 then l = MB.CSG.Merge(l) end
		for _, p in ipairs(l) do solids[#solids + 1] = p end
	end
	for _, solid in ipairs(solids) do
		local pts = {}
		local c = Vector(MB.CSG.Center(solid))
		for _, f in ipairs(solid) do
			for _, q in ipairs(f.pts) do
				local v = Vector(q[1], q[2], q[3])
				local new = true
				for _, o in ipairs(pts) do if o:DistToSqr(v) < 0.01 then new = false break end end
				if new then pts[#pts + 1] = v end
			end
		end
		if #pts >= 4 and MB.CSG.Thin(solid) > 1.2 then -- one too thin and the engine refuses the lot
			for i, v in ipairs(pts) do
				local p = v - mid + (c - v):GetNormalized() * 0.35
				if slim > 0 then
					local side = p - along * p:Dot(along)
					local l = side:Length()
					if l > 1 then p = p - side * (math.min(slim / l, 0.2)) end
				end
				pts[i] = p
			end
			mesh[#mesh + 1] = pts
			vols[#mesh] = MB.CSG.Volume(solid)
		end
	end
	most = most or isLight(d) and FEW or MOST
	if #mesh > most then -- plenty for a believable tumble; more would only choke the physics
		mesh = gather(mesh, vols, most)
	end
	return mesh
end

if SERVER then
	function ENT:UpdateTransmitState() return TRANSMIT_ALWAYS end -- it starts out inside a wall, where the engine thinks nobody can see it

	-- A piece always gets a body. If the engine won't take its exact shape, then something simpler.
	local function body(self, d, mesh, mat)
		if #mesh > 0 and self:PhysicsInitMultiConvex(mesh, mat) and IsValid(self:GetPhysicsObject()) then return "exact shape" end
		local boxes, lo, hi = {}, Vector(math.huge, math.huge, math.huge), Vector(-math.huge, -math.huge, -math.huge)
		for _, pts in ipairs(mesh) do
			local a, b = Vector(pts[1]), Vector(pts[1])
			for _, v in ipairs(pts) do a.x, a.y, a.z, b.x, b.y, b.z = math.min(a.x, v.x), math.min(a.y, v.y), math.min(a.z, v.z), math.max(b.x, v.x), math.max(b.y, v.y), math.max(b.z, v.z) end
			if #boxes < 32 then boxes[#boxes + 1] = { Vector(a.x, a.y, a.z), Vector(b.x, a.y, a.z), Vector(a.x, b.y, a.z), Vector(b.x, b.y, a.z), Vector(a.x, a.y, b.z), Vector(b.x, a.y, b.z), Vector(a.x, b.y, b.z), Vector(b.x, b.y, b.z) } end
		end
		if #boxes > 0 and self:PhysicsInitMultiConvex(boxes, mat) and IsValid(self:GetPhysicsObject()) then return "boxes" end
		local mid = MB.DropCenter(d)
		for _, t in ipairs(d.list) do
			local a, b = t[2].mn, t[2].mx
			lo.x, lo.y, lo.z, hi.x, hi.y, hi.z = math.min(lo.x, a[1]), math.min(lo.y, a[2]), math.min(lo.z, a[3]), math.max(hi.x, b[1]), math.max(hi.y, b[2]), math.max(hi.z, b[3])
		end
		lo, hi = lo - mid, hi - mid
		for _, k in ipairs({ "x", "y", "z" }) do
			local s = hi[k] - lo[k]
			if s > 3 then lo[k], hi[k] = lo[k] + 0.7, hi[k] - 0.7 elseif s < 1.5 then lo[k], hi[k] = lo[k] - 0.75, hi[k] + 0.75 end
		end
		self:PhysicsInitBox(lo, hi, mat)
		return IsValid(self:GetPhysicsObject()) and "one box"
	end

	local weight = { metal = 0.05, wood = 0.008, plaster = 0.01, dirt = 0.018 }
	local surf = { concrete = "concrete", brick = "brick", plaster = "plaster", tile = "tile", wood = "wood", metal = "metal", dirt = "dirt", rock = "rock" }
	function ENT:Initialize()
		local d = self.drop
		if not d then self:Remove() return end
		self:SetModel("models/hunter/blocks/cube025x025x025.mdl")
		self:SetDrop(d.index)
		if d.cut and d.cut.kind == "drop" then self.mbFrom = d.cut end -- never changes
		local mid = MB.DropCenter(d)
		local mesh, pieces = hull(d, math.min(self.mbMost or MOST, isLight(d) and FEW or MOST)), {}
		self.mbSolids = #mesh
		for _, t in ipairs(d.list) do
			local faces = {}
			for i, f in ipairs(t[2]) do
				local list = {}
				for k, q in ipairs(f.pts) do list[k] = { q[1] - mid.x, q[2] - mid.y, q[3] - mid.z } end
				faces[i] = { f[1], f[2], f[3], f[4] - (f[1] * mid.x + f[2] * mid.y + f[3] * mid.z), pts = list, s = {} }
			end
			pieces[#pieces + 1] = MB.CSG.Bounds(faces)
		end
		self:SetSolid(SOLID_VPHYSICS)
		self.mbBody = body(self, d, mesh, surf[d.cat] or "concrete")
		if not self.mbBody then MB.Slow("piece " .. d.index .. " got no physics") self:Remove() return end
		self:SetMoveType(MOVETYPE_VPHYSICS)
		self:SetSolid(SOLID_VPHYSICS)
		self:EnableCustomCollisions(true)
		self:SetCustomCollisionCheck(true)
		self:DrawShadow(false)
		-- what is small enough to step over or kick aside never stands in anybody's way
		if isLight(d) then self.mbLight = true self:SetCollisionGroup(COLLISION_GROUP_WEAPON) end
		MB.PartsSoon(d)
		local ph = self:GetPhysicsObject()
		if IsValid(ph) then ph:SetMass(math.Clamp(d.vol * (weight[d.cat] or 0.022), 5, 8000)) end
		self.mbProp = { pieces = pieces, base = pieces, vol = d.vol, left = d.vol, cuts = {}, cat = d.cat, dens = IsValid(ph) and ph:GetMass() / d.vol or 0.02 }
	end
	function ENT:OnTakeDamage(d) self:TakePhysicsDamage(d) end
	function ENT:PhysicsCollide(data) if MB.Landed then MB.Landed(self, data) end end
	return
end

local notes = 0
local function note(s)
	notes = notes + 1
	if notes < 100 then file.Append("mapbreaker_pieces.txt", os.date("%d %b %H:%M:%S ") .. game.GetMap() .. " " .. s .. "\n") end
end
MB.PieceNote = note
-- The bare shape, in the stuff it is made of.
local function plainly(d)
	local mid, T = MB.DropCenter(d), {}
	for _, t in ipairs(d.list) do
		for _, f in ipairs(t[2]) do
			local n = Vector(f[1], f[2], f[3])
			local ax, ay, az = math.abs(f[1]), math.abs(f[2]), math.abs(f[3])
			local function v(q)
				local a, b
				if az >= ax and az >= ay then a, b = q[1], q[2] elseif ax >= ay then a, b = q[2], q[3] else a, b = q[1], q[3] end
				return { pos = Vector(q[1], q[2], q[3]) - mid, normal = n, u = a / 128, v = -b / 128, color = color_white }
			end
			for i = 2, #f.pts - 1 do local k = #T T[k + 1], T[k + 2], T[k + 3] = v(f.pts[1]), v(f.pts[i + 1]), v(f.pts[i]) end
		end
	end
	return { { triangles = T, material = MB.InsideFor(MB.Mats[d.cat] and d.cat or "concrete").flash } }
end

-- The fine look, with the ragged edges of the holes it was part of, takes long: worked on in the background.
local looks, look = {}, nil
hook.Add("Think", "mb_looks", function()
	if not look then
		local e = table.remove(looks, 1)
		if not e then return end
		if not IsValid(e) or not e.mbDrop or MB.DropOf(e:GetDrop()) ~= e.mbDrop then return end
		local d = e.mbDrop
		if MB.Breaks(d) and CurTime() < (e.mbFineAt or 0) then looks[#looks + 1] = e return end -- most of these break up before anybody could see the difference
		look = coroutine.create(function()
			local parts = MB.ChunkParts(d, false, true)
			if IsValid(e) and #parts > 0 then e:Look(parts) end
		end)
	end
	local ok, err = MB.ChunkStep(look, 0.0025 * math.max(MB.Ease(), 0.5))
	if not ok then ErrorNoHalt("[Procedural Damage] " .. tostring(err) .. "\n") end
	if not ok or coroutine.status(look) == "dead" then look = nil end
end)
function ENT:Look(parts)
	local lo, hi = Vector(math.huge, math.huge, math.huge), Vector(-math.huge, -math.huge, -math.huge)
	for _, p in ipairs(parts) do for _, v in ipairs(p.triangles) do
		local q = v.pos
		lo.x, lo.y, lo.z = math.min(lo.x, q.x), math.min(lo.y, q.y), math.min(lo.z, q.z)
		hi.x, hi.y, hi.z = math.max(hi.x, q.x), math.max(hi.y, q.y), math.max(hi.z, q.z)
	end end
	self.mbLo, self.mbHi = lo, hi
	self:SetRenderBounds(lo, hi)
	MB.ShowChunk(self, parts)
end

local frame, spent = -1, 0
function ENT:Think()
	MB.FollowBody(self)
	if self.mbParts then MB.Falling(self) end
	if not self.mbParts then
		-- many can come loose at once: a few each frame
		if frame ~= FrameNumber() then frame, spent = FrameNumber(), 0 end
		if spent > 0.004 then return end
		local began = SysTime()
		local d = MB.DropOf(self:GetDrop()) -- our own copy of the same cut
		if d and MB.Ready then
			local ok, parts = pcall(MB.ChunkParts, d, true)
			if not ok or #parts == 0 then
				note("piece " .. self:GetDrop() .. " drawn plainly: " .. tostring(ok and "nothing to draw" or parts))
				parts = plainly(d)
			end
			local n = 0
			for _, p in ipairs(parts) do n = n + #p.triangles / 3 end
			note("piece " .. self:GetDrop() .. " of " .. #d.list .. " parts, " .. d.cat .. ", " .. n .. " triangles, " .. math.Round(d.vol) .. " cubic units")
			if not self.mbHull and not isLight(d) then MB.SetBody(self, hull(d)) end -- nobody bumps into the loose bits
			self:Look(parts)
			self.mbDrop = d
			if not isLight(d) and ok and not d.of then self.mbFineAt = CurTime() + 2.5 looks[#looks + 1] = self end
			MB.PartsSoon(d)
			spent = spent + SysTime() - began
			if MB.Took then MB.Took("pieces", SysTime() - began) end
		elseif MB.Ready then
			self.mbSince = self.mbSince or CurTime()
			if not self.mbTold and CurTime() - self.mbSince > 3 then self.mbTold = true note("piece " .. self:GetDrop() .. " isn't known here, only " .. #MB.Drops) end
		end
	end
end
-- drawn by the prop code once its shape is known; the model itself is only a stand-in, never to be seen
function ENT:Draw(flags) MB.ChunkShadow(self, flags) end
function ENT:DrawTranslucent() end
