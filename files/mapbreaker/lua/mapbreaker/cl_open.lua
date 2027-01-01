--[[ Where holes lead. The engine only draws what it thinks can be seen from where you stand. Behind a hole that may be too
     little, and drawing the whole map instead is slow. So every hole is looked into once to find out which rooms it opens to,
     and the slow ways are only taken when a hole in view really shows something the engine would leave out. ]]
local min, max, sqrt, band, floor = math.min, math.max, math.sqrt, bit.band, math.floor
local O = { Stats = { frames = 0, all = 0, sky = 0 } }
MB.Open = O

---- What the map says can be seen from where ----

-- Out of the map file: which cluster and area each leaf belongs to, and the table of who sees whom.
function O.Read(W, leafs, lsz, vis)
	local byte = string.byte
	W.cluster, W.area = {}, {}
	for i = 0, #leafs / lsz - 1 do
		local a, b, c, d = byte(leafs, i * lsz + 5, i * lsz + 8)
		local k = a + b * 256
		W.cluster[i] = k > 32767 and -1 or k
		W.area[i] = (c + d * 256) % 512
	end
	W.vis = #vis > 4 and vis or nil
	W.sees = {}
end

local function int(s, o) local a, b, c, d = s:byte(o + 1, o + 4) return a + b * 256 + c * 65536 + d * 16777216 end
local function row(W, c) -- one byte for eight clusters
	local r = W.sees[c]
	if r then return r end
	r = {}
	local v = W.vis
	local n = int(v, 0)
	local size, o = floor((n + 7) / 8), int(v, 4 + c * 8) + 1
	while #r < size do
		local b = v:byte(o)
		if not b then break end
		if b ~= 0 then r[#r + 1] = b o = o + 1 else
			for _ = 1, v:byte(o + 1) or size do r[#r + 1] = 0 end
			o = o + 2
		end
	end
	W.seesN = (W.seesN or 0) + 1
	if W.seesN > 200 then W.sees, W.seesN, W.more = {}, 1, nil end
	W.sees[c] = r
	return r
end
function O.Sees(W, a, b) -- can b be seen from a?
	if not W.vis or a < 0 or b < 0 then return true end
	return band(row(W, a)[floor(b / 8) + 1] or 0, bit.lshift(1, b % 8)) ~= 0
end
-- Would somebody at b see more than somebody at a?
local function more(W, a, b)
	if not W.vis or a == b then return false end
	W.more = W.more or {}
	local key = a * 65536 + b
	local m = W.more[key]
	if m == nil then
		local p, q = row(W, a), row(W, b)
		m = false
		for i = 1, #q do if band(q[i], bit.bnot(p[i] or 0)) ~= 0 then m = true break end end
		W.more = W.more or {}
		W.more[key] = m
	end
	return m
end

-- Does the map as it came block this line? Only its thick walls count, just like for the engine.
local function blocked(W, ax, ay, az, bx, by, bz)
	local stack, n = { { W.head, ax, ay, az, bx, by, bz } }, 1
	while n > 0 do
		local t = stack[n]
		stack[n] = nil n = n - 1
		local c, x, y, z, u, v, w = t[1], t[2], t[3], t[4], t[5], t[6], t[7]
		while c >= 0 do
			local d = W.nodes[c]
			local p, q = d[1] * x + d[2] * y + d[3] * z - d[4], d[1] * u + d[2] * v + d[3] * w - d[4]
			if p >= 0 and q >= 0 then c = d[5] elseif p < 0 and q < 0 then c = d[6] else
				local f = p / (p - q)
				local mx, my, mz = x + (u - x) * f, y + (v - y) * f, z + (w - z) * f
				n = n + 1
				stack[n] = { p >= 0 and d[6] or d[5], mx, my, mz, u, v, w }
				c = p >= 0 and d[5] or d[6]
				u, v, w = mx, my, mz
			end
		end
		if band(W.leafContents[-1 - c] or 1, 1) == 1 and (x - u) ^ 2 + (y - v) ^ 2 + (z - w) ^ 2 > 0.01 then return true end
	end
	return false
end
O.Blocked = blocked

---- Holes ----

-- spots: { x, y, z, r, exits, root }. Touching ones are one cave, whose exits are kept at its root.
local spots, todo, cuts, done = {}, {}, nil, 0
local grid, G = {}, 128
local fell = {}
local dirs = {}
for x = -1, 1 do for y = -1, 1 do for z = -1, 1 do
	local l = sqrt(x * x + y * y + z * z)
	if l > 0 then dirs[#dirs + 1] = { x / l, y / l, z / l } end
end end end

local function root(s) while s.up do if s.up.up then s.up = s.up.up end s = s.up end return s end
local function join(a, b)
	a, b = root(a), root(b)
	if a == b then return end
	if #b.all > #a.all then a, b = b, a end
	b.up = a
	for _, s in ipairs(b.all) do a.all[#a.all + 1] = s end
	for _, e in ipairs(b.exits) do O.AddExit(a, e) end
	b.all, b.exits = nil, nil
end

local seesSky = util.IsSkyboxVisibleFromPoint or function() return true end
function O.AddExit(g, e)
	for _, o in ipairs(g.exits) do
		if o.cluster == e.cluster and o.sky == e.sky and (o.x - e.x) ^ 2 + (o.y - e.y) ^ 2 + (o.z - e.z) ^ 2 < 90 * 90 then o.r, o.far = max(o.r, e.r), o.far or e.far return end
	end
	if #g.exits < 48 then g.exits[#g.exits + 1] = e end
end

-- Looks out of a hole in all directions.
local function probe(W, s)
	local g = root(s)
	local x, y, z
	for _, p in ipairs(s.from) do if not MB.SolidAt(p[1], p[2], p[3]) then x, y, z = p[1], p[2], p[3] break end end
	if not x then return end
	local far = s.r * 1.7 + 30
	for _, d in ipairs(dirs) do
		local f = MB.Sweep(x, y, z, x + d[1] * far, y + d[2] * far, z + d[3] * far)
		local l = f * far
		for k = 0, l, 14 do
			local px, py, pz = x + d[1] * k, y + d[2] * k, z + d[3] * k
			local solid, leaf = MB.LeafSolid(W, px, py, pz)
			if not solid then
				-- a bit farther on it stands clear of the wall
				if k + 10 < l then local q = k + 10 local sx, sy, sz = x + d[1] * q, y + d[2] * q, z + d[3] * q local so, le = MB.LeafSolid(W, sx, sy, sz) if not so then px, py, pz, leaf = sx, sy, sz, le end end
				-- through the hole one may see past what even this room knows of
				local long, mine = nil, W.cluster[leaf] or -1
				if f == 1 then
					local L = 2600
					local ex, ey, ez = x + d[1] * L, y + d[2] * L, z + d[3] * L
					local h = MB.Sweep(px, py, pz, ex, ey, ez)
					for _, t in ipairs({ 0.99, 0.6, 0.3 }) do
						local so, le = MB.LeafSolid(W, px + (ex - px) * h * t, py + (ey - py) * h * t, pz + (ez - pz) * h * t)
						local c = W.cluster[le] or -1
						if not so and c >= 0 and not O.Sees(W, mine, c) then long = true break end
					end
				end
				O.AddExit(g, { far = long, x = px, y = py, z = pz, r = s.r, cluster = W.cluster[leaf] or -1, area = W.area[leaf] or 0, sky = seesSky(Vector(px, py, pz)) })
				break
			end
		end
	end
end

local function add(x, y, z, r, from)
	local s = { x = x, y = y, z = z, r = r, from = from, exits = {} }
	s.all = { s }
	spots[#spots + 1] = s
	local a, b, c = floor(x / G), floor(y / G), floor(z / G)
	local k = math.ceil(r / G) + 1
	local again = 0
	if k < 4 then
		for i = a - k, a + k do for j = b - k, b + k do for l = c - k, c + k do
			for _, o in ipairs(grid[i .. "," .. j .. "," .. l] or {}) do
				if (o.x - x) ^ 2 + (o.y - y) ^ 2 + (o.z - z) ^ 2 < ((o.r + r) * 1.05) ^ 2 then
					join(s, o)
					-- it may see farther now
					if not o.waits and again < 8 then again = again + 1 o.waits = true todo[#todo + 1] = o end
				end
			end
		end end end
	end
	local key = a .. "," .. b .. "," .. c
	grid[key] = grid[key] or {}
	table.insert(grid[key], s)
	s.waits = true
	table.insert(todo, 1, s)
end

function O.Clear() spots, todo, done, grid, fell = {}, {}, 0, {}, {} end

-- Takes in what is new; ms: how long it may take.
function O.Step(ms)
	local W = MB.World
	if not W or not W.cluster then return end
	if cuts ~= MB.Cuts then O.Clear() cuts = MB.Cuts end
	local stop = SysTime() + ms / 1000
	while done < #cuts and SysTime() < stop do
		done = done + 1
		local c = cuts[done]
		if c.kind ~= "snap" and c.kind ~= "drop" and c.r > 1.5 then
			local r = max(c.r, c.depth * 0.6)
			local function at(k) return { c.x + c.dx * k, c.y + c.dy * k, c.z + c.dz * k } end
			local m = at(c.depth * 0.4)
			add(m[1], m[2], m[3], r, { at(c.depth * 0.3), at(c.depth * 0.6), at(1), at(-1) })
		end
	end
	if done == #cuts then -- pieces that fell out leave holes of their own form
		for _, u in ipairs(MB.HurtUnits()) do
			for _, b in ipairs(u.list) do
				local n = b.fallen and #b.fallen or 0
				for i = (fell[b] or 0) + 1, n do
					local p = b.fallen[i]
					local a, z = p.mn, p.mx
					local x, y, w = (a[1] + z[1]) / 2, (a[2] + z[2]) / 2, (a[3] + z[3]) / 2
					local l = sqrt((z[1] - a[1]) ^ 2 + (z[2] - a[2]) ^ 2 + (z[3] - a[3]) ^ 2) / 2
					if l > 4 then add(x, y, w, l, { { x, y, w } }) end
				end
				if n > 0 then fell[b] = n end
			end
		end
	end
	while #todo > 0 and SysTime() < stop do
		local s = table.remove(todo, 1)
		s.waits = nil
		probe(W, s)
	end
end
hook.Add("Think", "mb_open", function() if MB.Cuts ~= cuts or done < #(cuts or {}) or #todo > 0 or FrameNumber() % 30 == 0 then O.Step(1.2) end end)
function O.Busy() return #todo > 0 or cuts ~= MB.Cuts or done < #(cuts or {}) end

---- Every frame: what is needed ----

local hidden = {} -- exit -> { x, y, z, answer }
local function isHidden(W, e, eye)
	local h = hidden[e]
	if h and (h[1] - eye.x) ^ 2 + (h[2] - eye.y) ^ 2 + (h[3] - eye.z) ^ 2 < 36 then return h[4] end
	local a = blocked(W, eye.x, eye.y, eye.z, e.x, e.y, e.z)
	hidden[e] = { eye.x, eye.y, eye.z, a }
	return a
end
setmetatable(hidden, { __mode = "k" })

--[[ Returns two answers: does the engine have to draw the whole map, and may there be sky in view that it leaves out?
     half: half the angle of the picture, corner to corner. ]]
function O.Needs(eye, fwd, half)
	local W = MB.World
	if not W or not W.cluster then return true, true end
	local solid, leaf = MB.LeafSolid(W, eye.x, eye.y, eye.z)
	local mine, area = W.cluster[leaf] or -1, W.area[leaf] or 0
	if O.Busy() and (solid or mine < 0) then return true, true end
	local cs, sn = math.cos(half), math.sin(half)
	local all, sky = false, false
	for i = 1, #spots do
		local g = spots[i]
		if not g.up then
			for k = 1, #g.exits do
				local e = g.exits[k]
				if not all or e.sky and not sky then
					local dx, dy, dz = e.x - eye.x, e.y - eye.y, e.z - eye.z
					local d2 = dx * dx + dy * dy + dz * dz
					local r = e.r * 1.8 + 30
					if d2 < (r * 90) ^ 2 then
						local along = dx * fwd.x + dy * fwd.y + dz * fwd.z
						if d2 < r * r or sqrt(max(d2 - along * along, 0)) * cs - along * sn < r then
							if solid or mine < 0 or e.far and d2 < (r * 12) ^ 2 then all = true sky = sky or e.sky
							elseif d2 < r * r * 2.2 or isHidden(W, e, eye) then -- right at a hole there is no telling from a few spots
								sky = sky or e.sky
								all = all or e.area ~= area or not O.Sees(W, mine, e.cluster) or more(W, mine, e.cluster)
							end
						end
					end
				end
			end
			if all and sky then break end
		end
	end
	return all, sky
end
function O.Count() local g = 0 for _, s in ipairs(spots) do if not s.up then g = g + 1 end end return #spots, g end
function O.Groups() local t = {} for _, s in ipairs(spots) do if not s.up then t[#t + 1] = s end end return t end

---- Things lying in what used to be wall or ground: the engine never draws those ----

local lost, lookAt = {}, 0
local not_these = { mb_chunk = true, mb_solid = true, mb_beacon = true, viewmodel = true, gmod_hands = true, physgun_beam = true }
local function drawable(e)
	if e:IsPlayer() then return e ~= LocalPlayer() and e:Alive() end
	if e:IsNPC() or e:IsNextBot() or e:IsRagdoll() then return true end
	local c = e:GetClass()
	if not_these[c] then return false end
	return e:IsScripted() or e:IsWeapon() or e:IsVehicle() or c:find("^prop_") ~= nil or c:find("^item_") ~= nil or c:find("^npc_") ~= nil or c:find("^gmod_") ~= nil or c:find("^class C_") ~= nil and c:find("Physics") ~= nil
end
local function lightFor(p)
	local c = render.GetLightColor(p)
	if c.x + c.y + c.z > 0.03 then return end -- the engine manages
	local best, bd = nil, 400 * 400
	for i = #MB.Cuts, max(#MB.Cuts - 300, 1), -1 do
		local q = MB.Cuts[i]
		local d = (q.x - p.x) ^ 2 + (q.y - p.y) ^ 2 + (q.z - p.z) ^ 2
		if d < bd then best, bd = q, d end
	end
	local L = best and MB.CutLight(best).a or { 0.3, 0.3, 0.3 }
	return Vector(max(L[1] ^ 2.2 * 0.5, 0.03), max(L[2] ^ 2.2 * 0.5, 0.03), max(L[3] ^ 2.2 * 0.5, 0.03))
end
hook.Add("PostDrawOpaqueRenderables", "mb_lost", function(depth, sky, sky3d)
	local W = MB.World
	if depth or sky3d or MB.Peeking() or not MB.Pic.on or not W or W.goneCount == 0 then return end
	local eye, fwd = EyePos(), EyeVector()
	if RealTime() > lookAt then
		lookAt = RealTime() + 0.12
		lost = {}
		for _, e in ents.Iterator() do
			if #lost >= 60 then break end
			if drawable(e) and not e:IsDormant() and not e:GetNoDraw() and not IsValid(e:GetParent()) then
				local m, p = e:GetModel(), e:WorldSpaceCenter()
				if m and m:sub(1, 1) ~= "*" and p:DistToSqr(eye) < 2500 * 2500 and MB.LeafSolid(W, p.x, p.y, p.z) and MB.GoneAt(p.x, p.y, p.z, 6) then
					if (e.mbLitAt or 0) < RealTime() then e.mbLitAt = RealTime() + 0.5 e.mbGlow = lightFor(p) end
					lost[#lost + 1] = e
				end
			end
		end
	end
	for i = 1, #lost do
		local e = lost[i]
		if IsValid(e) and not e:GetNoDraw() and (e:WorldSpaceCenter() - eye):Dot(fwd) > -e:BoundingRadius() then
			local g = e.mbGlow
			if g then
				render.SuppressEngineLighting(true)
				for k = 0, 5 do local s = k == 4 and 1.3 or k == 5 and 0.45 or 0.68 + k * 0.1 render.SetModelLighting(k, g.x * s, g.y * s, g.z * s) end
			end
			if e.RenderOverride then e:RenderOverride() else e:DrawModel() end
			local w = (e:IsPlayer() or e:IsNPC()) and e:GetActiveWeapon()
			if IsValid(w) then w:DrawModel() end
			if g then render.SuppressEngineLighting(false) end
		end
	end
end)

---- A note of how fast it runs, for finding out why it doesn't ----

local S, last = O.Stats, nil
local worst, since, lines = 0, 0, 0
hook.Add("Think", "mb_speed", function()
	local now = SysTime()
	if last then worst = max(worst, now - last) end
	last = now
	S.frames = S.frames + 1
	if since == 0 then since = now end
	if now - since < 20 then return end
	if MB.World and MB.Cuts and #MB.Cuts > 0 and lines < 300 and system.HasFocus() then
		lines = lines + 1
		local n, g = O.Count()
		file[lines == 1 and "Write" or "Append"]("mapbreaker_speed.txt", string.format("%s %s  fps %.0f  slowest frame %.0f ms  holes %d (%d caves)  our drawing %.1f ms  whole map %d%%  extra sky %d%%  lost things %d  waiting %d\n", os.date("%H:%M:%S"), game.GetMap(),
			S.frames / (now - since), worst * 1000, #MB.Cuts, g, (MB.DrawTime or 0) * 1000, S.all / S.frames * 100, S.sky / S.frames * 100, #lost, #todo))
	end
	S.frames, S.all, S.sky, worst, since = 0, 0, 0, 0, now
end)
