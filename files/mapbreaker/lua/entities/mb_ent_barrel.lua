AddCSLuaFile()
ENT.Type = "anim"
ENT.Base = "mb_ent_charge"
ENT.PrintName = "Blast Barrel (huge)"
ENT.Category = "Procedural Damage"
ENT.Spawnable = true
ENT.AdminOnly = true
ENT.Model = "models/props_phx/oildrum001_explosive.mdl"
ENT.Reach, ENT.Damage = 330, 500
ENT.Wide, ENT.Deep = 1.15, 0.6 -- a huge, shallow bowl
function ENT:Setup() self:SetCollisionGroup(COLLISION_GROUP_NONE) end
