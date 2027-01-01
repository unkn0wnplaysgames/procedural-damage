AddCSLuaFile()
ENT.Type = "anim"
ENT.PrintName = "Map piece"
ENT.Spawnable = false
ENT.DisableDuplicator = true
ENT.DoNotDuplicate = true
ENT.PhysgunDisabled = true
ENT.mbSolid = true

if CLIENT then function ENT:Draw() end return end

-- Several ways to make one. Which of them the physics takes notice of is found out when the map starts (MB.TestCopies).
function ENT:Initialize()
	local kind = self.kind or MB.Copies and MB.Copies.kind or 1
	self.kind = kind
	if kind >= 2 then self:SetModel("models/hunter/blocks/cube025x025x025.mdl") end
	self:SetSolid(SOLID_VPHYSICS)
	if kind == 21 then
		self:SetModel("models/hunter/plates/plate1x1.mdl")
		self:PhysicsInit(SOLID_VPHYSICS)
	elseif kind == 8 then -- one solid after the other, as a mesh of triangles would be
		if not self:PhysicsInitConvex(self.mesh[1]) or #self.mesh > 1 and not self:PhysicsInitMultiConvex(self.mesh) then self:Remove() return end
	elseif not self:PhysicsInitMultiConvex(self.mesh) then self:Remove() return end
	self.mesh = nil
	self:SetMoveType(kind >= 3 and MOVETYPE_VPHYSICS or MOVETYPE_NONE)
	self:SetSolid(SOLID_VPHYSICS)
	if kind ~= 4 then self:EnableCustomCollisions(true) end
	if kind < 5 then self:SetCustomCollisionCheck(true) self:SetNoDraw(true) end -- 5: as ordinary as can be
	self:DrawShadow(false)
	local ph = self:GetPhysicsObject()
	if IsValid(ph) then
		if kind == 4 then ph:SetContents(CONTENTS_SOLID) ph:EnableCollisions(true) end
		-- 6: held still only once it is part of the game; 7: weighs something, like a prop does
		if kind == 7 then ph:SetMass(500) ph:Wake() end
		if kind == 6 then timer.Simple(0, function() if IsValid(ph) then ph:EnableMotion(false) end end) else ph:EnableMotion(false) end
		if kind < 6 then ph:SetMaterial("concrete") end
	end
	if kind < 5 then self:CollisionRulesChanged() end
end

function ENT:TestCollision() return false end -- traces hit the map itself
function ENT:UpdateTransmitState() return (self.kind or MB.Copies and MB.Copies.kind or 1) >= 5 and TRANSMIT_PVS or TRANSMIT_NEVER end
function ENT:CanTool() return false end
function ENT:CanProperty() return false end
