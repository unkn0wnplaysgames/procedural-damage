--[[ Flashlights. The engine casts their shadows from the map as it was built: a wall keeps its shadow where it has a hole.
     So once a map has holes, players carry a light of ours. Your own shines from your eyes and needs no shadows at all,
     since whatever it can't reach is out of your sight too. ]]
if SERVER then
	local function set(ply, on)
		ply:SetNW2Bool("mb_light", on)
	end
	local function ours() return MB.cvLight:GetBool() and MB.World and MB.Cuts and #MB.Cuts > 0 end
	hook.Add("PlayerSwitchFlashlight", "mb_flash", function(ply, on)
		if ply:GetNW2Bool("mb_light") then
			set(ply, false)
			ply:EmitSound("items/flashlight1.wav", 60)
			return false
		end
		if not on or not ours() or not ply:Alive() or not ply:CanUseFlashlight() then return end
		set(ply, true)
		ply:EmitSound("items/flashlight1.wav", 60)
		return false
	end)
	timer.Create("mb_flash", 0.4, 0, function()
		for _, p in player.Iterator() do
			local mine = ours()
			if mine and p:FlashlightIsOn() then -- it was on already when the first hole was made
				p:Flashlight(false)
				set(p, true)
			elseif p:GetNW2Bool("mb_light") and (not mine or not p:Alive() or not p:CanUseFlashlight()) then
				set(p, false)
				if not mine and p:Alive() then p:Flashlight(true) end
			end
		end
	end)
	return
end

local lights = {}
local function number(name, or_) local c = GetConVar(name) return c and c:GetFloat() or or_ end

hook.Add("Think", "mb_flash", function()
	local me = LocalPlayer()
	if not IsValid(me) then return end
	for p, l in pairs(lights) do
		if not IsValid(p) or not p:Alive() or p:IsDormant() or not p:GetNW2Bool("mb_light") then
			if IsValid(l[1]) then l[1]:Remove() end
			lights[p] = nil
		end
	end
	for _, p in player.Iterator() do
		if p:GetNW2Bool("mb_light") and p:Alive() and not p:IsDormant() and (p == me or p:GetPos():DistToSqr(me:GetPos()) < 2500 * 2500) then
			local L = lights[p]
			local l = L and L[1]
			if not IsValid(l) then
				l = ProjectedTexture()
				if not IsValid(l) then return end
				L = { l }
				lights[p] = L
				l:SetTexture("effects/flashlight001")
				l:SetFOV(number("r_flashlightfov", 45))
				l:SetNearZ(4)
				l:SetFarZ(number("r_flashlightfar", 750))
				l:SetConstantAttenuation(number("r_flashlightconstant", 0))
				l:SetLinearAttenuation(number("r_flashlightlinear", 100))
				l:SetQuadraticAttenuation(number("r_flashlightquadratic", 0))
				l:SetBrightness(1)
			end
			local own = p == me and GetViewEntity() == me and not me:ShouldDrawLocalPlayer()
			if L.own ~= own then L.own = own l:SetEnableShadows(not own) end
			l:SetPos(own and p:EyePos() or p:EyePos() + p:GetAimVector() * 8)
			l:SetAngles(own and p:EyeAngles() or p:GetAimVector():Angle())
			l:Update()
		end
	end
end)
hook.Add("ShutDown", "mb_flash", function() for _, l in pairs(lights) do if IsValid(l[1]) then l[1]:Remove() end end lights = {} end)
