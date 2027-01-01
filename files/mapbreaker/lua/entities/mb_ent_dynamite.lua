AddCSLuaFile()
ENT.Type = "anim"
ENT.Base = "mb_ent_charge"
ENT.PrintName = "Dynamite"
ENT.Category = "Procedural Damage"
ENT.Spawnable = true
ENT.Model = "models/dynamite/dynamite.mdl"
ENT.Reach, ENT.Damage = 115, 160
ENT.Wide, ENT.Deep = 1.1, 0.75 -- heaves more than it cuts
ENT.Beep = nil
function ENT:Setup()
	self:SetModelScale(0.5, 0)
	self:PhysicsInitBox(Vector(-3, -3, 0), Vector(3, 3, 10))
	self:SetMoveType(MOVETYPE_VPHYSICS) self:SetSolid(SOLID_VPHYSICS)
	local ph = self:GetPhysicsObject()
	if IsValid(ph) then ph:SetMass(5) ph:Wake() end
end
if SERVER then return end
local glow = Material("sprites/light_glow02_add")
function ENT:Draw()
	if self:GetMany() then
		local p, a = self:GetPos(), self:GetAngles()
		for i = 0, 2 do
			local r = a:Forward() * math.cos(i * 2.094) * 3.4 + a:Right() * math.sin(i * 2.094) * 3.4
			self:SetRenderOrigin(p + r)
			self:SetupBones()
			self:DrawModel()
		end
		self:SetRenderOrigin()
	else self:DrawModel() end
	if self:GetBoom() > 0 then
		local tip = self:LocalToWorld(Vector(self:OBBCenter().x, self:OBBCenter().y, self:OBBMaxs().z + 1))
		render.SetMaterial(glow)
		local s = math.Rand(8, 18)
		render.DrawSprite(tip, s, s, Color(255, 190, 90))
		if (self.nextSpark or 0) < CurTime() then
			self.nextSpark = CurTime() + 0.05
			MB.Sparks(tip, self:GetUp(), 1)
			if not self.hiss then self.hiss = CreateSound(self, "ambient/gas/steam2.wav") self.hiss:PlayEx(0.4, 190) end
		end
	end
end
function ENT:OnRemove() if self.hiss then self.hiss:Stop() end end
