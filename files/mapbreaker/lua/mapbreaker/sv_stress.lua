--[[ Structures that lose their hold. After damage the weight of everything round the hole has to find its way to what stands for good,
     through joints that carry only so much (a flow through a net: Dinic). Where it can't, the weakest section shows by itself: there
     the wall cracks, groans, and after a few seconds gives way. ]]
local CSG = MB.CSG
local min, max, abs, sqrt = math.min, math.max, math.abs, math.sqrt
util.AddNetworkString("mb_stress")
util.AddNetworkString("mb_fall")

-- weight per volume, and how much of it one square unit of the material carries when pulled or bent
local heavy = { concrete = 1, brick = 0.9, plaster = 0.4, tile = 1, wood = 0.3, metal = 1.6, rock = 1.1, glass = 0.8, dirt = 0.8 }
local strong = { concrete = 260, brick = 150, plaster = 80, tile = 120, wood = 330, metal = 2600, rock = 300, glass = 60, dirt = 60 }
local MOST, FAR = 1200, 700
local HOLD, HANG = 0.4, 0.5 -- damaged walls are weaker than sound ones, and hanging is worst of all

local dirty, plans, warned, given, tries = {}, {}, {}, {}, {}
local BLOCK, PART = 800000, 1800000 -- a single solid bigger than this never comes down in a collapse, nor more than this at once
local felled = {} -- how much came down lately: { when, volume }
local MUCH = 5000000
local job, stop
local going = {} -- collapses under way

hook.Add("MapBreakerCut", "mb_stress", function(cut, _, att)
	if cut.kind == "snap" or cut.kind == "fail" or not MB.cvStress:GetBool() then return end
	local now, reach = CurTime(), MB.CutReach(cut)
	for _, d in ipairs(dirty) do
		if (d.x - cut.x) ^ 2 + (d.y - cut.y) ^ 2 + (d.z - cut.z) ^ 2 < (d.r + reach) ^ 2 and d.r < 300 then
			d.r = max(d.r, reach + sqrt((d.x - cut.x) ^ 2 + (d.y - cut.y) ^ 2 + (d.z - cut.z) ^ 2))
			d.at, d.att = min(now + 0.35, d.first + 1.5), att or d.att
			return
		end
	end
	if #dirty < 40 then dirty[#dirty + 1] = { x = cut.x, y = cut.y, z = cut.z, r = reach, at = now + 0.35, first = now, att = att } end
end)

local function breath() if SysTime() > stop then coroutine.yield() end end

-- How wide a gap the holes near a joint make together. A single blow of a hammer doesn't bring a wall down, whatever the sums say.
local function gap(lo, hi)
	local sum = 0
	for i = #MB.Cuts, max(#MB.Cuts - 400, 1), -1 do
		local c = MB.Cuts[i]
		if c.kind ~= "snap" and c.kind ~= "drop" and c.kind ~= "fail" and c.r > 5 then
			local r = c.r + 24
			if c.x > lo[1] - r and c.x < hi[1] + r and c.y > lo[2] - r and c.y < hi[2] + r and c.z > lo[3] - r and c.z < hi[3] + r then sum = sum + c.r * 2 end
		end
	end
	return sum
end

-- Where two pieces rest against each other: middle, extent and size of the area, and which way it faces.
local function contact(p, q)
	local c, e, n = {}, {}, 1
	for k = 1, 3 do
		local lo, hi = max(p.mn[k], q.mn[k]), min(p.mx[k], q.mx[k])
		c[k], e[k] = (lo + hi) / 2, max(hi - lo, 0)
	end
	-- it faces the way in which the two overlap least, seen against their own size
	local best = math.huge
	for k = 1, 3 do
		local s = e[k] / max(min(p.mx[k] - p.mn[k], q.mx[k] - q.mn[k]), 0.1)
		if s < best then best, n = s, k end
	end
	return c, e, n, max(e[n % 3 + 1], 0.1) * max(e[(n + 1) % 3 + 1], 0.1)
end

--[[ Returns the parts that hang on by too little: { ratio, w, list (pieces), links (the joints that hold them), x, y, z }. ]]
function MB.Stress(d)
	local W = MB.World
	local list, node = {}, {}
	local function add(b, p)
		local cat = MB.Cat(W, b)
		local x, y, z = CSG.Center(p)
		local t = { b = b, p = p, cat = cat, x = x, y = y, z = z, w = CSG.Volume(p) * (heavy[cat] or 1), e = {} }
		if (x - d.x) ^ 2 + (y - d.y) ^ 2 + (z - d.z) ^ 2 > FAR * FAR or MB.Anchored(b, p) then t.fixed = true end
		node[p] = t
		list[#list + 1] = t
		return t
	end
	for _, b in ipairs(MB.BrushesIn(W, { d.x - d.r, d.y - d.r, d.z - d.r }, { d.x + d.r, d.y + d.r, d.z + d.r })) do
		if b.hurt and not (b.earthly or b.disp or b.sky or b.glass) and #b.pieces < 700 then
			for _, p in ipairs(b.pieces) do if not node[p] then add(b, p) breath() end end
		end
	end
	if #list == 0 then return {} end
	-- joints: { to, room, room at first, the same joint the other way round, where, extent, facing }
	local S, D = { e = {} }, { e = {} } -- weight comes in at S and is carried off at D
	local function join(t, u, there, back, c, e, k)
		local a, b = { t = u, r = there, f = there, c = c, e = e, k = k }, { t = t, r = back, f = back, c = c, e = e, k = k }
		a.o, b.o = b, a
		t.e[#t.e + 1], u.e[#u.e + 1] = a, b
		return a
	end
	local at = 1
	while list[at] do
		local t = list[at]
		t.i = at
		at = at + 1
		breath()
		if #list > MOST then t.fixed = true end -- too much to look at: what lies beyond is taken to stand
		if not t.fixed then
			for _, u in ipairs(MB.Neighbours(t.p)) do
				if not u[1].glass then
					local o = node[u[2]] or add(u[1], u[2])
					if o.fixed or not o.i or o.i > t.i then
						local c, e, k, area = contact(t.p, o.p)
						local s = area * min(strong[t.cat] or 200, strong[o.cat] or 200) * HOLD * (MB.Charred and MB.Charred(c[1], c[2], c[3]) or 1)
						-- standing on something a wall carries far more than hanging from it
						join(t, o, s * (k == 3 and (o.z < t.z and 5 or HANG) or 1), s * (k == 3 and (t.z < o.z and 5 or HANG) or 1), c, e, k)
					end
				end
			end
		end
	end
	local ins, all = {}, { S }
	for _, t in ipairs(list) do
		all[#all + 1] = t
		if t.fixed then join(t, D, math.huge, 0) else ins[#ins + 1] = join(S, t, t.w, 0) end
	end
	all[#all + 1] = D
	local function level()
		for _, t in ipairs(all) do t.l, t.at = nil, 1 end
		S.l = 0
		local q, i = { S }, 1
		while q[i] do
			local t = q[i]
			i = i + 1
			for _, a in ipairs(t.e) do if a.r > 0.01 and not a.t.l then a.t.l = t.l + 1 q[#q + 1] = a.t end end
			if i % 50 == 0 then breath() end
		end
		return D.l
	end
	local function push()
		local path, n, t = {}, 0, S
		while true do
			if t == D then
				local f = math.huge
				for i = 1, n do f = min(f, path[i].r) end
				local cut
				for i = n, 1, -1 do
					local a = path[i]
					a.r, a.o.r = a.r - f, a.o.r + f
					if a.r <= 0.01 then cut = i end
				end
				n, t = cut - 1, path[cut].o.t
				breath()
			else
				local a = t.e[t.at]
				while a and not (a.r > 0.01 and a.t.l == t.l + 1) do t.at = t.at + 1 a = t.e[t.at] end
				if a then n = n + 1 path[n] = a t = a.t
				elseif t == S then return
				else
					t.l = -1
					t = path[n].o.t
					n = n - 1
					t.at = t.at + 1
				end
			end
		end
	end
	local out, taken = {}, {}
	-- first with everything ten times as heavy: that brings out every weak section. Then ever closer to the truth.
	for _, times in ipairs({ 10, 4, 1.6, 1 }) do
		for _, t in ipairs(all) do for _, a in ipairs(t.e) do a.r = a.f end end
		for _, a in ipairs(ins) do a.r = a.f * times end
		while level() do push() end
		local left = 0
		for _, a in ipairs(ins) do left = left + a.r end
		if left < 1 then break end -- everything finds its way
		-- what can still be reached is cut off from what stands
		local seen = {}
		for _, s in ipairs(list) do
			if s.l and not s.fixed and not seen[s] then
				breath()
				local part, links, i, w, wx, wy, cap, cx, cy, hurt = { s }, {}, 1, 0, 0, 0, 0, 0, 0, false
				local lo, hi, side = { math.huge, math.huge, math.huge }, { -math.huge, -math.huge, -math.huge }, 0
				seen[s] = true
				while part[i] do
					local t = part[i]
					i = i + 1
					w, wx, wy = w + t.w, wx + t.w * t.x, wy + t.w * t.y
					for _, a in ipairs(t.e) do
						local o = a.t
						if o ~= S and o ~= D then
							if o.l and not o.fixed then if not seen[o] then seen[o] = true part[#part + 1] = o end
							else
								links[#links + 1] = { c = a.c, e = a.e, k = a.k, s = a.f, cat = t.cat }
								cap, cx, cy = cap + a.f, cx + a.c[1] * a.f, cy + a.c[2] * a.f
								if a.k ~= 3 then side = side + a.f end
								if t.b.hurt or o.b.hurt then hurt = true end
								for k = 1, 3 do lo[k], hi[k] = min(lo[k], a.c[k] - a.e[k] / 2), max(hi[k], a.c[k] + a.e[k] / 2) end
							end
						end
					end
				end
				if cap > 0 and w > 1500 and hurt then
					cx, cy = cx / cap, cy / cap
					local arm = sqrt((wx / w - cx) ^ 2 + (wy / w - cy) ^ 2)
					-- one that sticks out bends at its root: the thinner there, the worse
					local wide = side > cap / 2 and max(hi[3] - lo[3], 1) or max(sqrt((hi[1] - lo[1]) ^ 2 + (hi[2] - lo[2]) ^ 2), 1)
					local ratio = w / cap * (1 + min(arm / wide * 0.5, 9))
					local new = ratio > 0.6
					for _, t in ipairs(part) do if taken[t] then new = false break end end
					if new then
						for _, t in ipairs(part) do taken[t] = true end
						out[#out + 1] = { ratio = ratio, w = w, list = part, links = links, lo = lo, hi = hi, x = cx, y = cy, z = (lo[3] + hi[3]) / 2 }
					end
				end
			end
		end
	end
	table.sort(out, function(a, b) return a.ratio > b.ratio end)
	return out
end

local function tell(x, y, z, size, along, time, level, cat)
	net.Start("mb_stress")
	net.WriteVector(Vector(x, y, z))
	net.WriteFloat(size)
	net.WriteUInt(along, 2)
	net.WriteFloat(time)
	net.WriteFloat(level)
	net.WriteString(cat)
	net.WriteUInt(math.random(1, 65535), 16)
	net.SendPVS(Vector(x, y, z))
end

local function judge(d)
	local n = 0
	for _, t in ipairs(MB.Stress(d)) do
		-- joints close together count as one, and none is mentioned twice
		local spots, of = {}, {}
		for _, l in ipairs(t.links) do
			local key = math.floor(l.c[1] / 40) .. "," .. math.floor(l.c[2] / 40) .. "," .. math.floor(l.c[3] / 40)
			local o = of[key]
			if not o then o = { key = key, s = 0, cat = l.cat, mn = { math.huge, math.huge, math.huge }, mx = { -math.huge, -math.huge, -math.huge } } of[key] = o spots[#spots + 1] = o end
			o.s = o.s + l.s
			for k = 1, 3 do o.mn[k], o.mx[k] = min(o.mn[k], l.c[k] - l.e[k] / 2), max(o.mx[k], l.c[k] + l.e[k] / 2) end
		end
		table.sort(spots, function(a, b) return a.s > b.s end)
		local id = spots[1].key
		local falls = t.ratio > 1
		local place = math.floor(t.x / 96) .. "," .. math.floor(t.y / 96) .. "," .. math.floor(t.z / 96)
		if falls then -- a massive block doesn't come down because something next to it broke
			local loose = 0
			for _, l in ipairs(t.list) do
				local v = CSG.Volume(l.p)
				if v <= BLOCK then loose = loose + v end
				breath()
			end
			local wide = sqrt((t.hi[1] - t.lo[1]) ^ 2 + (t.hi[2] - t.lo[2]) ^ 2)
			if loose < 1500 or gap(t.lo, t.hi) < math.Clamp(wide * 0.4, 70, 220) * (MB.Charred and MB.Charred(t.x, t.y, t.z) or 1) then falls, t.ratio = false, min(t.ratio, 0.9) end
		end
		if falls and not plans[id] then
			tries[place] = (tries[place] or 0) + 1
			if tries[place] > 4 then falls = false t.ratio = 0 end -- it has crumbled enough
		end
		if falls and not plans[id] or not falls and t.ratio > 0 and (warned[id] or 0) < t.ratio - 0.15 then
			local time = falls and math.Clamp(4.5 / t.ratio, 1.2, 4.5) + math.Rand(0, 0.8) or 2.5
			if falls then plans[id] = { list = t.list, spots = spots, at = CurTime() + time, att = d.att } else warned[id] = t.ratio end
			for i = 1, min(#spots, 6) do
				local o = spots[i]
				local e, along = {}, 1
				for k = 1, 3 do e[k] = o.mx[k] - o.mn[k] if e[k] > e[along] then along = k end end
				local size = math.Clamp(sqrt(e[1] ^ 2 + e[2] ^ 2 + e[3] ^ 2) * 1.2, 22, 130)
				tell((o.mn[1] + o.mx[1]) / 2, (o.mn[2] + o.mx[2]) / 2, (o.mn[3] + o.mx[3]) / 2, size, along, time, falls and 1 or math.Clamp((t.ratio - 0.45) * 1.6, 0.2, 0.9), o.cat)
			end
			n = n + 1
			if n >= 4 then return end
		end
	end
end

--[[ It gives way: one joint after the other tears, the weakest first, so that the part sags, hangs on by the last one and then
     tips over that. The material along each joint crumbles. ]]
local function standing(plan)
	for _, t in ipairs(plan.list) do
		for _, p in ipairs(t.b.pieces or {}) do if p == t.p then return true end end
	end
end
local function part(plan)
	local list = {}
	local most = min(#plan.spots, 2) -- each of these holes means painting the whole wall anew: two of them make the edge ragged enough
	for i = most, 1, -1 do -- spots come with the strongest first
		local o = plan.spots[i]
		local c, e, thin, long = {}, {}, 1, 1
		for k = 1, 3 do c[k], e[k] = (o.mn[k] + o.mx[k]) / 2, o.mx[k] - o.mn[k] if e[k] < e[thin] then thin = k end end
		long = thin % 3 + 1
		for k = 1, 3 do if k ~= thin and e[k] > e[long] then long = k end end
		local through = 6 - thin - long -- from one face of the wall to the other
		local count = math.Clamp(math.ceil(e[long] / 60), 1, 2)
		local r = math.Clamp(e[long] / count / 2 * 1.3, max(e[thin] / 2 + 2, 4), 70)
		for n = 1, count do
			local at, dir = { c[1], c[2], c[3] }, { 0, 0, 0 }
			at[long] = at[long] + ((n - 0.5) / count - 0.5) * e[long]
			at[through] = at[through] - e[through] / 2 - 0.5
			dir[through] = 1
			list[#list + 1] = { kind = "fail", pos = Vector(at[1], at[2], at[3]), dir = Vector(dir[1], dir[2], dir[3]), r = r, depth = e[through] + 4, attacker = plan.att }
		end
	end
	local o = plan.spots[1]
	plan.last = Vector((o.mn[1] + o.mx[1]) / 2, (o.mn[2] + o.mx[2]) / 2, (o.mn[3] + o.mx[3]) / 2)
	local w, mid, cat = 0, Vector(), plan.spots[1].cat
	for _, t in ipairs(plan.list) do w, mid = w + t.w, mid + Vector(t.x, t.y, t.z) * t.w end
	mid = mid * (1 / max(w, 1))
	net.Start("mb_fall")
	net.WriteVector(mid)
	net.WriteFloat(w ^ (1 / 3))
	net.WriteString(cat)
	net.SendPVS(mid)
	going[#going + 1] = { plan = plan, list = list, i = 1, at = 0 }
end
local function letFall(plan) -- what is left of the part after the joints crumbled
	local all, list = {}, {}
	local function add(p)
		local v = CSG.Volume(p)
		if v > BLOCK then return end
		local x, y, z = CSG.Center(p)
		breath()
		local far = math.huge
		for _, o in ipairs(plan.spots) do
			local d = 0
			for k, q in ipairs({ x, y, z }) do d = d + max(o.mn[k] - q, q - o.mx[k], 0) ^ 2 end
			far = min(far, d)
		end
		all[#all + 1] = { x, y, z, v, far }
	end
	local of = {}
	for _, t in ipairs(plan.list) do
		local o = of[t.b]
		if not o then o = { was = {} } of[t.b] = o end
		o.was[#o.was + 1] = t.p
		o[t.p] = true
	end
	for b, o in pairs(of) do
		for _, p in ipairs(b.pieces or {}) do
			if o[p] then add(p) else
				local x, y, z = CSG.Center(p)
				breath()
				for _, w in ipairs(o.was) do if CSG.Contains(w, x, y, z, 0.01) then add(p) break end end
			end
		end
	end
	-- what is nearest to the break comes first
	table.sort(all, function(a, b) return a[5] < b[5] end)
	local sum = 0
	for i, t in ipairs(all) do
		if i > 1500 or i > 1 and sum + t[4] > PART then break end
		sum = sum + t[4]
		for k = 1, 4 do list[#list + 1] = t[k] end
	end
	if #list > 0 then felled[#felled + 1] = { CurTime(), sum } MB.DropPart(list, plan.last, plan.att, plan.burnt) end
end
local function goOn(now)
	for k = #going, 1, -1 do
		local g = going[k]
		if now >= g.at then
			local cut = g.list[g.i]
			if not cut then
				if MB.Waiting() == 0 then
					g.co = g.co or coroutine.create(function() letFall(g.plan) end)
					stop = SysTime() + 0.002
					local ok, err = coroutine.resume(g.co)
					if not ok then ErrorNoHalt("[Procedural Damage] " .. tostring(err) .. "\n") end
					if not ok or coroutine.status(g.co) == "dead" then table.remove(going, k) end
				end
			else
				MB.Cut(cut)
				given[#given + 1] = now
				g.i = g.i + 1
				g.at = now + math.Rand(0.1, 0.2)
			end
		end
	end
end

--[[ A wall (or beam, or floor) that the fire has eaten the strength out of: what is left of it near a place buckles at its foot
     and comes down. What stood on it then follows by itself. ]]
local burnt = 0
function MB.BurnDown(b, pos, att)
	local W = MB.World
	if b.glass or b.sky or b.disp or b.earthly then return false end
	local near = {}
	for _, p in ipairs(MB.Pieces(b)) do
		local v = CSG.Volume(p)
		if v > 300 and v <= BLOCK and not MB.Anchored(b, p) then
			local x, y, z = CSG.Center(p)
			near[#near + 1] = { b = b, p = p, x = x, y = y, z = z, v = v, w = v * (heavy[MB.Cat(W, b)] or 1), d = (x - pos.x) ^ 2 + (y - pos.y) ^ 2 + (z - pos.z) ^ 2 }
		end
	end
	table.sort(near, function(p, q) return p.d < q.d end)
	local list, sum, lo, hi = {}, 0, { math.huge, math.huge, math.huge }, { -math.huge, -math.huge, -math.huge }
	for i, t in ipairs(near) do
		if i > 1 and (t.d > 260 * 260 or sum + t.v > PART * 0.6) then break end
		sum = sum + t.v
		list[i] = t
		for k = 1, 3 do lo[k], hi[k] = min(lo[k], t.p.mn[k]), max(hi[k], t.p.mx[k]) end
	end
	if sum < 4000 then return false end
	local wall = hi[3] - lo[3] > 40
	if wall then hi[3] = lo[3] + 12 end
	burnt = burnt + 1
	local cat, time = MB.Cat(W, b), math.Rand(2.5, 4)
	plans["fire" .. burnt] = { list = list, spots = { { key = "fire" .. burnt, s = 1, cat = cat, mn = lo, mx = hi } }, at = CurTime() + time, att = att, burnt = true }
	local along = hi[1] - lo[1] > hi[2] - lo[2] and 1 or 2
	tell((lo[1] + hi[1]) / 2, (lo[2] + hi[2]) / 2, (lo[3] + hi[3]) / 2, math.Clamp(hi[along] - lo[along], 30, 130), along, time, 1, cat)
	return true
end

function MB.ClearStress() dirty, plans, warned, given, tries, going, felled, job = {}, {}, {}, {}, {}, {}, {}, nil end
hook.Add("Tick", "mb_stress", function()
	if not MB.Ready or not MB.World or MB.Cutting() then return end
	local now = CurTime()
	goOn(now)
	for key, plan in pairs(plans) do
		if now >= plan.at then
			plans[key] = nil
			while given[1] and given[1] < now - 12 do table.remove(given, 1) end
			while felled[1] and felled[1][1] < now - 12 do table.remove(felled, 1) end
			local sum = 0
			for _, f in ipairs(felled) do sum = sum + f[2] end
			if sum < MUCH and #given < 26 and #MB.Cuts < MB.cvMax:GetInt() * 0.8 then -- a chain of collapses comes to an end some time
				if standing(plan) then part(plan) end -- unless it has gone in the meantime
			end
		end
	end
	if job then
		if job.cuts ~= #MB.Cuts then -- the wall changed while we were at it
			job.d.at, job.d.tries = now + 0.4, (job.d.tries or 0) + 1
			if job.d.tries < 6 then dirty[#dirty + 1] = job.d end
			job = nil
			return
		end
		stop = SysTime() + 0.002
		local ok, err = coroutine.resume(job.co)
		if not ok then ErrorNoHalt("[Procedural Damage] " .. tostring(err) .. "\n") end
		if not ok or coroutine.status(job.co) == "dead" then job = nil end
		return
	end
	if MB.World.pending then return end -- in the middle of an outline
	for i, d in ipairs(dirty) do
		if now >= d.at then
			table.remove(dirty, i)
			job = { d = d, cuts = #MB.Cuts, co = coroutine.create(function() judge(d) end) }
			return
		end
	end
end)
