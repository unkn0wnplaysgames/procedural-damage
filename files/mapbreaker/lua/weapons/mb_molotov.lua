AddCSLuaFile()
SWEP.Base = "mb_base"
SWEP.PrintName = "Molotov"
SWEP.Category = "Procedural Damage"
SWEP.Spawnable = true
SWEP.Slot = 4
SWEP.SlotPos = 5
SWEP.Instructions = "Left click: throw. Right click: a short toss.\nSets buildings on fire. The fire spreads, burns through walls and floors, and in the end brings them down."
SWEP.ViewModel = "models/weapons/c_grenade.mdl"
SWEP.HoldType = "grenade"
SWEP.NoHint = true
SWEP.Primary = { ClipSize = -1, DefaultClip = -1, Automatic = false, Ammo = "none" }
SWEP.Parts = { { "models/props_junk/garbage_glassbottle003a.mdl", Vector(3.5, 2, -1), Angle(0, 0, 180), 0.9 } }
SWEP.UseHands = false
SWEP.ViewParts = { { "models/props_junk/garbage_glassbottle003a.mdl", Vector(18, -7, -7), Angle(12, 0, 8), 0.85 } }
function SWEP:Throw(speed)
	self:SetNextPrimaryFire(CurTime() + 1)
	self:SetNextSecondaryFire(CurTime() + 1)
	local o = self:GetOwner()
	self:SendWeaponAnim(ACT_VM_THROW)
	o:SetAnimation(PLAYER_ATTACK1)
	if CLIENT then return end
	timer.Simple(0.12, function()
		if not IsValid(self) or not IsValid(o) then return end
		if not MB.cvFire:GetBool() and (o.mbToldAt or 0) < CurTime() then
			o.mbToldAt = CurTime() + 12
			o:ChatPrint("[Procedural Damage] Fire is switched off. Turn it on under Utilities > Procedural Damage > Server.")
		else MB.WhyNot(o) end
		local e = ents.Create("mb_ent_molotov")
		local s = o:GetShootPos()
		local tr = util.TraceLine({ start = s, endpos = s + o:GetAimVector() * 26 + o:GetRight() * 6, filter = o })
		e:SetPos(tr.HitPos - o:GetAimVector() * (tr.Hit and 8 or 0)) e:SetAngles(o:EyeAngles() + Angle(60, 0, 0))
		e:SetOwner(o) e.Att = o e.Lit = true
		e:Spawn()
		local ph = e:GetPhysicsObject()
		if IsValid(ph) then ph:SetVelocity(o:GetVelocity() + o:GetAimVector() * speed + Vector(0, 0, 90)) ph:AddAngleVelocity(VectorRand() * 500) end
		timer.Simple(0.6, function() if IsValid(self) then self:SendWeaponAnim(ACT_VM_DRAW) end end)
	end)
end
function SWEP:PrimaryAttack() self:Throw(950) end
function SWEP:SecondaryAttack() self:Throw(380) end
