AddCSLuaFile()
SWEP.Base = "mb_base"
SWEP.PrintName = "Jackhammer"
SWEP.Category = "Procedural Damage"
SWEP.Spawnable = true
SWEP.SlotPos = 8
SWEP.Instructions = "Hold to grind narrow, deep holes in anything hard. Slowly gets through metal too."
SWEP.ViewModel = "models/weapons/c_shotgun.mdl"
SWEP.HoldType = "shotgun"
SWEP.Kind = "drill"
SWEP.Radius, SWEP.Depth, SWEP.Strength, SWEP.Damage = 12, 46, 0.32, 5
SWEP.Delay, SWEP.Reach = 0.075, 96
SWEP.DamageType = DMG_SLASH
SWEP.Parts = {
	{ "models/props_c17/trappropeller_engine.mdl", Vector(8, 1.5, -3), Angle(-90, 0, 0), 0.32 },
	{ "models/props_junk/harpoon002a.mdl", Vector(24, 1.5, -4), Angle(0, 0, 0), Vector(0.35, 0.7, 0.7) },
}
SWEP.UseHands = false
SWEP.ViewParts = {
	{ "models/props_c17/trappropeller_engine.mdl", Vector(20, -7, -9), Angle(-90, 0, 0), 0.3 },
	{ "models/props_junk/harpoon002a.mdl", Vector(36, -7, -9), Angle(0, 0, 0), Vector(0.28, 0.9, 0.9) },
}
function SWEP:PrimaryAttack()
	self:SetNextPrimaryFire(CurTime() + self.Delay)
	local o = self:GetOwner()
	self.busy = CurTime() + 0.15
	if SERVER then
		if not self.snd then self.snd = CreateSound(self, "ambient/machines/spin_loop.wav") end
		if not self.snd:IsPlaying() then self.snd:PlayEx(0.9, 150) end
		local tr = self:Strike(self.Strength, true)
		if tr and tr.Hit then o:ViewPunch(Angle(math.Rand(-0.25, 0.25), math.Rand(-0.25, 0.25), 0)) self.snd:ChangePitch(125, 0.1) else self.snd:ChangePitch(160, 0.1) end
	end
end
function SWEP:Think() if SERVER and self.snd and self.snd:IsPlaying() and CurTime() > (self.busy or 0) then self.snd:FadeOut(0.25) end end
function SWEP:Holster() if self.snd then self.snd:Stop() end return true end
function SWEP:OnRemove() if self.snd then self.snd:Stop() end if CLIENT then self:Clean() end end
if CLIENT then
	function SWEP:GetViewModelPosition(p, a)
		if self:GetOwner():KeyDown(IN_ATTACK) then p = p + a:Forward() * math.sin(CurTime() * 90) * 0.7 + VectorRand() * 0.05 end
		return p, a
	end
end
