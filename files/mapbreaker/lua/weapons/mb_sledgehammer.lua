AddCSLuaFile()
SWEP.Base = "mb_base"
SWEP.PrintName = "Sledgehammer"
SWEP.Category = "Procedural Damage"
SWEP.Spawnable = true
SWEP.SlotPos = 7
SWEP.Instructions = "Slow and heavy: knocks wide holes in walls, dents metal, snaps bars, takes doors off."
SWEP.Kind = "sledge"
SWEP.Radius, SWEP.Depth, SWEP.Strength = 30, 34, 1
SWEP.Delay, SWEP.HitTime, SWEP.Damage, SWEP.Kick = 1.05, 0.2, 75, 3
SWEP.Parts = {
	{ "models/props_docks/dock01_pole01a_128.mdl", Vector(3.4, 1.4, -8), Angle(0, 0, 0), Vector(0.12, 0.12, 0.26) },
	{ "models/hunter/blocks/cube025x05x025.mdl", Vector(3.4, 3.9, -26.5), Angle(0, 90, 0), Vector(0.42, 0.42, 0.42), "phoenix_storms/metalfloor_2-3" },
}
