AddCSLuaFile()
SWEP.Base = "mb_c4"
SWEP.PrintName = "Breaching Charge"
SWEP.Category = "Procedural Damage"
SWEP.Spawnable = true
SWEP.Slot = 4
SWEP.SlotPos = 7
SWEP.Instructions = "Sticks to a wall and cuts a person-sized doorway straight through it, metal included, 3 seconds later. Stand to the side."
SWEP.Charge = "mb_ent_breach"
SWEP.WorldModel = "models/weapons/w_slam.mdl"
SWEP.ViewModel = "models/weapons/c_slam.mdl"
function SWEP:SecondaryAttack() end
