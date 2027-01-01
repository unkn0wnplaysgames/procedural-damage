AddCSLuaFile()
-- Base of everything here that goes bang.
ENT.Type = "anim"
ENT.PrintName = "Charge"
ENT.Category = "Procedural Damage"
ENT.Spawnable = false
ENT.Model = "models/weapons/w_c4_planted.mdl"
ENT.Reach, ENT.Damage, ENT.Kind = 130, 220, "blast"
ENT.Beep = "weapons/c4/c4_beep1.wav"

function ENT:SetupDataTables()
	self:NetworkVar("Float", 0, "Boom")
	self:NetworkVar("Bool", 0, "Many")
end
function ENT:Initialize()
	if CLIENT then return end
	self:SetModel(self.Model)
	self:PhysicsInit(SOLID_VPHYSICS)
	if not IsValid(self:GetPhysicsObject()) then self:PhysicsInitBox(Vector(-3, -3, -2), Vector(3, 3, 2)) end
	self:SetMoveType(MOVETYPE_VPHYSICS) self:SetSolid(SOLID_VPHYSICS)
	self:SetUseType(SIMPLE_USE)
	self:SetCollisionGroup(COLLISION_GROUP_WEAPON)
	if self.Bundle then self:SetMany(true) end
	local ph = self:GetPhysicsObject()
	if IsValid(ph) then ph:Wake() end
	if self.Setup then self:Setup() end
end
function ENT:Stick(tr)
	local ph = self:GetPhysicsObject()
	if IsValid(tr.Entity) and not tr.Entity:IsWorld() then self:SetParent(tr.Entity)
	elseif IsValid(ph) then ph:EnableMotion(false) end
	self.Dir = -tr.HitNormal
end
function ENT:Light(t)
	if self:GetBoom() > 0 and self:GetBoom() < CurTime() + t then return end
	self:SetBoom(CurTime() + t)
end
function ENT:Use(p) if self:GetBoom() == 0 then self.Att = self.Att or p self:Light(5) end end
function ENT:OnTakeDamage(d)
	if self.dead then return end
	if d:IsExplosionDamage() or d:GetDamage() > 15 or d:IsDamageType(DMG_BURN) then
		if IsValid(d:GetAttacker()) and d:GetAttacker():IsPlayer() then self.Att = d:GetAttacker() end
		self:Light(math.Rand(0.05, 0.25)) -- sets the next one off
	end
end
function ENT:Think()
	local b = self:GetBoom()
	if SERVER then
		if b > 0 and CurTime() >= b and not self.dead then
			self.dead = true
			self:Explode()
			self:Remove()
			return
		end
	elseif b > 0 and self.Beep and (self.nextBeep or 0) < CurTime() then
		self.nextBeep = CurTime() + math.Clamp((b - CurTime()) * 0.16, 0.06, 1)
		self:EmitSound(self.Beep, 75, 100)
		self.flash = CurTime() + 0.08
	end
	self:NextThink(CurTime() + 0.02)
	return true
end
function ENT:Explode()
	local many = self:GetMany()
	local p = self:GetPos() - (self.Dir or vector_origin) * 4
	MB.Explode(p, self.Reach * (many and 1.4 or 1), self.Damage * (many and 1.5 or 1), self.Att, self, self.Kind, self.Wide, self.Deep)
end
if CLIENT then
	local glow = Material("sprites/light_glow02_add")
	function ENT:Draw()
		self:DrawModel()
		if (self.flash or 0) > CurTime() then
			render.SetMaterial(glow)
			render.DrawSprite(self:GetPos() + self:GetUp() * 5, 22, 22, Color(255, 50, 40))
		end
	end
end
