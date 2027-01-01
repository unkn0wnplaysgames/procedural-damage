-- Making the holes. The server and every client run exactly this with the same numbers.
local CSG = MB.CSG
local floor, max, min, abs, sqrt = math.floor, math.max, math.min, math.abs, math.sqrt
local RC = 128 -- grid for what has been taken out
MB.Cuts = MB.Cuts or {}
MB.Drops = MB.Drops or {} -- pieces that came off, in the order they did (the same on server and clients)

function MB.Start(W)
	W.gone, W.goneCount, W.pending = {}, 0, nil
	MB.Cuts, MB.Drops = {}, {}
	if SERVER then
		MB.NativeStart(W)
		W.cats = {}
		for i, t in pairs(W.texdata) do W.cats[i] = MB.Categorise(t.name) end
		MB.Ready = true
		hook.Run("MapBreakerReady")
	else
		MB.Pic.Start(W)
		MB.ClientStart(W)
	end
end

function MB.Cat(W, b)
	if b.sky then return "sky" end
	if not b.cat then
		b.cat = b.tex and W.cats[b.tex.id] or "concrete"
		if b.glass and b.cat ~= "metal" then b.cat = "glass" end
	end
	return b.cat
end

function MB.Pieces(b)
	local p = b.pieces
	if not p then p = { b.base } b.pieces = p end
	return p
end

-- What has been dug out, filed by place.
local function addGone(W, p, soft)
	p.soft = soft -- terrain: the engine still stands there even with the DLL
	W.goneCount = W.goneCount + 1
	local a, b = p.mn, p.mx
	for x = floor((a[1] - 1) / RC), floor((b[1] + 1) / RC) do for y = floor((a[2] - 1) / RC), floor((b[2] + 1) / RC) do for z = floor((a[3] - 1) / RC), floor((b[3] + 1) / RC) do
		local k = MB.HashKey(x, y, z)
		local t = W.gone[k]
		if t then t[#t + 1] = p else W.gone[k] = { p } end
	end end end
end

-- The dug-out solid at a point, if any.
function MB.GoneAt(x, y, z, e)
	local W = MB.World
	if not W or not W.gone then return end
	local t = W.gone[MB.HashKey(floor(x / RC), floor(y / RC), floor(z / RC))]
	if not t then return end
	for i = 1, #t do if CSG.Contains(t[i], x, y, z, e or 0.1) then return t[i] end end
end

-- Does a box touch anything that has been dug out?
function MB.GoneInBox(ax, ay, az, bx, by, bz, soft)
	local W = MB.World
	if not W or W.goneCount == 0 then return false end
	for x = floor(ax / RC), floor(bx / RC) do for y = floor(ay / RC), floor(by / RC) do for z = floor(az / RC), floor(bz / RC) do
		local t = W.gone[MB.HashKey(x, y, z)]
		if t then
			for i = 1, #t do
				local p = t[i]
				local a, b = p.mn, p.mx
				if (p.soft or not soft) and a[1] < bx and b[1] > ax and a[2] < by and b[2] > ay and a[3] < bz and b[3] > az then
					local hit = true
					for k = 1, #p do
						local f = p[k]
						local nx, ny, nz = f[1], f[2], f[3]
						if nx * (nx > 0 and ax or bx) + ny * (ny > 0 and ay or by) + nz * (nz > 0 and az or bz) > f[4] then hit = false break end
					end
					if hit then return true end
				end
			end
		end
	end end end
	return false
end

--[[ The solid that is taken out for collision: a faceted bowl that sits just within the ragged one you see (cl_shape). ]]
--[[ A laser cut is a flat slot. Its seed holds the angle it runs at, r is half its length.
     WAIT is added to the seed while an outline isn't finished: nothing comes loose until the last cut of it, and then all at once. ]]
local KERF = 0.9
local WAIT = 2 ^ 25
MB.LaserWait = WAIT
function MB.LaserBox(cut)
	local dx, dy, dz = cut.dx, cut.dy, cut.dz
	local l = sqrt(dx * dx + dy * dy + dz * dz)
	dx, dy, dz = dx / l, dy / l, dz / l
	local ux, uy, uz, vx, vy, vz = CSG.Basis(dx, dy, dz)
	local turn = cut.seed % WAIT / 1e6
	local c, s = math.cos(turn), math.sin(turn)
	local ax, ay, az, bx, by, bz = ux * c + vx * s, uy * c + vy * s, uz * c + vz * s, vx * c - ux * s, vy * c - uy * s, vz * c - uz * s
	local side = { cut = cut }
	local a, b, d = ax * cut.x + ay * cut.y + az * cut.z, bx * cut.x + by * cut.y + bz * cut.z, dx * cut.x + dy * cut.y + dz * cut.z
	local box = CSG.FromPlanes({ { ax, ay, az, a + cut.r, side }, { -ax, -ay, -az, cut.r - a, side }, { bx, by, bz, b + KERF, side }, { -bx, -by, -bz, KERF - b, side },
		{ dx, dy, dz, d + cut.depth, side }, { -dx, -dy, -dz, 2 - d, side } }, 4000, cut.x, cut.y, cut.z)
	return box, { ax, ay, az, bx, by, bz, dx, dy, dz }, KERF
end

local function cutters(cut, fit)
	if cut.kind == "laser" then return { (MB.LaserBox(cut)) } end
	local rnd = MB.Random(cut.seed)
	local r, d, q = cut.r * fit.w, cut.depth * fit.d, fit.q
	local dx, dy, dz = cut.dx, cut.dy, cut.dz
	local k = min(r, d) * 0.08
	local x, y, z = cut.x - dx * k, cut.y - dy * k, cut.z - dz * k
	local ux, uy, uz, vx, vy, vz = CSG.Basis(dx, dy, dz)
	local ru, rv = MB.Grain(fit, r, uz, vz)
	local side = { cut = cut }
	local planes = {}
	local function add(a, b, c, tight) -- touching the ideal shape in this direction
		local nx, ny, nz = ux * a + vx * b + dx * c, uy * a + vy * b + dy * c, uz * a + vz * b + dz * c
		local l = sqrt(nx * nx + ny * ny + nz * nz)
		nx, ny, nz, a, b, c = nx / l, ny / l, nz / l, a / l, b / l, c / l
		local wide, deep = sqrt(a * a * ru * ru + b * b * rv * rv), abs(c) * d
		local m = max(wide, deep)
		planes[#planes + 1] = { nx, ny, nz, nx * x + ny * y + nz * z + tight * m * ((wide / m) ^ q + (deep / m) ^ q) ^ (1 / q), side }
	end
	local n = r < 14 and 6 or 8
	local turn = rnd(0, 6.283)
	for i = 1, n do
		local a = turn + (i + rnd(-0.15, 0.15)) / n * 6.2832
		add(math.cos(a) * r / ru, math.sin(a) * r / rv, 0.08, rnd(0.82, 0.92))
	end
	if r > 9 or fit.p < 1.5 or d > r * 1.6 then
		local m = r > 9 and n - 3 or 4
		for i = 1, m do
			local a = turn + 0.4 + i / m * 6.2832
			add(math.cos(a) * r / ru, math.sin(a) * r / rv, 0.95 * r / max(d, 1), rnd(0.84, 0.92))
		end
	end
	add(rnd(-0.1, 0.1) * min(r / d, 1), rnd(-0.1, 0.1) * min(r / d, 1), 1, 0.9)
	planes[#planes + 1] = { -dx, -dy, -dz, -(dx * x + dy * y + dz * z) + max(r * 0.5, 2), side }
	return { CSG.FromPlanes(planes, 4000, x, y, z) }
end

-- Half widths along the two axes of a hole: wood splits along its grain, which runs upwards.
function MB.Grain(fit, r, uz, vz)
	if fit.along == 1 then return r, r end
	if abs(uz) > abs(vz) then return r * fit.along, r * fit.across end
	return r * fit.across, r * fit.along
end

MB.Cutters = cutters

--[[ A big hole in a wall full of holes is a lot of work, and somebody who hosts does it twice, as server and as player. So it is done
     in portions (MB.CutStart, MB.CutStep). What others look at, the pieces of a wall, only ever changes as a whole. ]]
local stopAt = math.huge
local function rest() if SysTime() > stopAt then coroutine.yield() end end
local work
function MB.Cutting() return work ~= nil end
function MB.DropCut() work = nil end
function MB.CutStart(cut, done)
	local w = { done = done, steps = 0 }
	w.co = coroutine.create(function() w.out = { MB.ApplyCut(cut) } end)
	work = w
end
function MB.CutStep(budget) -- true once it is finished
	local w = work
	if not w then return true end
	w.steps = w.steps + 1
	stopAt = SysTime() + budget
	local ok, err = coroutine.resume(w.co)
	stopAt = math.huge
	if not ok then ErrorNoHalt("[Procedural Damage] " .. tostring(err) .. "\n") end
	if ok and coroutine.status(w.co) ~= "dead" then return false end
	work = nil
	local o = w.out or {}
	w.done(o[1], o[2], o[3], o[4])
	return true
end
function MB.FinishCut() while work do MB.CutStep(math.huge) end end

-- Loose bits: whatever is no longer joined to something that stands.
local function touching(a, b)
	if not CSG.Overlap(a, b, 0.4) then return false end
	for i = 1, #a do -- a face plane with all of b clearly in front keeps them apart
		local f = a[i]
		local nx, ny, nz, d = f[1], f[2], f[3], f[4] + 0.4
		local out = true
		for k = 1, #b do
			local pts = b[k].pts
			for j = 1, #pts do local q = pts[j] if q[1] * nx + q[2] * ny + q[3] * nz < d then out = false break end end
			if not out then break end
		end
		if out then return false end
	end
	return true
end

MB.Touching = touching

-- Joined for real: two flat areas against each other, not just a corner.
local function joined(a, b)
	local an, ax, bn, bx = a.mn, a.mx, b.mn, b.mx
	local wide = 0
	for k = 1, 3 do
		local o = min(ax[k], bx[k]) - max(an[k], bn[k])
		if o < -0.4 then return false end
		if o > 1 then wide = wide + 1 end
	end
	return wide >= 2 and touching(a, b) and touching(b, a)
end

--[[ Which pieces a piece is joined to is worked out once and remembered. "back" lists who remembers a piece:
     when it is cut or gone, those have to look again. A reset of the map makes everything remembered worthless (age). ]]
local age = 0
local function neighbours(W, p)
	if p.age ~= age then p.age, p.adj, p.back, p.loose = age, nil, nil, nil end
	if p.adj then return p.adj end
	local adj = {}
	local ax, ay, az, bx, by, bz = p.mn[1] - 0.4, p.mn[2] - 0.4, p.mn[3] - 0.4, p.mx[1] + 0.4, p.mx[2] + 0.4, p.mx[3] + 0.4
	for _, o in ipairs(MB.BrushesIn(W, { p.mn[1] - 1, p.mn[2] - 1, p.mn[3] - 1 }, { p.mx[1] + 1, p.mx[2] + 1, p.mx[3] + 1 })) do
		rest()
		local list = MB.Pieces(o)
		for i = 1, #list do
			local q = list[i]
			local a, b = q.mn, q.mx
			if q ~= p and a[1] <= bx and b[1] >= ax and a[2] <= by and b[2] >= ay and a[3] <= bz and b[3] >= az and joined(p, q) then
				if q.age ~= age then q.age, q.adj, q.back, q.loose = age, nil, nil, nil end
				adj[#adj + 1] = { o, q }
				q.back = q.back or {}
				q.back[p] = true
			end
		end
	end
	p.adj = adj
	return adj
end
local function forget(p)
	if p.age ~= age then return end
	for x in pairs(p.back or {}) do x.adj = nil end
	p.back, p.adj = nil, nil
end

-- Things that never fall: the ground, the sky, and whatever leans on the solid outside of the map.
local function anchored(W, b, p)
	if b.earthly or b.sky or b.disp then return true end
	if p.mx[1] - p.mn[1] > 2600 or p.mx[2] - p.mn[2] > 2600 then return true end
	if p.age == age and p.loose then return false end -- it leant on nothing before, and nothing grows back
	for i = 1, #p do
		local f = p[i]
		if f.s and f.s.orig then
			local x, y, z = 0, 0, 0
			local n = #f.pts
			for k = 1, n do local q = f.pts[k] x, y, z = x + q[1], y + q[2], z + q[3] end
			x, y, z = x / n + f[1] * 0.6, y / n + f[2] * 0.6, z / n + f[3] * 0.6
			if MB.LeafSolid(W, x, y, z) and not MB.GoneAt(x, y, z, 0.2) and not MB.SolidAt(x, y, z) then return true end
		end
	end
	if p.age == age then p.loose = true end
	return false
end

function MB.Neighbours(p) return neighbours(MB.World, p) end
function MB.Anchored(b, p) return anchored(MB.World, b, p) end

local MOST, MOSTBRUSHES = 3000, 400 -- anything joined to more pieces than this counts as standing
--[[ Finds groups of pieces, over any number of brushes, that nothing holds up any more. ]]
local function fallen(W, seeds)
	local state, groups = {}, {}
	for _, s in ipairs(seeds) do
		if not state[s[2]] then
			local list, held, at, brushes, count = { s }, false, 1, { [s[1]] = true }, 1
			state[s[2]] = list
			while at <= #list and not held do
				rest()
				local b, p = list[at][1], list[at][2]
				at = at + 1
				if #list > MOST or count > MOSTBRUSHES or anchored(W, b, p) then held = true break end
				for _, t in ipairs(neighbours(W, p)) do
					local o, q = t[1], t[2]
					if state[q] ~= list then
						if state[q] then held = true break end -- reached something known to stand
						state[q] = list
						list[#list + 1] = t
						if not brushes[o] then brushes[o] = true count = count + 1 end
					end
				end
			end
			if not held then groups[#groups + 1] = list end
		end
	end
	return groups
end

--[[ Cut round with the laser, a part comes loose whatever its size, and whatever it stands on, hangs from or carries: those joints
     break. Only the wall or floor it was part of can hold it, and that is what the laser goes through: a wall made of several solids
     side by side counts as one. So from each part of a cut solid we walk on through that wall. Parts that meet again some way round
     are still joined. Of those that don't, the largest is what stays.
     b: a solid the laser went through. taken: pieces that are falling already. ]]
local function along(p, x, y, z)
	local lo, hi = math.huge, -math.huge
	for i = 1, #p do
		local pts = p[i].pts
		for k = 1, #pts do local q = pts[k] local e = q[1] * x + q[2] * y + q[3] * z if e < lo then lo = e end if e > hi then hi = e end end
	end
	return lo, hi
end
local function beside(a, b, m) -- closer than m to each other
	if not CSG.Overlap(a, b, m) then return false end
	for side = 1, 2 do
		for i = 1, #a do
			local f = a[i]
			local nx, ny, nz, d = f[1], f[2], f[3], f[4] + m
			local out = true
			for k = 1, #b do
				local pts = b[k].pts
				for j = 1, #pts do local q = pts[j] if q[1] * nx + q[2] * ny + q[3] * nz < d then out = false break end end
				if not out then break end
			end
			if out then return false end
		end
		a, b = b, a
	end
	return true
end
-- rid: what the laser took out of b. Only what lies along that can have been parted by it: a wall that an explosion had
-- already torn in two doesn't come down because of a scratch.
local function cutOut(W, b, taken, groups, cut, rid)
	local x, y, z = cut.dx, cut.dy, cut.dz
	local l0, h0 = along(b.base, x, y, z)
	local thick, plate = h0 - l0, { [b] = true }
	local function same(r, p, q) -- does the wall go on in this solid?
		if plate[r] == nil then
			plate[r] = false
			if not (r.earthly or r.sky or r.disp or r.glass ~= b.glass) then
				local lo, hi = along(r.base, x, y, z)
				plate[r] = hi - lo < thick * 1.5 + 8
			end
		end
		if not plate[r] then return false end
		if abs(z) < 0.5 and (q.mx[3] <= p.mn[3] + 0.5 or p.mx[3] <= q.mn[3] + 0.5) then return false end -- one stands on the other
		local al, ah = along(p, x, y, z)
		local bl, bh = along(q, x, y, z)
		return min(ah, bh) - max(al, bl) > 0.5 * min(ah - al, bh - bl)
	end
	local all, group = {}, {}
	local function add(g, o, p)
		group[p] = g
		g[#g + 1] = { o, p }
		g.vol = g.vol + CSG.Volume(p)
		for k = 1, 3 do g.mn[k], g.mx[k] = min(g.mn[k], p.mn[k]), max(g.mx[k], p.mx[k]) end
		g.size = sqrt((g.mx[1] - g.mn[1]) ^ 2 + (g.mx[2] - g.mn[2]) ^ 2 + (g.mx[3] - g.mn[3]) ^ 2)
	end
	for _, p in ipairs(b.pieces) do
		if not taken[p] and not group[p] then -- everything that still hangs together within this solid
			local g = { vol = 0, at = 1, mn = { math.huge, math.huge, math.huge }, mx = { -math.huge, -math.huge, -math.huge } }
			add(g, b, p)
			local i = 1
			while g[i] do
				for _, t in ipairs(neighbours(W, g[i][2])) do
					if t[1] == b and not taken[t[2]] and not group[t[2]] then add(g, b, t[2]) end
				end
				i = i + 1
			end
			for _, t in ipairs(g) do
				for _, r in ipairs(rid or {}) do if beside(t[2], r, 1.5) then g.cut = true break end end
				if g.cut then break end
			end
			if g.cut then all[#all + 1] = g end
		end
	end
	while #all > 1 do
		local main = all[1]
		for i = 2, #all do
			local g = all[i]
			if g.size > main.size + 1 or g.size > main.size - 1 and g.vol > main.vol then main = g end
		end
		local g -- the next one to walk on from
		for i = 1, #all do if all[i] ~= main and all[i][all[i].at] then g = all[i] break end end
		if not g then
			for i = 1, #all do
				local o = all[i]
				if o ~= main then
					o.torn = true
					groups[#groups + 1] = o
					for _, t in ipairs(o) do taken[t[2]] = true end
				end
			end
			return
		end
		local o, p = g[g.at][1], g[g.at][2]
		g.at = g.at + 1
		for _, t in ipairs(neighbours(W, p)) do
			local r, q = t[1], t[2]
			local h = group[q]
			if h ~= g and not taken[q] and (r == o or same(r, p, q)) then
				if h then -- joined after all
					if #h > #g then g, h = h, g end
					for _, u in ipairs(h) do add(g, u[1], u[2]) end
					
					for i = 1, #all do
						if all[i] == h then
							if g.cut then table.remove(all, i) else g.cut = true all[i] = g end
							break
						end
					end
				else add(g, r, q) end
			end
		end
	end
end

--[[ What was cut out comes away as one thing: all layers of the wall together, with whatever sits on it or in it. ]]
local function together(W, groups, taken)
	local of, torn = {}, {}
	for _, g in ipairs(groups) do if g.torn then torn[#torn + 1] = g for _, t in ipairs(g) do of[t[2]] = g end end end
	for _, g in ipairs(torn) do
		local i = 1
		while g[i] and not g.into do
			for _, t in ipairs(neighbours(W, g[i][2])) do
				local h = of[t[2]]
				if h and h ~= g then
					for _, u in ipairs(h) do g[#g + 1] = u of[u[2]] = g end
					h.into = g
					for k = 1, 3 do g.mn[k], g.mx[k] = min(g.mn[k], h.mn[k]), max(g.mx[k], h.mx[k]) end
				end
			end
			i = i + 1
		end
	end
	for i = #groups, 1, -1 do if groups[i].into then table.remove(groups, i) end end
	local stands = {}
	for _, g in ipairs(groups) do
		if g.torn then
			local i = 1
			while g[i] do
				for _, t in ipairs(neighbours(W, g[i][2])) do
					local r, q = t[1], t[2]
					if not taken[q] and not stands[q] and not (r.earthly or r.sky or r.disp) then
						local inside = true
						for k = 1, 3 do if q.mn[k] < g.mn[k] - 2 or q.mx[k] > g.mx[k] + 2 then inside = false end end
						local list, seen, at, held = { t }, { [q] = true }, 1, false
						while not inside and list[at] do
							local o, p = list[at][1], list[at][2]
							at = at + 1
							if #list > 400 or stands[p] or anchored(W, o, p) then held = true break end
							for _, u in ipairs(neighbours(W, p)) do
								if not seen[u[2]] and not taken[u[2]] then seen[u[2]] = true list[#list + 1] = u end
							end
						end
						if held then for _, u in ipairs(list) do stands[u[2]] = true end
						else for _, u in ipairs(list) do g[#g + 1] = u taken[u[2]] = true end end
					end
				end
				i = i + 1
			end
		end
	end
end

-- Does a whole side of a rest against p? Touching at a corner is not enough.
local function leans(a, p)
	if not CSG.Overlap(a, p, 0.4) then return false end
	for i = 1, #a do
		local pts, x, y, z = a[i].pts, 0, 0, 0
		for _, q in ipairs(pts) do x, y, z = x + q[1], y + q[2], z + q[3] end
		if CSG.Contains(p, x / #pts, y / #pts, z / #pts, 0.1) then return true end
	end
	return false
end

-- Crumbs of a laser cut are no longer solid but still in the picture. Those the wall doesn't hold any more go from there too.
local function sweep(b)
	local left, todo = {}, {}
	for _, c in ipairs(b.scraps) do
		local held = false
		for _, p in ipairs(b.pieces) do if touching(c, p) and touching(p, c) then held = true break end end
		if held then todo[#todo + 1] = c else left[#left + 1] = c end
	end
	local at = 1
	while todo[at] and #left > 0 do -- held by one that is held
		for i = #left, 1, -1 do
			if touching(todo[at], left[i]) and touching(left[i], todo[at]) then todo[#todo + 1] = table.remove(left, i) end
		end
		at = at + 1
	end
	if #left == 0 then return end
	b.scraps, b.fallen = todo, b.fallen or {}
	for _, c in ipairs(left) do c.slack = 0.3 b.fallen[#b.fallen + 1] = c end
end

---- What breaks off ----

--[[ Nothing just vanishes: lumps of what a blow took out become objects of their own, and a part that collapses comes down in pieces.
     All of it follows from the cut alone, so the server and every player arrive at the same ones. ]]
local BREAK = { shard = true } -- the side of a face where something broke in two
local lumpy = { -- how many, how big, from what size of hole on
	blast = function(r) return math.Clamp(floor(r / 8), 2, 8), math.Clamp(r * 0.17, 5, 12) end,
	breach = function(r) return math.Clamp(floor(r / 9), 2, 6), math.Clamp(r * 0.17, 5, 11) end,
	smash = function(r) return 3, math.Clamp(r * 0.2, 4, 10) end,
	fail = function(r) return r > 16 and 1 or 0, 7 end,
	sledge = function() return 2, 5.5 end,
	pick = function() return 1, 4.5 end,
	shovel = function() return 2, 5.5 end,
}
local function inside(p, rnd, far) -- a place in a solid
	local x, y, z = CSG.Center(p)
	local f = p[min(floor(rnd(0, #p)) + 1, #p)]
	local q = f.pts[min(floor(rnd(0, #f.pts)) + 1, #f.pts)]
	local k = rnd(0, far)
	return x + (q[1] - x) * k, y + (q[2] - y) * k, z + (q[3] - z) * k
end
local function lumps(cut, outs)
	local f = lumpy[cut.kind]
	if not f or #outs == 0 then return end
	local n, size = f(cut.r)
	if n < 1 then return end
	rest()
	local all, total = {}, 0
	for _, o in ipairs(outs) do
		local v = CSG.Volume(o[2])
		if v > 60 and o[3] ~= "glass" and o[3] ~= "sky" then all[#all + 1] = { o, v } total = total + v end
	end
	if #all == 0 then return end
	local rnd = MB.Random(cut.seed + 77)
	for i = 1, n do
		local at, t = (i - rnd(0, 1)) / n * total, all[#all]
		for k = 1, #all do at = at - all[k][2] if at <= 0 then t = all[k] break end end
		local o = t[1]
		local p, x, y, z = o[2], inside(o[2], rnd, 0.6)
		local h = size * rnd(0.55, 1.2) * (o[3] == "metal" and 0.7 or 1) / 2
		local side = { cut = cut }
		for k = 1, 8 do -- a block with broken corners
			local a, b = k <= 6 and (k <= 4 and k * 1.5708 or 0) or rnd(0, 6.283), k == 5 and 1.35 or k == 6 and -1.35 or k > 6 and rnd(-1, 1) or 0
			a, b = a + rnd(-0.35, 0.35), b + rnd(-0.2, 0.2)
			local nx, ny, nz = math.cos(a) * math.cos(b), math.sin(a) * math.cos(b), math.sin(b)
			p = p and CSG.Split(p, nx, ny, nz, nx * x + ny * y + nz * z + h * (k > 6 and rnd(0.9, 1.2) or rnd(0.75, 1.1)), side)
		end
		if p and CSG.Thin(p) > 2 then
			local v = CSG.Volume(p)
			if v > 20 then MB.Drops[#MB.Drops + 1] = { list = { { o[1], p, o[3] } }, vol = v, cat = o[3], cut = cut, index = #MB.Drops + 1, lump = i } end
		end
		rest()
	end
end

-- Cracks something into n pieces: each keeps what lies nearest to one of a few spots in it.
local function crack(list, vol, n, rnd)
	local spots = {}
	local vols = {}
	for i, t in ipairs(list) do vols[i] = CSG.Volume(t[2]) end
	for i = 1, n do
		local at, t = (i - rnd(0.2, 0.8)) / n * vol, list[#list]
		for k = 1, #list do at = at - vols[k] if at <= 0 then t = list[k] break end end
		local x, y, z = inside(t[2], rnd, 0.85)
		spots[i] = { x, y, z, list = {}, vol = 0, by = {} }
	end
	for _, t in ipairs(list) do
		local p = t[2]
		for i, s in ipairs(spots) do
			rest()
			local q = p
			for k, o in ipairs(spots) do
				if k ~= i and q then
					local nx, ny, nz = o[1] - s[1], o[2] - s[2], o[3] - s[3]
					local l = sqrt(nx * nx + ny * ny + nz * nz)
					if l > 1 then
						nx, ny, nz = nx / l, ny / l, nz / l
						q = CSG.Split(q, nx, ny, nz, (nx * (o[1] + s[1]) + ny * (o[2] + s[2]) + nz * (o[3] + s[3])) / 2, BREAK)
					elseif k < i then q = nil end
				end
			end
			if q then
				local v = CSG.Volume(q)
				if v > 8 then
					s.list[#s.list + 1] = { t[1], q, t[3] }
					s.vol, s.by[t[3]] = s.vol + v, (s.by[t[3]] or 0) + v
				end
			end
		end
	end
	return spots
end
local function mostly(s, main)
	local cat, most = main, 0
	for _, t in ipairs(s.list) do if s.by[t[3]] > most then cat, most = t[3], s.by[t[3]] end end
	return cat
end

-- A part that came loose comes down in a few big slabs. They break up when they hit the ground (MB.Parts).
local function shards(cut, list, vol, main, broken)
	local n = main == "metal" and 1 or math.Clamp(math.ceil(vol / (main == "wood" and 60000 or cut.kind == "drop" and 60000 or 30000)), 1, cut.kind == "drop" and 6 or 4)
	if cut.kind == "laser" or n < 2 then return { { list = list, vol = vol, cat = main } } end
	local spots = crack(list, vol, n, MB.Random(cut.seed + 991))
	local out = {}
	for _, s in ipairs(spots) do
		if s.vol > 250 then
			out[#out + 1] = { list = s.list, vol = s.vol, cat = mostly(s, main), shard = true }
		else
			for _, t in ipairs(s.list) do t[2].fell = true broken[t[3]] = broken[t[3]] or {} table.insert(broken[t[3]], t[2]) end
		end
	end
	return out
end

--[[ What a slab breaks into when it hits the ground hard. It follows from the slab alone, so the server only has to say that it broke.
     The number of such a bit: that of the slab, and PART times its own. ]]
local PART = 100000
function MB.Breaks(d) return not (d.of or d.lump) and d.vol > 8000 and d.vol < 3e6 and d.cat ~= "metal" and d.cat ~= "glass" and not (d.cut and d.cut.kind == "laser") end
local function split(d)
	local n = d.cat == "wood" and math.Clamp(math.Round(d.vol / 16000), 2, 3) or math.Clamp(math.Round(d.vol / 14000), 2, 4)
	local out, m = {}, MB.DropCenter(d)
	for i, s in ipairs(crack(d.list, d.vol, n, MB.Random(d.cut.seed + 313 + floor(m.x) * 7 + floor(m.y) * 131 + floor(m.z) * 17))) do
		if s.vol > 150 then out[#out + 1] = { list = s.list, vol = s.vol, cat = mostly(s, d.cat), shard = true, of = d, cut = d.cut, index = d.index + PART * i } end
	end
	d.parts = out
end
function MB.Parts(d)
	if not d.parts then
		local was = stopAt
		stopAt = math.huge
		split(d)
		stopAt = was
	end
	return d.parts
end
function MB.DropOf(index)
	local d = MB.Drops[index % PART]
	if index < PART or not d then return d end
	for _, s in ipairs(MB.Parts(d)) do if s.index == index then return s end end
end
-- Worked out while it is still falling, a little at a time.
local soon, now = {}, nil
function MB.PartsSoon(d) if MB.Breaks(d) and not d.parts then soon[#soon + 1] = d end end
hook.Add(SERVER and "Tick" or "Think", "mb_parts", function()
	if not now then
		local d = table.remove(soon, 1)
		if not d or d.parts then return end
		now = coroutine.create(function() split(d) end)
	end
	stopAt = SysTime() + 0.001
	local ok, err = coroutine.resume(now)
	stopAt = math.huge
	if not ok then ErrorNoHalt("[Procedural Damage] " .. tostring(err) .. "\n") end
	if not ok or coroutine.status(now) == "dead" then now = nil end
end)

-- What is to come down in a collapse. The server says which solids (cut.list: a place in each, and its size); a repair may have changed some.
local function chosen(W, cut)
	local mine, all, groups, L = {}, {}, {}, cut.list or {}
	for i = 1, #L - 3, 4 do
		rest()
		local x, y, z, v = L[i], L[i + 1], L[i + 2], L[i + 3]
		local best, off = nil, v * 0.02 + 1
		for _, b in ipairs(MB.BrushesIn(W, { x - 0.1, y - 0.1, z - 0.1 }, { x + 0.1, y + 0.1, z + 0.1 })) do
			if not (b.earthly or b.disp or b.sky or b.glass) then
				for _, p in ipairs(MB.Pieces(b)) do
					if not mine[p] and CSG.Contains(p, x, y, z, 0.05) then
						local o = abs(CSG.Volume(p) - v)
						if o < off then best, off = { b, p }, o end
					end
				end
			end
		end
		if best then mine[best[2]] = best all[#all + 1] = best end
	end
	for _, t in ipairs(all) do -- what hangs together falls together
		if mine[t[2]] then
			mine[t[2]] = nil
			local list, at = { t, torn = true }, 1
			while list[at] do
				for _, u in ipairs(neighbours(W, list[at][2])) do
					if mine[u[2]] then list[#list + 1] = mine[u[2]] mine[u[2]] = nil end
				end
				at = at + 1
				rest()
			end
			groups[#groups + 1] = list
		end
	end
	return groups
end

--[[ cut = { x,y,z, dx,dy,dz, r, depth, seed, kind }. Returns what broke, by material: { cat = { convex solids } }. ]]
function MB.ApplyCut(cut)
	local W = MB.World
	if not W then return end
	local reach = MB.CutReach(cut) + 4
	local mn, mx = { cut.x - reach, cut.y - reach, cut.z - reach }, { cut.x + reach, cut.y + reach, cut.z + reach }
	MB.Cuts[#MB.Cuts + 1] = cut
	local sets, broken, changed, outs, rid = {}, {}, {}, {}, {}
	if cut.kind == "snap" then -- only breaks bars and pipes that lie bare
		local r = cut.r
		mn, mx = { cut.x - r, cut.y - r, cut.z - r }, { cut.x + r, cut.y + r, cut.z + r }
		for _, b in ipairs(MB.BrushesIn(W, mn, mx)) do
			if b.cuts then
				b.cuts[#b.cuts + 1] = cut
				b.snapped = b.snapped or {}
				b.snapped[#b.snapped + 1] = cut
				changed[b] = true
			end
		end
		return broken, changed, mn, mx
	end
	local drop = cut.kind == "drop"
	local function set(cat)
		local s = MB.Fit(cut.kind, cat)
		if not s then return end
		if not sets[s] then
			local c = cutters(cut, s)
			local lo, hi = { math.huge, math.huge, math.huge }, { -math.huge, -math.huge, -math.huge }
			for _, p in pairs(c) do for k = 1, 3 do lo[k], hi[k] = min(lo[k], p.mn[k]), max(hi[k], p.mx[k]) end end
			c.mn, c.mx = lo, hi
			sets[s] = c
		end
		return sets[s]
	end
	-- earth first, so there is something behind what is about to go
	local any = set("dirt") or set("concrete") or set("metal")
	local hits = {}
	for _, b in ipairs(MB.BrushesIn(W, mn, mx)) do
		local c = set(MB.Cat(W, b))
		if c and CSG.Overlap(c, b) then hits[#hits + 1] = b end
	end
	local wait = cut.kind == "laser" and cut.seed >= WAIT
	local pending = cut.kind == "laser" and not wait and W.pending
	if not drop and (not any or #hits == 0 and not pending) then return broken, changed end
	local lo, hi = { math.huge, math.huge, math.huge }, { -math.huge, -math.huge, -math.huge }
	for _, c in pairs(sets) do for k = 1, 3 do lo[k], hi[k] = min(lo[k], c.mn[k]), max(hi[k], c.mx[k]) end end
	local fresh = not drop and MB.FillEarth(W, lo, hi)
	if fresh then
		if CLIENT then -- holes made earlier may reach into this earth as well
			for i = 1, #MB.Cuts - 1 do
				local o = MB.Cuts[i]
				local far = o.kind ~= "snap" and o.kind ~= "drop" and MB.CutReach(o)
				if far and o.x - far < hi[1] + 200 and o.x + far > lo[1] - 200 and o.y - far < hi[2] + 200 and o.y + far > lo[2] - 200 and o.z - far < hi[3] + 200 and o.z + far > lo[3] - 200 then
					for _, b in ipairs(fresh) do
						local fit = MB.Fit(o.kind, MB.Cat(W, b))
						local blob = fit and MB.Shape.Blob(o, fit)
						if blob and MB.Shape.Near(blob, b) then b.marks = b.marks or {} b.marks[#b.marks + 1] = blob end
					end
				end
			end
		end
		for _, b in ipairs(fresh) do
			for _, o in ipairs(MB.BrushesIn(W, { b.mn[1] - 1, b.mn[2] - 1, b.mn[3] - 1 }, { b.mx[1] + 1, b.mx[2] + 1, b.mx[3] + 1 })) do for _, p in ipairs(MB.Pieces(o)) do p.adj = nil end end
		end
		for _, b in ipairs(fresh) do changed[b] = true local c = set("dirt") if c and CSG.Overlap(c, b) then hits[#hits + 1] = b end end
	end
	for _, b in ipairs(hits) do
		local cat = MB.Cat(W, b)
		local c = set(cat)
		local P, did, old = MB.Pieces(b), false, {}
		for _, cutter in pairs(c) do
			if type(cutter) == "table" and cutter.mn then
				local nxt = {}
				for i = 1, #P do
					rest()
					local left, out = CSG.Subtract(P[i], cutter, cutter[1].s)
					if left then
						did = true
						old[#old + 1] = P[i]
						b.removed = b.removed or {}
						b.removed[#b.removed + 1] = out
						addGone(W, out, b.disp)
						broken[cat] = broken[cat] or {}
						table.insert(broken[cat], out)
						outs[#outs + 1] = { b, out, cat }
						if cut.kind == "laser" then rid[b] = rid[b] or {} table.insert(rid[b], out) end
						for _, r in ipairs(left) do
							-- slivers crumble
							local a, z = r.mn, r.mx
							local thin = min(z[1] - a[1], z[2] - a[2], z[3] - a[3])
							if thin < 0.6 or CSG.Volume(r) < (cat == "glass" and 6 or #P > 90 and 260 or 30) then
								b.removed[#b.removed + 1] = r
								addGone(W, r, b.disp)
								if cut.kind == "laser" then b.scraps = b.scraps or {} b.scraps[#b.scraps + 1] = r table.insert(rid[b], r) end
							else nxt[#nxt + 1] = r end
						end
					else nxt[#nxt + 1] = P[i] end
				end
				P = nxt
			end
		end
		if did then
			for i = 1, #old do forget(old[i]) end
			b.pieces = P
			b.hurt = true
			changed[b] = true
			b.cuts = b.cuts or {}
			b.cuts[#b.cuts + 1] = cut
		end
	end
	local fell -- the room it leaves
	-- What has been cut loose drops out of the map and becomes an object of its own
	if wait then
		W.pending = W.pending or { rid = {} }
		for b, list in pairs(rid) do
			local all = W.pending.rid[b] or {}
			W.pending.rid[b] = all
			for _, r in ipairs(list) do all[#all + 1] = r end
		end
		for _, b in ipairs(hits) do if changed[b] and not W.pending[b] then W.pending[b] = true W.pending[#W.pending + 1] = b end end
	elseif MB.cvCollapse:GetBool() then
		local hits = hits
		if pending then
			W.pending, cut.ends = nil, true
			for b, list in pairs(pending.rid) do
				rid[b] = rid[b] or {}
				for _, r in ipairs(list) do table.insert(rid[b], r) end
			end
			hits = { unpack(hits) }
			for _, b in ipairs(hits) do pending[b] = nil end
			for _, b in ipairs(pending) do if pending[b] and b.pieces then hits[#hits + 1] = b changed[b] = true end end
		end
		local seeds = {}
		for _, b in ipairs(hits) do
			if changed[b] and not b.earthly and not b.disp and not b.sky and #b.pieces < 1500 then
				for _, p in ipairs(b.pieces) do seeds[#seeds + 1] = { b, p } end
			end
		end
		local groups = drop and chosen(W, cut) or fallen(W, seeds)
		if drop and groups[1] then cut.ends = true end
		if cut.kind == "laser" then
			local taken = {}
			for _, list in ipairs(groups) do for _, t in ipairs(list) do taken[t[2]] = true end end
			for _, b in ipairs(hits) do
				if changed[b] and not b.earthly and not b.disp and not b.sky and #b.pieces < 1500 then cutOut(W, b, taken, groups, cut, rid[b]) end
			end
			together(W, groups, taken)
		end
		local at = 1
		while groups[at] do
			local list = groups[at]
			at = at + 1
			fell = fell or { mn = { math.huge, math.huge, math.huge }, mx = { -math.huge, -math.huge, -math.huge } }
			for _, t in ipairs(list) do for k = 1, 3 do fell.mn[k], fell.mx[k] = min(fell.mn[k], t[2].mn[k] - 4), max(fell.mx[k], t[2].mx[k] + 4) end end
			local vol, gone, main, mv = 0, {}, nil, 0
			for _, t in ipairs(list) do
				local b, p = t[1], t[2]
				local v, cat = CSG.Volume(p), MB.Cat(W, b)
				vol = vol + v
				if v > mv then main, mv = cat, v end
				gone[p] = true
				p.off = age
				b.removed = b.removed or {}
				b.removed[#b.removed + 1] = p
				b.hurt = true
				b.fallen = b.fallen or {}
				if cut.kind == "laser" then p.slack = 0.3 end -- comes out exactly along the line
				b.fallen[#b.fallen + 1] = p
				for i = #(b.scraps or {}), 1, -1 do -- crumbs along the cut go with it
					if leans(b.scraps[i], p) then
						b.scraps[i].slack = 0.3
						b.fallen[#b.fallen + 1] = table.remove(b.scraps, i)
					end
				end
				addGone(W, p)
				changed[b] = true
				t[3] = cat
				for k = 1, 3 do lo[k], hi[k] = min(lo[k], p.mn[k]), max(hi[k], p.mx[k]) end
			end
			for _, t in ipairs(list) do
				local b, keep = t[1], {}
				for _, p in ipairs(b.pieces) do if not gone[p] then keep[#keep + 1] = p end end
				b.pieces = keep
			end
			if list.torn then -- what only this part held up comes down as well
				local next, wait = {}, {}
				for i = at, #groups do for _, t in ipairs(groups[i]) do wait[t[2]] = true end end
				for _, t in ipairs(list) do
					for _, u in ipairs(neighbours(W, t[2])) do
						local o = u[1]
						if not (gone[u[2]] or u[2].off == age or o.earthly or o.sky or o.disp) then next[#next + 1] = u end
					end
				end
				for _, t in ipairs(list) do forget(t[2]) end
				for _, g in ipairs(fallen(W, next)) do
					local new = true -- one still waiting its turn looks after its own neighbours
					for _, t in ipairs(g) do if wait[t[2]] then new = false break end end
					if new then groups[#groups + 1] = g end
				end
			end
			if vol > (cut.kind == "laser" and 40 or 500) and main ~= "glass" then
				for _, s in ipairs(shards(cut, list, vol, main, broken)) do
					s.cut, s.index = cut, #MB.Drops + 1
					MB.Drops[#MB.Drops + 1] = s
				end
			else
				for _, t in ipairs(list) do
					broken[t[3]] = broken[t[3]] or {}
					t[2].fell = true
					table.insert(broken[t[3]], t[2])
				end
			end
		end
	end
	if drop and not next(changed) then return broken, changed end
	lumps(cut, outs)
	for b in pairs(changed) do if b.scraps and b.scraps[1] and b.pieces then rest() sweep(b) end end
	rest()
	if CLIENT then -- what the hole looks like, for every solid it reaches
		local far = MB.CutReach(cut)
		for _, b in ipairs(MB.BrushesIn(W, { cut.x - far, cut.y - far, cut.z - far }, { cut.x + far, cut.y + far, cut.z + far })) do
			local fit = MB.Fit(cut.kind, MB.Cat(W, b))
			if fit then
				local o = MB.Shape.Blob(cut, fit)
				if MB.Shape.Near(o, b) then
					b.marks = b.marks or {}
					b.marks[#b.marks + 1] = o
					changed[b] = true
					for k = 1, 3 do lo[k], hi[k] = min(lo[k], max(o.mn[k], b.mn[k])), max(hi[k], min(o.mx[k], b.mx[k])) end
				end
			end
		end
	end
	-- everything next to the hole may show sides nobody was ever meant to see
	for _, b in ipairs(MB.BrushesIn(W, { lo[1] - 2, lo[2] - 2, lo[3] - 2 }, { hi[1] + 2, hi[2] + 2, hi[3] + 2 })) do
		-- a new value each time something big is gone: more light may reach it now
		if not b.touched or fell and not b.disp and CSG.Overlap(fell, b) then
			b.touched = #MB.Cuts
			changed[b] = true
			if fell and CLIENT and b.looks then b.opened = b.opened or {} b.opened[#b.opened + 1] = fell end
		end
		if CLIENT and MB.Pic.Widen(b, lo, hi) then changed[b] = true end
		b.lit = b.lit or cut
	end
	return broken, changed, lo, hi
end

function MB.Reset()
	age = age + 1
	MB.DropCut()
	local W = MB.World
	MB.Cuts, MB.Drops = {}, {}
	if not W then return end
	if SERVER then MB.NativeReset() else MB.Pic.Reset() MB.Look.Clear() MB.Lamp.Reset() end
	W.gone, W.goneCount, W.earth, W.pending = {}, 0, {}, nil
	local keep = {}
	local function clean(t) for i = #t, 1, -1 do if t[i].earthly then table.remove(t, i) end end end
	for _, b in ipairs(W.brushes) do
		if not b.earthly then
			keep[#keep + 1] = b
			-- what an untouched wall remembers of its neighbours would keep everything that was ever cut there
			local p = rawget(b, "base")
			if p then p.adj, p.back, p.loose, p.age = nil, nil, nil, nil end
			b.pieces, b.removed, b.touched, b.hurt, b.lit, b.marks, b.fallen, b.looks, b.inner, b.cuts, b.snapped, b.scraps, b.flat, b.opened, b.open, b.lampSaw = nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil
		end
	end
	W.brushes = keep
	clean(W.big)
	for _, t in pairs(W.grid) do clean(t) end
end
