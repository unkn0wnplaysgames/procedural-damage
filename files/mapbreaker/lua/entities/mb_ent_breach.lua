AddCSLuaFile()
ENT.Type = "anim"
ENT.Base = "mb_ent_charge"
ENT.PrintName = "Breaching Charge"
ENT.Category = "Procedural Damage"
ENT.Spawnable = false
ENT.Model = "models/weapons/w_slam.mdl"
ENT.Reach, ENT.Damage = 60, 120
function ENT:Setup() self:Light(3) end
function ENT:Explode()
	local dir = self.Dir or -self:GetUp()
	local p = self:GetPos()
	local e = EffectData()
	e:SetOrigin(p) e:SetScale(1) e:SetMagnitude(1)
	MB.Quiet = true
	util.Effect("Explosion", e, true, true)
	util.ScreenShake(p, 9, 40, 1, 700)
	util.BlastDamage(self, IsValid(self.Att) and self.Att or self, p - dir * 10, 130, self.Damage)
	MB.Quiet = false
	local par = self:GetParent()
	if IsValid(par) and MB.CanCarve(par) then MB.PropCut(par, p, dir, "breach", 30, 60, self.Att) return end
	-- everything goes forward: a tall hole, straight through
	local up = math.abs(dir.z) < 0.7 and Vector(0, 0, 1) or Vector(0, 0, 0)
	for i = -1, 1, up.z > 0 and 2 or 3 do
		MB.Cut({ kind = "breach", pos = p + dir * 1 + up * 17 * i, dir = dir, r = 37, depth = 120, attacker = self.Att })
	end
end
