AddCSLuaFile()
SWEP.Base = "mb_base"
SWEP.PrintName = "Repair Gun"
SWEP.Category = "Procedural Damage"
SWEP.Spawnable = true
SWEP.Slot = 5
SWEP.Instructions = "Left click: mend the holes where you're pointing. Right click (admin): mend the whole map."
SWEP.ViewModel = "models/weapons/c_physcannon.mdl"
SWEP.WorldModel = "models/weapons/w_physics.mdl"
SWEP.HoldType = "physgun"
SWEP.NoHint = true
SWEP.Primary = { ClipSize = -1, DefaultClip = -1, Automatic = false, Ammo = "none" }
function SWEP:PrimaryAttack()
	self:SetNextPrimaryFire(CurTime() + 0.5)
	self:SendWeaponAnim(ACT_VM_PRIMARYATTACK)
	if CLIENT then return end
	local o = self:GetOwner()
	local s, d = o:GetShootPos(), o:GetAimVector()
	-- the hole nearest to where you look, even if you look straight through it
	local best, bd = nil, 90 * 90
	for _, c in ipairs(MB.Cuts) do
		local p = Vector(c.x, c.y, c.z)
		local along = (p - s):Dot(d)
		if along > 0 and along < 3000 then
			local q = (s + d * along):DistToSqr(p) / math.max((c.r / 20) ^ 2, 1)
			if q < bd then best, bd = c, q end
		end
	end
	if best and MB.Repair(Vector(best.x, best.y, best.z), math.max(best.r * 1.8, 40)) then self:EmitSound("weapons/physcannon/energy_bounce1.wav") else self:EmitSound("weapons/physcannon/physcannon_dryfire.wav") end
end
function SWEP:SecondaryAttack()
	self:SetNextSecondaryFire(CurTime() + 1)
	if SERVER and self:GetOwner():IsAdmin() then MB.Repair() self:EmitSound("weapons/physcannon/energy_bounce2.wav") end
end
