--[[ Walking through holes. The engine's own movement can't leave its walls, so within reach of a hole this takes
     over with the same rules (speeds, friction, steps, jumping, crouching) against what is left of the map. With the DLL
     the engine could walk through holes itself, but it knows no ragged edges, and the body the physics keeps for a player
     would still be held by the wall that isn't there any more and pull them back out. So this is used at every hole. ]]
local min, max, abs, sqrt = math.min, math.max, math.abs, math.sqrt
local MASK = MASK_PLAYERSOLID
local cvG, cvF, cvA, cvAA, cvS = GetConVar("sv_gravity"), GetConVar("sv_friction"), GetConVar("sv_accelerate"), GetConVar("sv_airaccelerate"), GetConVar("sv_stopspeed")
local V = Vector

local filter, list = {}, nil
local hull = {}
local function onlyMap(e) return e:IsWorld() end
-- Has anything been taken out right behind the side of the box that touches?
local function takenBehind(q, lo, hi, n)
	local a, c = { q.x + lo.x, q.y + lo.y, q.z + lo.z }, { q.x + hi.x, q.y + hi.y, q.z + hi.z }
	for i, k in ipairs({ n.x, n.y, n.z }) do
		if k > 0.9 then a[i], c[i] = a[i] - 4, a[i] - 0.1 return MB.GoneInBox(a[1], a[2], a[3], c[1], c[2], c[3]) end
		if k < -0.9 then a[i], c[i] = c[i] + 0.1, c[i] + 4 return MB.GoneInBox(a[1], a[2], a[3], c[1], c[2], c[3]) end
	end
	return MB.GoneInBox(a[1] - 2, a[2] - 2, a[3] - 2, c[1] + 2, c[2] + 2, c[3] + 2)
end
local slim = 0 -- how much narrower than usual a player is at the moment: squeezing past ragged edges
local SLIM = 7
-- box against map pieces and entities, whichever comes first
local function trace(ply, a, b, duck)
	local lo, hi
	if duck then lo, hi = ply:GetHullDuck() else lo, hi = ply:GetHull() end
	if slim > 0 then lo, hi = V(lo.x + slim, lo.y + slim, lo.z), V(hi.x - slim, hi.y - slim, hi.z - (duck and 3 or 0)) end
	local f, nx, ny, nz, inside, _, br = MB.Sweep(a.x, a.y, a.z, b.x, b.y, b.z, lo.x, lo.y, lo.z, hi.x, hi.y, hi.z, list)
	filter[1], filter[2] = ply, "mb_solid"
	local t = util.TraceHull({ start = a, endpos = b, mins = lo, maxs = hi, filter = filter, mask = MASK, ignoreworld = true, collisiongroup = COLLISION_GROUP_PLAYER_MOVEMENT })
	if IsValid(t.Entity) and t.Entity.mbSolid then -- those copies are for props only
		t = util.TraceHull({ start = a, endpos = b, mins = lo, maxs = hi, filter = function(e) return e ~= ply and not e.mbSolid end, mask = MASK, ignoreworld = true, collisiongroup = COLLISION_GROUP_PLAYER_MOVEMENT })
	end
	local ent = NULL
	if t.StartSolid then inside = true end
	if t.Fraction < f and not t.StartSolid then f, nx, ny, nz, ent = t.Fraction, t.HitNormal.x, t.HitNormal.y, t.HitNormal.z, t.Entity
	elseif f < 1 then ent = game.GetWorld() end
	-- Floors can be models that are part of the map, or invisible walls for players: we know nothing of those, the engine does.
	-- What it says counts wherever nothing has been taken out.
	local w = util.TraceHull({ start = a, endpos = b, mins = lo, maxs = hi, filter = onlyMap, mask = MASK, collisiongroup = COLLISION_GROUP_PLAYER_MOVEMENT })
	if w.HitWorld and not w.StartSolid and w.Fraction < f then
		local q = w.HitPos
		if w.HitTexture == "**studio**" or not takenBehind(q, lo, hi, w.HitNormal) then
			f, nx, ny, nz, ent = w.Fraction, w.HitNormal.x, w.HitNormal.y, w.HitNormal.z, game.GetWorld()
		end
	end
	hull.frac, hull.pos, hull.n, hull.solid, hull.ent, hull.brush = f, a + (b - a) * f, V(nx, ny, nz), inside, ent, br
	return hull
end

local function slide(ply, pos, vel, dt, duck)
	local left, planes, first = dt, {}, V(vel)
	for _ = 1, 4 do
		if vel:LengthSqr() < 0.01 then break end
		local t = trace(ply, pos, pos + vel * left, duck)
		if t.solid and t.frac >= 1 then pos = pos + vel * left break end
		pos = t.pos
		if t.frac >= 1 then break end
		left = left * (1 - t.frac)
		planes[#planes + 1] = t.n
		local ok
		for i = 1, #planes do
			local into = vel:Dot(planes[i])
			local v = into < 0 and vel - planes[i] * into or V(vel)
			ok = true
			for j = 1, #planes do if j ~= i and v:Dot(planes[j]) < -0.01 then ok = false break end end
			if ok then vel = v break end
		end
		if not ok then
			if #planes ~= 2 then vel = V() break end
			local d = planes[1]:Cross(planes[2])
			d:Normalize()
			vel = d * d:Dot(vel)
		end
		if vel:Dot(first) <= 0 and first.z > -50 then vel = V(0, 0, min(vel.z, 0)) break end
	end
	return pos, vel
end

-- rubble and ragged edges are rougher than stairs, so step a bit higher near a hole
local function stepSize(ply) return max(ply:GetStepSize(), 26) end

local function stepSlide(ply, pos, vel, dt, duck)
	local p1, v1 = slide(ply, pos, vel, dt, duck)
	local up = trace(ply, pos, pos + V(0, 0, stepSize(ply) + 0.03), duck).pos
	local p2, v2 = slide(ply, up, vel, dt, duck)
	local t = trace(ply, p2, p2 - V(0, 0, stepSize(ply) + 0.03), duck)
	p2 = t.pos
	if t.frac < 1 and t.n.z < 0.7 then return p1, v1 end
	if (p1 - pos):Length2DSqr() >= (p2 - pos):Length2DSqr() then return p1, v1 end
	v2.z = v1.z
	return p2, v2
end

local function setIn(ply, on)
	if ply.mbIn == on then return end
	ply.mbIn = on
	if SERVER then
		ply:SetCustomCollisionCheck(true)
		ply:CollisionRulesChanged()
	end
end

local steps = { "physics/concrete/concrete_impact_soft1.wav", "physics/concrete/concrete_impact_soft2.wav", "physics/concrete/concrete_impact_soft3.wav" }

-- Leaning on a piece of wall that stands in the way: it slides off or topples over. The engine only does this in its own movement.
local function shove(ply, pos, dir, duck)
	local e = trace(ply, pos, pos + dir * 6, duck).ent
	if not IsValid(e) or e:GetClass() ~= "mb_chunk" then return end
	local ph = e:GetPhysicsObject()
	if not IsValid(ph) or not ph:IsMotionEnabled() then return end
	ph:Wake()
	if ph:GetVelocity():Dot(dir) < 70 then
		ph:ApplyForceOffset(dir * min(ph:GetMass(), 4000) * 1000 * FrameTime(), pos + dir * 16 + V(0, 0, duck and 30 or 56))
	end
end

hook.Add("Move", "mb_move", function(ply, mv)
	local W = MB.World
	if not W or W.goneCount == 0 then if ply.mbIn then setIn(ply, false) ply.mbSlim = nil end return end
	if ply:GetMoveType() ~= MOVETYPE_WALK or not ply:Alive() or ply:InVehicle() or IsValid(ply:GetObserverTarget()) then setIn(ply, false) ply.mbSlim = nil return end
	local pos, vel = mv:GetOrigin(), mv:GetVelocity()
	local dt = FrameTime()
	local lo, hi = ply:GetHull()
	local mx, my, mz = abs(vel.x) * dt + 4, abs(vel.y) * dt + 4, abs(vel.z) * dt + 4
	if not ply.mbSlim and not MB.GoneInBox(pos.x + lo.x - mx, pos.y + lo.y - my, pos.z + lo.z - mz, pos.x + hi.x + mx, pos.y + hi.y + my, pos.z + hi.z + mz) then
		setIn(ply, false)
		return
	end
	if ply:WaterLevel() >= 2 then return end
	setIn(ply, true)
	ply.mbInAt = CurTime()

	-- only the pieces within reach: a wall that was hit often has hundreds
	local a, c = { pos.x + lo.x - mx - 24, pos.y + lo.y - my - 24, pos.z + lo.z - mz - 30 }, { pos.x + hi.x + mx + 24, pos.y + hi.y + my + 24, pos.z + hi.z + mz + 76 }
	local near, n = {}, 0
	for _, b in ipairs(MB.BrushesIn(W, a, c)) do
		local P = b.pieces or MB.Pieces(b)
		for i = 1, #P do
			local p = P[i]
			local d, e = p.mn, p.mx
			if d[1] <= c[1] and e[1] >= a[1] and d[2] <= c[2] and e[2] >= a[2] and d[3] <= c[3] and e[3] >= a[3] then n = n + 1 near[n] = p end
		end
	end
	list = { { pieces = near } }
	slim = 0
	local wasDuck = ply:IsFlagSet(FL_DUCKING)
	if ply.mbSlim then
		if trace(ply, pos, pos, wasDuck).solid then slim = SLIM else ply.mbSlim = nil end
	end
	local keys, old = mv:GetButtons(), mv:GetOldButtons()
	local function down(k) return bit.band(keys, k) ~= 0 end
	local ang = mv:GetMoveAngles()
	local fwd, right = ang:Forward(), ang:Right()
	fwd.z, right.z = 0, 0
	fwd:Normalize() right:Normalize()
	local wish = fwd * mv:GetForwardSpeed() + right * mv:GetSideSpeed()
	local speed = min(wish:Length(), mv:GetMaxClientSpeed() > 0 and mv:GetMaxClientSpeed() or mv:GetMaxSpeed())
	local dir = wish:GetNormalized()

	-- crouching: hold it, or be made to by a low hole
	local was = wasDuck
	local duck = down(IN_DUCK)
	if not duck then
		if was and trace(ply, pos, pos, false).solid then duck = true
		elseif not was and speed > 10 then
			local ahead = pos + dir * 6
			local t = trace(ply, pos, ahead, false)
			if t.frac < 1 and abs(t.n.z) < 0.3 then
				local st = V(0, 0, stepSize(ply))
				local d = trace(ply, pos + st, ahead + st, true)
				if d.frac >= 1 and not d.solid then duck = true
				elseif slim == 0 then -- or sideways and crouched
					slim = SLIM
					d = trace(ply, pos + st, ahead + st, true)
					if d.frac >= 1 and not d.solid and trace(ply, pos + st, ahead + st, false).frac < 1 then duck = true end
					slim = 0
				end
			end
		elseif was and speed > 10 and trace(ply, pos, pos + dir * 8, false).frac < 1 then duck = true end
	end
	if duck ~= was then
		if duck then ply:AddFlags(FL_DUCKING) else ply:RemoveFlags(FL_DUCKING) end
	end
	local want = duck and ply:GetViewOffsetDucked() or ply:GetViewOffset()
	local view = ply:GetCurrentViewOffset()
	if view ~= want then
		local z = math.Approach(view.z, want.z, dt * 180)
		ply:SetCurrentViewOffset(V(want.x, want.y, z))
	end
	if duck then speed = speed * ply:GetCrouchedWalkSpeed() end

	-- somehow inside of something: nudge out instead of getting stuck
	if trace(ply, pos, pos, duck).solid then
		local done
		for _, r in ipairs({ 1, 3, 6, 12, 20 }) do
			for _, d in ipairs({ V(0, 0, 1), V(1, 0, 0), V(-1, 0, 0), V(0, 1, 0), V(0, -1, 0), V(0.7, 0.7, 0), V(-0.7, 0.7, 0), V(0.7, -0.7, 0), V(-0.7, -0.7, 0), V(0, 0, -1) }) do
				if not trace(ply, pos + d * r, pos + d * r, duck).solid then pos = pos + d * r done = true break end
			end
			if done then break end
		end
	end

	local g = cvG:GetFloat() * (ply:GetGravity() ~= 0 and ply:GetGravity() or 1)
	local t = trace(ply, pos, pos - V(0, 0, 2), duck)
	local ground = vel.z < 140 and t.frac < 1 and t.n.z >= 0.7
	local groundEnt = ground and t.ent or NULL
	if ground and down(IN_JUMP) and bit.band(old, IN_JUMP) == 0 then
		ground = false
		vel.z = (duck and 0.95 or 1) * ply:GetJumpPower()
		if SERVER or IsFirstTimePredicted() then ply:DoAnimationEvent(PLAYERANIMEVENT_JUMP or 6) end
	end
	-- pull yourself up onto the lip of a hole by holding jump
	if not ground and down(IN_JUMP) and speed > 10 and dir:Dot(fwd) > 0.5 then
		if trace(ply, pos, pos + dir * 5, duck).frac < 1 then
			for h = 8, 72, 8 do
				local over = pos + V(0, 0, h)
				local c = trace(ply, over, over + dir * 10, true)
				if not c.solid and c.frac >= 1 then vel.z = max(vel.z, 150) break end
			end
		end
	end

	if ground then
		vel.z = 0
		local s = vel:Length()
		if s > 0.1 then vel = vel * (max(s - max(s, cvS:GetFloat()) * cvF:GetFloat() * dt, 0) / s) else vel = V() end
		local add = speed - vel:Dot(dir)
		if add > 0 then vel = vel + dir * min(cvA:GetFloat() * dt * speed, add) end
		local p1, v1 = stepSlide(ply, pos, vel, dt, duck)
		-- held up by a jagged edge: squeeze through if there is room for somebody going sideways
		if slim == 0 and speed > 10 and (p1 - pos):Dot(dir) < vel:Dot(dir) * dt * 0.4 then
			slim = SLIM
			local p2, v2 = stepSlide(ply, pos, vel, dt, duck)
			if (p2 - pos):Dot(dir) > max((p1 - pos):Dot(dir) * 1.5, vel:Dot(dir) * dt * 0.5) and not trace(ply, p2, p2, duck).solid then
				p1, v1 = p2, v2
				ply.mbSlim = true
			else slim = 0 end
		end
		if SERVER and speed > 10 and (p1 - pos):Dot(dir) < speed * dt * 0.5 then shove(ply, pos, dir, duck) end
		pos, vel = p1, v1
		-- stay on the ground going down slopes and rubble
		local s2 = trace(ply, pos, pos - V(0, 0, ply:GetStepSize()), duck)
		if s2.frac < 1 and s2.n.z >= 0.7 and not s2.solid then pos = s2.pos end
	else
		vel.z = vel.z - g * dt * 0.5
		local add = min(speed, 30) - vel:Dot(dir)
		if add > 0 then vel = vel + dir * min(cvAA:GetFloat() * dt * speed, add) end
		local fall = -vel.z
		if slim == 0 and speed > 10 and trace(ply, pos, pos + dir * 4, duck).frac < 1 then
			slim = SLIM
			if trace(ply, pos, pos + dir * 10, duck).frac >= 1 then ply.mbSlim = true else slim = 0 end
		end
		pos, vel = slide(ply, pos, vel, dt, duck)
		vel.z = vel.z - g * dt * 0.5
		local l = trace(ply, pos, pos - V(0, 0, 1), duck)
		if l.frac < 1 and l.n.z >= 0.7 and vel.z <= 0 then
			ground, groundEnt = true, l.ent
			if fall > 200 and (SERVER or IsFirstTimePredicted()) then hook.Run("OnPlayerHitGround", ply, false, false, fall) end
			if SERVER and fall > 526 then
				local dmg = hook.Run("GetFallDamage", ply, fall) or 10
				if dmg > 0 then
					local d = DamageInfo()
					d:SetDamage(dmg) d:SetDamageType(DMG_FALL) d:SetAttacker(game.GetWorld()) d:SetInflictor(game.GetWorld())
					timer.Simple(0, function() if IsValid(ply) then ply:TakeDamageInfo(d) end end)
				end
			end
			vel.z = 0
		end
	end
	ply:SetGroundEntity(ground and groundEnt or NULL)
	if ground and SERVER and vel:Length2D() > 90 and not duck and CurTime() > (ply.mbStep or 0) then
		ply.mbStep = CurTime() + (vel:Length2D() > 250 and 0.3 or 0.4)
		ply:EmitSound(steps[math.random(#steps)], 65, math.random(95, 110), 0.35)
	end
	mv:SetOrigin(pos)
	mv:SetVelocity(vel)
	list = nil
	return true
end)

if CLIENT then return end

--[[ The last resort: nobody falls through a floor that is still there. Near holes the way of every player is looked at a few times a second;
     if it led down through something solid, they are put back to where they came from. ]]
local nextLook = 0
local function look()
	local now = CurTime()
	if now < nextLook then return end
	nextLook = now + 0.1
	local W = MB.World
	if not W or not W.goneCount or W.goneCount == 0 then return end
	for _, p in player.Iterator() do
		local at = p.mbWasAt
		if now - (p.mbInAt or -9) > 3 or not p:Alive() or p:GetMoveType() ~= MOVETYPE_WALK or p:InVehicle() then p.mbWasAt = nil continue end
		local pos = p:GetPos()
		local mid = pos + V(0, 0, 20)
		if at and at.z - pos.z > 12 and at:DistToSqr(pos) < 500 * 500 and p:GetVelocity().z < -40 then
			local tr = util.TraceLine({ start = at + V(0, 0, 20), endpos = mid, filter = p, mask = MASK })
			if tr.HitWorld and not tr.StartSolid and tr.HitNormal.z > 0.5 then
				p.mbFell = (p.mbFell or 0) + 1
				if p.mbFell <= 3 then MB.Slow("a player fell through the floor at " .. math.floor(tr.HitPos.x) .. " " .. math.floor(tr.HitPos.y) .. " " .. math.floor(tr.HitPos.z) .. " (" .. tostring(tr.HitTexture) .. "), put back") end
				pos = tr.HitPos + V(0, 0, 1)
				p:SetPos(pos)
				p:SetLocalVelocity(vector_origin)
			end
		end
		p.mbWasAt = pos
	end
end
timer.Create("mb_falls", 0.05, 0, look)
