AddCSLuaFile()
SWEP.Base = "mb_base"
SWEP.PrintName = "C4"
SWEP.Category = "Procedural Damage"
SWEP.Spawnable = true
SWEP.Slot = 4
SWEP.SlotPos = 6
SWEP.Instructions = "Left click: stick a charge to anything. Right click: detonate all of yours. Reload: pick one up."
SWEP.ViewModel = "models/weapons/cstrike/c_c4.mdl"
SWEP.WorldModel = "models/weapons/w_c4.mdl"
SWEP.HoldType = "slam"
SWEP.NoHint = true
SWEP.Primary = { ClipSize = -1, DefaultClip = -1, Automatic = false, Ammo = "none" }
SWEP.Parts = {}
SWEP.Charge = "mb_ent_c4"
function SWEP:PrimaryAttack()
	self:SetNextPrimaryFire(CurTime() + 0.6)
	local o, tr = self:GetOwner(), self:Aim()
	if not tr.Hit or tr.HitSky or (IsValid(tr.Entity) and tr.Entity:IsPlayer()) then return end
	o:SetAnimation(PLAYER_ATTACK1)
	if CLIENT then return end
	local e = ents.Create(self.Charge)
	e.Att = o
	e:SetPos(tr.HitPos + tr.HitNormal * 0.5)
	local a = tr.HitNormal:Angle()
	a:RotateAroundAxis(a:Right(), -90)
	if math.abs(tr.HitNormal.z) > 0.7 then a:RotateAroundAxis(tr.HitNormal, o:EyeAngles().y) else a:RotateAroundAxis(tr.HitNormal, 180) end
	e:SetAngles(a)
	e:Spawn()
	e:Stick(tr)
	e:EmitSound("weapons/c4/c4_plant.wav", 70)
	undo.Create("C4") undo.AddEntity(e) undo.SetPlayer(o) undo.Finish()
end
function SWEP:SecondaryAttack()
	self:SetNextSecondaryFire(CurTime() + 0.5)
	if CLIENT then return end
	local o = self:GetOwner()
	o:EmitSound("weapons/c4/c4_click.wav", 70)
	local n = 0
	for _, e in ipairs(ents.FindByClass("mb_ent_c4")) do
		if e.Att == o then e:Light(0.15 + n * 0.12) n = n + 1 end
	end
end
function SWEP:Reload()
	if CLIENT or (self.nextPick or 0) > CurTime() then return end
	self.nextPick = CurTime() + 0.4
	local e = self:Aim().Entity
	if IsValid(e) and e.Att == self:GetOwner() and e.Stick then e:Remove() self:EmitSound("items/ammo_pickup.wav") end
end
