AddCSLuaFile()
--[[ The engine never sends players a thing that lies wholly in what it takes for solid ground, so props in a dug-out hole
     would vanish. This is always sent, and whatever it is fixed to is sent along with it. It can't be seen or touched. ]]
ENT.Type = "anim"
ENT.PrintName = "Procedural Damage beacon"
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.DoNotDuplicate = true

if SERVER then
	function ENT:Initialize()
		self:SetModel("models/props_junk/PopCan01a.mdl")
		self:DrawShadow(false)
		self:SetMoveType(MOVETYPE_NONE)
		self:SetSolid(SOLID_NONE)
	end
	function ENT:UpdateTransmitState() return TRANSMIT_ALWAYS end
else
	function ENT:Draw() end
end
function ENT:CanTool() return false end
function ENT:CanProperty() return false end
