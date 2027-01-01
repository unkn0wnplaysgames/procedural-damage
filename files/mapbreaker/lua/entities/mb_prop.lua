AddCSLuaFile()
-- What a prop turns into once it has a hole: the same thing, but its hitbox can change shape.
ENT.Type = "anim"
ENT.PrintName = "Broken prop"
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.DoNotDuplicate = true

if SERVER then
	function ENT:Initialize()
		self:SetSolid(SOLID_VPHYSICS)
		self:SetCustomCollisionCheck(true)
		self:SetUseType(SIMPLE_USE)
	end
	function ENT:Use(ply)
		local ph = self:GetPhysicsObject()
		if IsValid(ply) and ply:IsPlayer() and IsValid(ph) and ph:IsMotionEnabled() and ph:GetMass() <= 35 and not self:IsPlayerHolding() then ply:PickupObject(self) end
	end
	function ENT:OnTakeDamage(d)
		self:TakePhysicsDamage(d)
		if self.mbHP then
			self.mbHP = self.mbHP - d:GetDamage()
			if self.mbHP <= 0 then MB.PropBreak(self, d:GetDamageForce():GetNormalized()) end
		end
	end
	return
end

function ENT:Think() MB.FollowBody(self) end
function ENT:Draw() self:DrawModel() end -- until its holes are known
