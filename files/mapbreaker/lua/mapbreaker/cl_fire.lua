-- What a fire looks and sounds like. The server says where it burns (sv_fire), everything here is for show.
local cvSmoke = CreateClientConVar("mb_fire_smoke", "1", true, false, "Smoke above fires", 0, 1)
local rand, min, max = math.Rand, math.min, math.max
local fires, air = {}, nil

net.Receive("mb_fire", function()
	local id = net.ReadUInt(16)
	local old = fires[id]
	local f = { pos = net.ReadVector(), n = net.ReadNormal(), born = net.ReadFloat(), die = net.ReadFloat(), size = net.ReadFloat(), wood = net.ReadBool(), flame = 0, smoke = CurTime() + rand(0, 2) }
	f.black = old and old.pos:DistToSqr(f.pos) < 9
	fires[id] = f
	if not old and f.pos:DistToSqr(EyePos()) < 1500 ^ 2 and CurTime() - f.born < 1 then sound.Play("ambient/fire/ignite.wav", f.pos, 65, math.random(90, 120), 0.35) end
end)
net.Receive("mb_fireout", function()
	local id = net.ReadUInt(16)
	local f = fires[id]
	if f then f.die = min(f.die, CurTime() + 1.5) end -- dies down instead of vanishing
end)

-- How high it burns: it takes a while to get going, and sinks at the end.
local function strength(f, now) return max(min((now - f.born) / 7, 1) * 0.8 + 0.2, 0) * math.Clamp((f.die - now) / 5, 0, 1) * f.size end

local function flame(f, k, far)
	local u = f.n:Cross(math.abs(f.n.z) < 0.9 and vector_up or Vector(1, 0, 0))
	u:Normalize()
	local v, w = u:Cross(f.n), 20 * k + 5
	local p = air:Add("particles/flamelet" .. math.random(1, 5), f.pos + u * rand(-w, w) + v * rand(-w, w) + f.n * rand(2, 7))
	if not p then return end
	local hang = f.n.z < -0.7 -- under a ceiling it licks along it
	local side = VectorRand() * (hang and 45 or 9)
	side.z = 0
	p:SetVelocity(f.n * rand(3, 14) + side + Vector(0, 0, hang and 4 or rand(35, 85) * (0.5 + 0.5 * k)))
	p:SetDieTime(rand(0.45, 0.95) * (0.7 + 0.3 * k))
	p:SetStartAlpha(rand(170, 240)) p:SetEndAlpha(0)
	p:SetStartSize(rand(9, 17) * (0.45 + 0.6 * k) * far) p:SetEndSize(rand(1, 4))
	p:SetRoll(rand(-0.5, 0.5)) p:SetRollDelta(rand(-1.5, 1.5))
	p:SetAirResistance(30) p:SetGravity(Vector(0, 0, hang and 0 or 45))
	p:SetColor(255, math.random(190, 245), math.random(150, 200))
end
local function smoke(f, k, light)
	local p = air:Add("particle/smokesprites_000" .. math.random(1, 9), f.pos + f.n * 12 + VectorRand() * 10 + Vector(0, 0, 22 * k))
	if not p then return end
	p:SetVelocity(f.n * rand(6, 22) + Vector(rand(-10, 10), rand(-10, 10), rand(40, 80)))
	p:SetDieTime(rand(3.5, 6.5))
	p:SetStartAlpha(rand(60, 110) * min(k + 0.2, 1)) p:SetEndAlpha(0)
	p:SetStartSize(rand(8, 16)) p:SetEndSize(rand(55, 110) * (0.6 + 0.5 * k))
	p:SetRoll(rand(0, 360)) p:SetRollDelta(rand(-0.4, 0.4))
	p:SetAirResistance(14) p:SetCollide(true) p:SetBounce(0)
	local c = (f.wood and 48 or 30) * light + 8
	p:SetColor(c, c, c)
end
local function ember(f)
	local p = air:Add("effects/fire_embers" .. math.random(1, 3), f.pos + f.n * 8 + VectorRand() * 14)
	if not p then return end
	p:SetVelocity(f.n * 15 + VectorRand() * 25 + Vector(0, 0, rand(50, 120)))
	p:SetDieTime(rand(0.8, 2)) p:SetStartAlpha(255) p:SetEndAlpha(0)
	p:SetStartSize(rand(2, 5)) p:SetEndSize(0)
	p:SetRoll(rand(0, 360)) p:SetGravity(VectorRand() * 30)
end

local hum
local function roar(loud)
	local me = LocalPlayer()
	if not IsValid(me) then return end
	if loud < 0.02 then if hum then hum:FadeOut(1) hum = nil end return end
	if not hum or not hum:IsPlaying() then
		hum = CreateSound(me, "ambient/fire/fire_med_loop1.wav")
		hum:PlayEx(0.01, 95)
	end
	hum:ChangeVolume(min(loud, 0.9), 0.3)
end

local near, sortAt, seen = {}, 0, {}
hook.Add("Think", "mb_fire", function()
	local now = CurTime()
	if not next(fires) then
		if hum then roar(0) end
		if air then air:Finish() air = nil end
		return
	end
	local eye = EyePos()
	if not air then air = ParticleEmitter(eye) end
	if not air then return end
	if sortAt < now then
		sortAt = now + 0.25
		near = {}
		local loud = 0
		for id, f in pairs(fires) do
			if f.die < now then fires[id] = nil else
				f.dist = f.pos:Distance(eye)
				loud = loud + strength(f, now) * max(1 - f.dist / 1100, 0) ^ 2 * 0.4
				if f.dist < 7000 then near[#near + 1] = f end
				if not f.black and now - f.born > 4 then
					f.black = true
					if f.dist < 3000 then util.Decal("Scorch", f.pos + f.n * 6, f.pos - f.n * 10) end
				end
			end
		end
		table.sort(near, function(a, b) return a.dist < b.dist end)
		roar(loud)
	end
	-- However much burns, there is only so much to draw: many fires share it, those far away get fewer and bigger flames.
	local ease = MB.Ease()
	local share = min(26 / max(#near, 1), 1) * ease
	local puffs = min(9 / max(#near, 1), 1) * ease
	local fwd = EyeAngles():Forward()
	for i = 1, #near do
		local f = near[i]
		local k = strength(f, now)
		local ahead = f.dist < 250 or (f.pos - eye):Dot(fwd) > 0
		if k > 0.03 and ahead and f.flame < now then
			local far = f.dist > 2200 and 2.2 or f.dist > 900 and 1.4 or 1
			f.flame = now + 0.055 * far * far / max(share, 0.15) / (0.5 + 0.5 * k)
			flame(f, k, far * (share < 0.6 and 1.3 or 1))
			if f.dist < 1500 and math.random() < 0.07 then ember(f) end
		end
		if k > 0.25 and cvSmoke:GetBool() and f.smoke < now then
			f.smoke = now + rand(0.7, 1.2) / max(puffs, 0.06)
			smoke(f, k, MB.Lit(f.pos + f.n * 10))
		end
	end
	-- light: the three nearest places, far enough apart
	local lit = 0
	for i = 1, #near do
		local f = near[i]
		if lit >= 3 or f.dist > 2500 then break end
		local alone = true
		for j = 1, lit do if seen[j]:DistToSqr(f.pos) < 220 * 220 then alone = false break end end
		if alone then
			lit = lit + 1
			seen[lit] = f.pos
			local l, k = DynamicLight(0x6D6200 + lit), strength(f, now)
			if l then
				l.pos = f.pos + f.n * 24 + Vector(0, 0, 10)
				l.r, l.g, l.b = 255, 125, 40
				l.brightness = (1.6 + 0.35 * math.sin(now * 11 + lit * 2) + 0.25 * math.sin(now * 23.7)) * min(k + 0.2, 1)
				l.size, l.decay, l.dietime = 300, 600, now + 0.2
			end
		end
	end
end)

local glow = Material("sprites/light_glow02_add")
hook.Add("PostDrawTranslucentRenderables", "mb_fire", function(d, s, s3)
	if d or s or s3 or #near == 0 then return end
	local now = CurTime()
	render.SetMaterial(glow)
	for i = 1, min(#near, 40) do
		local f = near[i]
		local k = strength(f, now) * (0.85 + 0.15 * math.sin(now * 13 + i * 1.7))
		if k > 0.05 then render.DrawSprite(f.pos + f.n * 12 + Vector(0, 0, 10 * k), 130 * k, 130 * k, Color(255, 110, 30, 75)) end
	end
end)
function MB.FireCount() return table.Count(fires) end
