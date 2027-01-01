AddCSLuaFile()
SWEP.Base = "mb_base"
SWEP.PrintName = "Dynamite"
SWEP.Category = "Procedural Damage"
SWEP.Spawnable = true
SWEP.Slot = 4
SWEP.Instructions = "Left click: throw a lit stick. Right click: set a bundle of three on a surface, with a longer fuse."
SWEP.ViewModel = "models/weapons/c_grenade.mdl"
SWEP.HoldType = "grenade"
SWEP.NoHint = true
SWEP.Primary = { ClipSize = -1, DefaultClip = -1, Automatic = false, Ammo = "none" }
SWEP.Parts = { { "models/dynamite/dynamite.mdl", Vector(3.5, 2, 3), Angle(0, 0, 180), 0.35 } }
SWEP.UseHands = false
SWEP.ViewParts = { { "models/dynamite/dynamite.mdl", Vector(18, -7, -10), Angle(12, 0, 8), 0.34 } }
function SWEP:PrimaryAttack()
	self:SetNextPrimaryFire(CurTime() + 1)
	self:SetNextSecondaryFire(CurTime() + 1)
	local o = self:GetOwner()
	self:SendWeaponAnim(ACT_VM_THROW)
	o:SetAnimation(PLAYER_ATTACK1)
	if CLIENT then return end
	timer.Simple(0.12, function()
		if not IsValid(self) or not IsValid(o) then return end
		local e = ents.Create("mb_ent_dynamite")
		local s = o:GetShootPos()
		local tr = util.TraceLine({ start = s, endpos = s + o:GetAimVector() * 26 + o:GetRight() * 6, filter = o })
		e:SetPos(tr.HitPos - o:GetAimVector() * (tr.Hit and 8 or 0)) e:SetAngles(o:EyeAngles() + Angle(60, 0, 0))
		e:SetOwner(o) e.Att = o
		e:Spawn()
		e:Light(3.5)
		local ph = e:GetPhysicsObject()
		if IsValid(ph) then ph:SetVelocity(o:GetVelocity() + o:GetAimVector() * 750 + Vector(0, 0, 90)) ph:AddAngleVelocity(VectorRand() * 500) end
		timer.Simple(0.6, function() if IsValid(self) then self:SendWeaponAnim(ACT_VM_DRAW) end end)
	end)
end
function SWEP:SecondaryAttack()
	self:SetNextPrimaryFire(CurTime() + 0.8)
	self:SetNextSecondaryFire(CurTime() + 0.8)
	if CLIENT then return end
	local o, tr = self:GetOwner(), self:Aim()
	if not tr.Hit or (IsValid(tr.Entity) and tr.Entity:IsPlayer()) then return end
	local e = ents.Create("mb_ent_dynamite")
	e.Bundle = true e.Att = o
	e:SetPos(tr.HitPos + tr.HitNormal * 2.5) e:SetAngles(tr.HitNormal:Angle() + Angle(90, 0, 0))
	e:Spawn()
	e:Stick(tr) e:Light(6)
end
