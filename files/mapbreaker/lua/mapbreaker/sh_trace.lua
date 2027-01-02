-- Traces against what is left of the map. The engine still believes in the walls, so holes need their own.
local CSG = MB.CSG
local abs, min, max = math.abs, math.min, math.max
local DIST = 0.03125
local floor, key, CELL = math.floor, MB.HashKey, MB.CELL

local bmn, bmx, near = { 0, 0, 0 }, { 0, 0, 0 }, {}

--[[ Moves a box (or a point) from one place to another. Returns fraction, normal x, y, z, started inside, piece, brush. ]]
function MB.Sweep(sx, sy, sz, ex, ey, ez, hx0, hy0, hz0, hx1, hy1, hz1, list)
	hx0, hy0, hz0, hx1, hy1, hz1 = hx0 or 0, hy0 or 0, hz0 or 0, hx1 or 0, hy1 or 0, hz1 or 0
	local dx, dy, dz = ex - sx, ey - sy, ez - sz
	local ax, ay, az = min(sx, ex) + hx0 - 1, min(sy, ey) + hy0 - 1, min(sz, ez) + hz0 - 1
	local bx, by, bz = max(sx, ex) + hx1 + 1, max(sy, ey) + hy1 + 1, max(sz, ez) + hz1 + 1
	if not list then
		for i = #near, 1, -1 do near[i] = nil end
		if abs(dx) + abs(dy) + abs(dz) > 200 then list = MB.BrushesAlong(MB.World, sx, sy, sz, ex, ey, ez, hx0 - 1, hy0 - 1, hz0 - 1, hx1 + 1, hy1 + 1, hz1 + 1, near)
		else
			bmn[1], bmn[2], bmn[3], bmx[1], bmx[2], bmx[3] = ax, ay, az, bx, by, bz
			list = MB.BrushesIn(MB.World, bmn, bmx, near)
		end
	end
	local best, bnx, bny, bnz, inside, bp, bb = 1, 0, 0, 0, false, nil, nil
	for i = 1, #list do
		local b = list[i]
		local P = b.pieces or MB.Pieces(b)
		for j = 1, #P do
			local p = P[j]
			local a, c = p.mn, p.mx
			if a[1] <= bx and c[1] >= ax and a[2] <= by and c[2] >= ay and a[3] <= bz and c[3] >= az then
				local enter, leave = -1, 1
				local nx, ny, nz = 0, 0, 0
				local out, miss = false, false
				-- the solid's own faces, then its bounding box (which stops boxes snagging on sharp edges)
				local n = #p
				for k = 1, n + 6 do
					local fx, fy, fz, fd
					if k <= n then
						local f = p[k]
						fx, fy, fz, fd = f[1], f[2], f[3], f[4]
					elseif k == n + 1 then fx, fy, fz, fd = 1, 0, 0, c[1]
					elseif k == n + 2 then fx, fy, fz, fd = -1, 0, 0, -a[1]
					elseif k == n + 3 then fx, fy, fz, fd = 0, 1, 0, c[2]
					elseif k == n + 4 then fx, fy, fz, fd = 0, -1, 0, -a[2]
					elseif k == n + 5 then fx, fy, fz, fd = 0, 0, 1, c[3]
					else fx, fy, fz, fd = 0, 0, -1, -a[3] end
					fd = fd - (fx * (fx > 0 and hx0 or hx1) + fy * (fy > 0 and hy0 or hy1) + fz * (fz > 0 and hz0 or hz1))
					local d0 = sx * fx + sy * fy + sz * fz - fd
					local d1 = ex * fx + ey * fy + ez * fz - fd
					if d0 > 0 then out = true end
					if d0 > 0 and (d1 >= DIST or d1 >= d0) then miss = true break end
					if not (d0 <= 0 and d1 <= 0) then
						if d0 > d1 then
							local t = max((d0 - DIST) / (d0 - d1), 0)
							if t > enter then enter, nx, ny, nz = t, fx, fy, fz end
						else
							local t = min((d0 + DIST) / (d0 - d1), 1)
							if t < leave then leave = t end
						end
					end
				end
				if not miss then
					if not out then
						inside = true
						bp, bb = p, b
					elseif enter < leave and enter > -1 and enter < best then
						best, bnx, bny, bnz, bp, bb = enter, nx, ny, nz, p, b
					end
				end
			end
		end
	end
	return best, bnx, bny, bnz, inside, bp, bb
end

-- The solid piece of map at a point.
function MB.SolidAt(x, y, z, e)
	local W = MB.World
	if not W then return end
	e = e or 0
	local t = W.big
	for round = 1, 2 do
		for i = 1, #t do
			local b = t[i]
			local lo, hi = b.mn, b.mx
			if lo[1] <= x and hi[1] >= x and lo[2] <= y and hi[2] >= y and lo[3] <= z and hi[3] >= z then
				local P = b.pieces or MB.Pieces(b)
				for j = 1, #P do
					local p = P[j]
					local a, c = p.mn, p.mx
					if x >= a[1] - e and x <= c[1] + e and y >= a[2] - e and y <= c[2] + e and z >= a[3] - e and z <= c[3] + e and CSG.Contains(p, x, y, z, e) then return b, p end
				end
			end
		end
		t = round == 1 and W.grid[key(floor(x / CELL), floor(y / CELL), floor(z / CELL))]
		if not t then return end
	end
end

-- Which material is just behind this surface?
function MB.CatAt(pos, dir)
	for _, d in ipairs({ 0.6, 2, 0.1 }) do
		local b = MB.SolidAt(pos.x + dir.x * d, pos.y + dir.y * d, pos.z + dir.z * d, 0.05)
		if b then return MB.Cat(MB.World, b), b end
	end
end

-- Follows a line that enters a hole. Returns where it comes out into the open, or where and what it hits inside.
function MB.Through(pos, dir, dist)
	local x, y, z, dx, dy, dz = pos.x, pos.y, pos.z, dir.x, dir.y, dir.z
	local t = 0
	for _ = 1, 40 do
		local e = t + 0.15
		local p = MB.GoneAt(x + dx * e, y + dy * e, z + dz * e, 0.12)
		if not p then break end
		local far = math.huge
		for i = 1, #p do
			local f = p[i]
			local k = f[1] * dx + f[2] * dy + f[3] * dz
			if k > 1e-6 then far = min(far, (f[4] - (f[1] * x + f[2] * y + f[3] * z)) / k) end
		end
		t = max(far, t + 0.2)
		if t >= dist then t = dist break end
	end
	local frac, nx, ny, nz, _, piece, b = MB.Sweep(x, y, z, x + dx * (t + 0.3), y + dy * (t + 0.3), z + dz * (t + 0.3))
	if frac < 1 then
		return pos + dir * ((t + 0.3) * frac), Vector(nx, ny, nz), b, piece
	end
	return pos + dir * min(t + 0.3, dist)
end

-- util.TraceLine that knows about holes. Tools, weapons and anything else written in Lua see through them.
MB.TraceLine = MB.TraceLine or util.TraceLine
local real = MB.TraceLine
function MB.Fix(tr, data)
	local W = MB.World
	if not W or W.goneCount == 0 then return tr end
	local start, goal = data.start, data.endpos
	if not start or not goal or data.ignoreworld then return tr end
	local whole = start:Distance(goal)
	if whole < 0.01 then return tr end
	local dir = (goal - start) / whole
	for _ = 1, 8 do
		if not (tr.HitWorld or tr.StartSolid) then break end
		local at = tr.StartSolid and tr.StartPos or tr.HitPos
		local q = at + dir * 0.2
		if not MB.GoneAt(q.x, q.y, q.z, 0.15) then break end
		local left = at:Distance(goal)
		local out, n, b, piece = MB.Through(at, dir, left)
		local e = real({ start = at, endpos = out, filter = data.filter, mask = data.mask, collisiongroup = data.collisiongroup, ignoreworld = true })
		if e.Hit then tr = e break end
		if n then
			tr.HitPos, tr.HitNormal, tr.Normal, tr.Hit, tr.HitWorld, tr.HitSky, tr.HitNoDraw, tr.Entity = out, n, dir, true, true, false, false, game.GetWorld()
			tr.StartSolid, tr.AllSolid = false, false
			tr.MatType = MB.MatTypes[MB.Cat(W, b)] or MAT_CONCRETE
			tr.MBInside = true
			break
		end
		if out:Distance(goal) < 0.5 then
			tr.HitPos, tr.Hit, tr.HitWorld, tr.Entity, tr.StartSolid, tr.AllSolid, tr.HitNormal, tr.HitSky = goal, false, false, NULL, false, false, vector_origin, false
			break
		end
		tr = real({ start = out, endpos = goal, filter = data.filter, mask = data.mask, collisiongroup = data.collisiongroup })
	end
	tr.StartPos = start
	tr.Fraction = tr.Hit and min(start:Distance(tr.HitPos) / whole, 1) or 1
	return tr
end
MB.MatTypes = { concrete = MAT_CONCRETE, brick = MAT_CONCRETE, plaster = MAT_CONCRETE, tile = MAT_TILE, wood = MAT_WOOD, metal = MAT_METAL, glass = MAT_GLASS, dirt = MAT_DIRT, rock = MAT_CONCRETE, sky = MAT_DEFAULT }

local seen = false
function util.TraceLine(data)
	seen = true
	local tr = real(data) or data and data.output
	local W = MB.World
	if not tr or not W or W.goneCount == 0 or not (tr.HitWorld or tr.StartSolid) then return tr end
	local new = MB.Fix(tr, data)
	if new ~= tr and data.output then -- the caller reads its own table
		for k, v in pairs(new) do data.output[k] = v end
		return data.output
	end
	return new
end
-- Another addon may have put its own in the place of ours, without asking ours any more. Then ours goes round it again.
local mine = util.TraceLine
local function back()
	if util.TraceLine == mine then return end
	seen = false
	local theirs = util.TraceLine
	pcall(theirs, { start = Vector(), endpos = Vector(0, 0, 1) })
	if not seen then real = theirs util.TraceLine = mine end
end
for _, t in ipairs({ 1, 6 }) do timer.Simple(t, back) end
