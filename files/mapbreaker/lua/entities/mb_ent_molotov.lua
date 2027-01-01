AddCSLuaFile()
ENT.Type = "anim"
ENT.PrintName = "Molotov"
ENT.Category = "Procedural Damage"
ENT.Spawnable = false
if SERVER then
	function ENT:Initialize()
		self:SetModel("models/props_junk/garbage_glassbottle003a.mdl")
		self:PhysicsInitBox(Vector(-2, -2, -6), Vector(2, 2, 6))
		self:SetMoveType(MOVETYPE_VPHYSICS) self:SetSolid(SOLID_VPHYSICS)
		self:SetCollisionGroup(COLLISION_GROUP_PROJECTILE)
		local ph = self:GetPhysicsObject()
		if IsValid(ph) then ph:SetMass(3) ph:Wake() end
		SafeRemoveEntityDelayed(self, 12)
	end
	function ENT:PhysicsCollide(d)
		if self.broke then return end
		self.broke = true
		local pos, n = d.HitPos, -d.HitNormal
		timer.Simple(0, function() -- not in the middle of the physics
			if not IsValid(self) then return end
			sound.Play("physics/glass/glass_bottle_break" .. math.random(1, 2) .. ".wav", pos, 80, math.random(90, 110))
			sound.Play("ambient/fire/gascan_ignite1.wav", pos, 85, math.random(90, 110))
			MB.Splash(pos, n, self.Att)
			self:Remove()
		end)
	end
	return
end
local glow = Material("sprites/light_glow02_add")
function ENT:Draw()
	self:DrawModel()
	local tip, now = self:LocalToWorld(Vector(0, 0, self:OBBMaxs().z)), CurTime()
	render.SetMaterial(glow)
	local s = math.Rand(14, 24)
	render.DrawSprite(tip, s, s, Color(255, 150, 50))
	if (self.nextFlame or 0) > now then return end
	self.nextFlame = now + 0.02
	local e = ParticleEmitter(tip)
	if not e then return end
	local p = e:Add("particles/flamelet" .. math.random(1, 5), tip)
	if p then
		p:SetVelocity(VectorRand() * 8 + Vector(0, 0, 12)) p:SetDieTime(math.Rand(0.2, 0.4))
		p:SetStartAlpha(230) p:SetEndAlpha(0) p:SetStartSize(math.Rand(3, 5)) p:SetEndSize(0)
	end
	e:Finish()
end
