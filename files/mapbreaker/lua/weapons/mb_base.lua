AddCSLuaFile()
-- Shared by all Procedural Damage tools: draws a real model in your hands, and swings or grinds it at things.
SWEP.PrintName = "Procedural Damage tool"
SWEP.Category = "Procedural Damage"
SWEP.Spawnable = false
SWEP.Author = "Procedural Damage"
SWEP.UseHands = true
SWEP.ViewModel = "models/weapons/c_crowbar.mdl"
SWEP.WorldModel = "models/weapons/w_crowbar.mdl"
SWEP.ViewModelFOV = 56
SWEP.DrawAmmo = false
SWEP.Slot = 0
SWEP.SlotPos = 5
SWEP.HoldType = "melee2"
SWEP.Primary = { ClipSize = -1, DefaultClip = -1, Automatic = true, Ammo = "none" }
SWEP.Secondary = { ClipSize = -1, DefaultClip = -1, Automatic = false, Ammo = "none" }

SWEP.Kind = "pick"
SWEP.Radius, SWEP.Depth, SWEP.Strength = 16, 18, 0.6
SWEP.Delay, SWEP.HitTime, SWEP.Reach, SWEP.Damage = 0.6, 0.16, 92, 30
SWEP.SwingSound = "weapons/iceaxe/iceaxe_swing1.wav"
-- models in the hand: { model, offset, angle, scale (number or Vector), material, colour }
SWEP.Parts = {}
SWEP.WorldParts = nil

function SWEP:Initialize() self:SetHoldType(self.HoldType) end
function SWEP:Deploy()
	self:SendWeaponAnim(ACT_VM_DRAW)
	self:SetNextPrimaryFire(CurTime() + 0.4)
	return true
end

function SWEP:Aim()
	local o = self:GetOwner()
	local tr = util.TraceLine({ start = o:GetShootPos(), endpos = o:GetShootPos() + o:GetAimVector() * self.Reach, filter = o, mask = MASK_SHOT })
	if not tr.Hit then -- thick swing for things that are easy to miss
		local h = util.TraceHull({ start = o:GetShootPos(), endpos = o:GetShootPos() + o:GetAimVector() * self.Reach * 0.85, mins = Vector(-8, -8, -8), maxs = Vector(8, 8, 8), filter = o, mask = MASK_SHOT })
		if IsValid(h.Entity) then return h end
	end
	return tr
end

function SWEP:Strike(strength, quiet)
	local o = self:GetOwner()
	if not IsValid(o) then return end
	local tr = self:Aim()
	local src, dir = o:GetShootPos(), o:GetAimVector()
	local bar = not IsValid(tr.Entity) and MB.BarAt(src, dir, tr.Hit and src:Distance(tr.HitPos) + 1 or self.Reach, 3)
	if bar then
		if not tr.Hit then tr.Hit, tr.HitPos, tr.HitNormal = true, bar.pos, -dir end -- nothing but the bar
		if SERVER then MB.BarHit(bar, self.Kind, strength, dir, o) end
	end
	if not tr.Hit then return end
	if CLIENT then return tr end
	local e = tr.Entity
	if IsValid(e) then
		if MB.IsPane(e) then if MB.cvTools:GetBool() then MB.PaneHit(e, tr.HitPos, dir, 40 * strength * (quiet and 0.1 or 1)) end
		elseif not (MB.Living(e) and not MB.cvNPC:GetBool()) then
			local d = DamageInfo()
			d:SetDamage(self.Damage * (strength / self.Strength)) d:SetAttacker(o) d:SetInflictor(self)
			d:SetDamageType(self.DamageType or DMG_CLUB) d:SetDamagePosition(tr.HitPos) d:SetDamageForce(dir * 4000)
			local carve = MB.cvTools:GetBool() and MB.CanCarve(e)
			if carve then MB.PropTool(e, tr.HitPos, dir, self.PropKind or self.Kind, self.Radius * 0.6, self.Depth, o, strength) else
				e:TakeDamageInfo(d)
				local c = e:GetClass()
				if not MB.cvTools:GetBool() then elseif c == "prop_door_rotating" or c == "func_door" or c == "func_door_rotating" then -- a few good hits and it's off
					e.mbKnocks = (e.mbKnocks or 0) + strength * (MB.Kinds[self.Kind].wood or 0)
					e:EmitSound("physics/wood/wood_panel_impact_hard1.wav", 80)
					if e.mbKnocks > 4 then MB.BreakDoor(e, tr.HitPos, dir) end
				end
			end
			local ph = e:GetPhysicsObject()
			if IsValid(ph) then ph:ApplyForceOffset(dir * math.min(ph:GetMass(), 80) * 130 * (quiet and 0.15 or 1), tr.HitPos) end
			if e:IsPlayer() or (e:IsNPC() and not quiet) then e:EmitSound("Weapon_Crowbar.Melee_Hit") end
		end
	elseif tr.HitWorld and not tr.HitSky then
		MB.ToolHit(self.Kind, tr.HitPos, tr.HitNormal, dir, self.Radius, self.Depth, o, strength)
	end
	return tr
end

function SWEP:PrimaryAttack()
	local o = self:GetOwner()
	self:SetNextPrimaryFire(CurTime() + self.Delay)
	o:SetAnimation(PLAYER_ATTACK1)
	self:SendWeaponAnim(self:Aim().Hit and ACT_VM_HITCENTER or ACT_VM_MISSCENTER)
	self:EmitSound(self.SwingSound, 70, math.random(85, 100), 0.7)
	timer.Simple(self.HitTime, function()
		if not IsValid(self) or not IsValid(o) or o:GetActiveWeapon() ~= self then return end
		local tr = self:Strike(self.Strength)
		if tr and tr.Hit and SERVER then o:ViewPunch(Angle(math.Rand(-1.4, -0.6), math.Rand(-0.6, 0.6), 0) * (self.Kick or 1)) end
	end)
end
function SWEP:SecondaryAttack() end

if SERVER then return end

local function model(self, i, p)
	self.mbModels = self.mbModels or {}
	local m = self.mbModels[i]
	if not IsValid(m) then
		m = ClientsideModel(p[1], RENDERGROUP_OTHER)
		if not IsValid(m) then return end
		m:SetNoDraw(true)
		local s = p[4] or 1
		local x = Matrix()
		x:Scale(isvector(s) and s or Vector(s, s, s))
		m:EnableMatrix("RenderMultiply", x)
		if p[5] then m:SetMaterial(p[5]) end
		self.mbModels[i] = m
	end
	return m
end

function SWEP:DrawParts(parts, pos, ang, from)
	for i, p in ipairs(parts) do
		local m = model(self, from + i, p)
		if m then
			local wp, wa = LocalToWorld(p[2] or vector_origin, p[3] or angle_zero, pos, ang)
			m:SetPos(wp) m:SetAngles(wa) m:SetRenderOrigin(wp) m:SetRenderAngles(wa)
			m:SetupBones()
			local c = p[6]
			if c then render.SetColorModulation(c[1], c[2], c[3]) end
			m:DrawModel()
			if c then render.SetColorModulation(1, 1, 1) end
			m:SetRenderOrigin() m:SetRenderAngles()
		end
	end
end

-- the gamemode draws the hands right after this, and they should be seen
hook.Add("PostDrawViewModel", "mb_hands", function(_, _, w) if IsValid(w) and w.mbHidden then render.SetBlend(1) end end)
function SWEP:PreDrawViewModel(vm) self.mbHidden = #self.Parts > 0 if self.mbHidden then render.SetBlend(0) end end
function SWEP:PostDrawViewModel(vm)
	if #self.Parts == 0 then return end
	render.SetBlend(1)
	if self.ViewParts then self:DrawParts(self.ViewParts, vm:GetPos(), vm:GetAngles(), 20) return end -- x forward, y left, z up from your eyes
	local b = vm:LookupBone("ValveBiped.Bip01_R_Hand")
	local m = b and vm:GetBoneMatrix(b)
	if not m then return end
	self:DrawParts(self.Parts, m:GetTranslation(), m:GetAngles(), 0)
end

function SWEP:DrawWorldModel()
	local o = self:GetOwner()
	local parts = self.WorldParts or self.Parts
	if #parts == 0 then self:DrawModel() return end
	if IsValid(o) then
		local b = o:LookupBone("ValveBiped.Bip01_R_Hand")
		local m = b and o:GetBoneMatrix(b)
		if m then self:DrawParts(parts, m:GetTranslation(), m:GetAngles(), 50) end
	else self:DrawParts(parts, self:GetPos(), self:GetAngles(), 50) end
end

function SWEP:Clean() for _, m in pairs(self.mbModels or {}) do if IsValid(m) then m:Remove() end end self.mbModels = nil end
function SWEP:OnRemove() self:Clean() end

-- What am I pointing at, and will this tool do anything to it?
local names = { concrete = "Concrete", brick = "Brick", plaster = "Plaster", tile = "Tile", wood = "Wood", metal = "Metal", glass = "Glass", dirt = "Earth", rock = "Rock", sky = "Sky" }
function SWEP:DrawHUD()
	if self.NoHint or not MB.World or not MB.World.cats then return end
	if (self.hintAt or 0) < RealTime() then
		self.hintAt = RealTime() + 0.1
		local tr = self:Aim()
		local o = self:GetOwner()
		self.bar = not IsValid(tr.Entity) and MB.BarAt(o:GetShootPos(), o:GetAimVector(), tr.Hit and o:GetShootPos():Distance(tr.HitPos) + 1 or self.Reach, 3) or nil
		self.hint = tr.HitWorld and not tr.HitSky and MB.CatAt(tr.HitPos, tr.Normal) or nil
	end
	if self.bar then
		draw.SimpleTextOutlined(self.bar.kind.name .. " - can be broken", "Trebuchet18", ScrW() / 2, ScrH() / 2 + 34, Color(255, 200, 110), TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP, 1, Color(0, 0, 0, 160))
		return
	end
	local c = self.hint
	if not c or not MB.Kinds[self.Kind] then return end
	local m = MB.Kinds[self.Kind][c] or 0
	local txt, col = "Easy", Color(140, 230, 140)
	if m < 0.2 then txt, col = "Too tough for this", Color(255, 110, 100) elseif m < 0.6 then txt, col = "Hard", Color(255, 200, 110) elseif m < 0.9 then txt, col = "OK", Color(235, 235, 160) end
	draw.SimpleTextOutlined(names[c] .. " - " .. txt, "Trebuchet18", ScrW() / 2, ScrH() / 2 + 34, col, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP, 1, Color(0, 0, 0, 160))
end

if CLIENT then
	local icons = {}
	function SWEP:DrawWeaponSelection(x, y, w, h, alpha)
		local c = self:GetClass()
		icons[c] = icons[c] or Material("entities/" .. c .. ".png", "smooth")
		if icons[c]:IsError() then return end
		local s = math.min(w, h) * 0.9
		surface.SetDrawColor(255, 255, 255, alpha)
		surface.SetMaterial(icons[c])
		surface.DrawTexturedRect(x + (w - s) / 2, y + (h - s) / 2, s, s)
	end
end
