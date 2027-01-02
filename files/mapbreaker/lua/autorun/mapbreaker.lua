-- Procedural Damage: real, walk-through destruction of any Source map.
MB = MB or {}

local shared = { "sh_config", "sh_native", "sh_csg", "sh_bsp", "sh_carve", "sh_inner", "sh_trace", "sh_bodies", "sh_move", "sh_bullets", "sh_props", "sh_panes", "sh_flash", "sh_clock" }
local server = { "sv_damage", "sv_compat", "sv_acf", "sv_physics", "sv_stress", "sv_fire", "sv_net" }
local client = { "cl_native", "cl_look", "cl_lamp", "cl_shape", "cl_light", "cl_inner", "cl_render", "cl_open", "cl_bugs", "cl_spill", "cl_cracks", "cl_effects", "cl_stress", "cl_fire", "cl_water", "cl_net", "cl_menu" }

for _, f in ipairs(shared) do
	if SERVER then AddCSLuaFile("mapbreaker/" .. f .. ".lua") end
	include("mapbreaker/" .. f .. ".lua")
end
for _, f in ipairs(client) do
	if SERVER then AddCSLuaFile("mapbreaker/" .. f .. ".lua") else include("mapbreaker/" .. f .. ".lua") end
end
if SERVER then
	for _, f in ipairs(server) do include("mapbreaker/" .. f .. ".lua") end
	-- players who join get the textures and icons too
	for _, f in ipairs(file.Find("materials/mapbreaker/*", "GAME")) do resource.AddSingleFile("materials/mapbreaker/" .. f) end
	for _, f in ipairs(file.Find("materials/entities/mb_*.png", "GAME")) do resource.AddSingleFile("materials/entities/" .. f) end
end
