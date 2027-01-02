-- Settings, and how tough each kind of material is.
MB.Version = "1.2"
local flags = { FCVAR_ARCHIVE, FCVAR_REPLICATED }
MB.cvOn = CreateConVar("mb_enabled", "1", flags, "Map destruction on/off", 0, 1)
MB.cvPower = CreateConVar("mb_power", "1", flags, "Size of the holes", 0.25, 3)
MB.cvDepth = CreateConVar("mb_depth", "1", flags, "How deep everything digs", 0.5, 3)
MB.cvWalls = CreateConVar("mb_walls", "3", flags, "How many more walls behind the first one a blow or blast can break", 0, 8)
MB.cvLight = CreateConVar("mb_flashlight", "1", flags, "Flashlights shine through holes", 0, 1)
MB.cvBullets = CreateConVar("mb_bullets", "1", flags, "Bullets chip away at walls", 0, 1)
MB.cvPen = CreateConVar("mb_penetration", "1", flags, "Bullets go through thin walls", 0, 1)
MB.cvProps = CreateConVar("mb_impacts", "1", flags, "Heavy, fast props and vehicles smash walls", 0, 1)
MB.cvBlasts = CreateConVar("mb_explosions", "1", flags, "Every explosion breaks the map, not only this addon's", 0, 1)
MB.cvTools = CreateConVar("mb_tools", "1", flags, "Hand tools, crowbars and other melee weapons break the map", 0, 1)
MB.cvCollapse = CreateConVar("mb_collapse", "1", flags, "Pieces of map that nothing holds up fall and become physics objects", 0, 1)
MB.cvStress = CreateConVar("mb_stress", "1", flags, "Structures that lose their hold crack, groan and give way", 0, 1)
MB.cvFire = CreateConVar("mb_fire", "1", flags, "Buildings can burn", 0, 1)
MB.cvFireBlasts = CreateConVar("mb_fire_blasts", "1", flags, "Explosions leave small fires behind", 0, 1)
MB.cvFireSpeed = CreateConVar("mb_fire_speed", "1", flags, "How fast fire spreads", 0.25, 4)
MB.cvMaxFires = CreateConVar("mb_maxfires", "60", flags, "Most places that burn at once", 5, 150)
MB.cvCarve = CreateConVar("mb_props", "1", flags, "Props get holes and break apart too", 0, 1)
MB.cvNPC = CreateConVar("mb_hurt_npcs", "0", flags, "Procedural Damage explosives and tools also hurt NPCs, ragdolls and turrets", 0, 1)
MB.cvChunks = CreateConVar("mb_maxchunks", "150", flags, "Most cut-off pieces of map lying around as physics objects", 0, 300)
MB.cvMax = CreateConVar("mb_maxcuts", "2500", flags, "Most holes a map can have at once", 50, 6000)

MB.ServerSettings = { mb_enabled = true, mb_power = true, mb_depth = true, mb_walls = true, mb_flashlight = true, mb_bullets = true, mb_penetration = true, mb_impacts = true, mb_explosions = true,
	mb_tools = true, mb_collapse = true, mb_stress = true, mb_fire = true, mb_fire_blasts = true, mb_fire_speed = true, mb_maxfires = true, mb_props = true, mb_hurt_npcs = true, mb_maxchunks = true, mb_maxcuts = true }

--[[ Categories. hp: bullet damage needed to knock a chip out. pen: units of it a 10 damage bullet goes through.
     inside: texture of a broken surface, best first. ]]
MB.Mats = {
	concrete = { hp = 95, pen = 3, dust = { 150, 146, 140 }, inside = { "mapbreaker/concrete", "nature/cliffface002a", "concrete/concretewall001a", "concrete/concretefloor033a" }, snd = "concrete" },
	brick = { hp = 65, pen = 4, dust = { 150, 105, 85 }, inside = { "mapbreaker/brick", "brick/brickwall001a", "brick/brickwall014a" }, snd = "concrete" },
	plaster = { hp = 22, pen = 12, dust = { 205, 200, 190 }, inside = { "mapbreaker/plaster", "nature/cliffface002a", "concrete/concretewall001a", "concrete/concretefloor033a" }, snd = "plaster" },
	tile = { hp = 45, pen = 5.5, dust = { 185, 185, 180 }, inside = { "mapbreaker/tile", "nature/cliffface002a", "concrete/concretewall001a", "concrete/concretefloor033a" }, snd = "concrete" },
	wood = { hp = 34, pen = 11, dust = { 130, 100, 70 }, inside = { "mapbreaker/wood", "wood/woodwall009a", "wood/woodfloor005a" }, snd = "wood" },
	metal = { hp = 360, pen = 0.9, dust = { 90, 90, 92 }, inside = { "mapbreaker/metal", "metal/metalfloor001a", "metal/metalwall041a" }, snd = "metal" },
	glass = { hp = 4, pen = 40, dust = { 200, 215, 220 }, inside = { "glass/glasswindow007a" }, snd = "glass" },
	dirt = { hp = 45, pen = 2.5, dust = { 110, 88, 62 }, inside = { "mapbreaker/dirt", "nature/dirtwall001a", "nature/dirtfloor003a", "nature/dirtfloor011a" }, snd = "dirt" },
	rock = { hp = 125, pen = 2, dust = { 130, 125, 118 }, inside = { "mapbreaker/rock", "nature/cliffface002a", "nature/cliffface001a", "concrete/concretefloor033a" }, snd = "concrete" },
	sky = { hp = math.huge, pen = 0, solid = true, dust = { 0, 0, 0 }, inside = { "mapbreaker/dirt", "nature/dirtwall001a" }, snd = "dirt" },
}

--[[ How easily each tool gets through each material. 1 is easy, below 0.2 it does nothing at all. ]]
MB.Kinds = {
	bullet = { concrete = 1, brick = 1, plaster = 1, tile = 1, wood = 1, metal = 1, glass = 1, dirt = 1, rock = 1 },
	blast = { concrete = 0.95, brick = 1.1, plaster = 1.3, tile = 1, wood = 1.2, metal = 0.55, glass = 1.6, dirt = 1, rock = 0.75 },
	breach = { concrete = 1, brick = 1, plaster = 1.1, tile = 1, wood = 1.1, metal = 0.85, glass = 1.4, dirt = 0.6, rock = 0.85 },
	pick = { concrete = 0.9, brick = 1.05, plaster = 1.3, tile = 1, wood = 0.8, metal = 0.25, glass = 1.6, dirt = 0.9, rock = 0.9 },
	shovel = { concrete = 0, brick = 0, plaster = 0.6, tile = 0, wood = 0.25, metal = 0, glass = 1.4, dirt = 1.3, rock = 0.15 },
	sledge = { concrete = 0.95, brick = 1.2, plaster = 1.4, tile = 1.2, wood = 1.2, metal = 0.45, glass = 1.8, dirt = 0.5, rock = 0.85 },
	drill = { concrete = 1, brick = 1, plaster = 1, tile = 1, wood = 0.9, metal = 0.7, glass = 1.4, dirt = 0.9, rock = 1 },
	torch = { concrete = 0, brick = 0, plaster = 0.5, tile = 0, wood = 0.7, metal = 1, glass = 1, dirt = 0, rock = 0 },
	burn = { concrete = 0.5, brick = 0.55, plaster = 1, tile = 0.5, wood = 1.2, metal = 0, glass = 1, dirt = 0, rock = 0 },
	snap = {},
	laser = { concrete = 1, brick = 1, plaster = 1, tile = 1, wood = 1, metal = 1, glass = 1, dirt = 1, rock = 1 },
	smash = { concrete = 0.85, brick = 1.05, plaster = 1.2, tile = 1, wood = 1.15, metal = 0.4, glass = 1.8, dirt = 0.5, rock = 0.5 },
}
MB.KindNames = { "bullet", "blast", "breach", "pick", "shovel", "sledge", "drill", "torch", "smash", "rifle", "heavy", "shot", "gouge", "exit", "snap", "laser", "fail", "drop", "burn" }
MB.KindID = {}
for i, k in ipairs(MB.KindNames) do MB.KindID[k] = i end
MB.Kinds.fail = MB.Kinds.laser -- gives way under its own weight
for _, k in ipairs({ "rifle", "heavy", "shot", "gouge", "exit" }) do MB.Kinds[k] = MB.Kinds.bullet end
MB.IsBullet = { bullet = true, rifle = true, heavy = true, shot = true, gouge = true, exit = true }

--[[ How wide and how deep a hole gets, for each tool in each material: { width, depth }, times the size the tool asks for.
     Concrete and rock flake off wide and shallow, wood takes narrow deep holes, metal small clean ones, plaster gives way at once. ]]
local gun = { concrete = { 1.15, 0.6 }, brick = { 1.35, 0.75 }, plaster = { 0.9, 1.7 }, tile = { 1.6, 0.55 }, wood = { 0.6, 1.5 }, metal = { 0.55, 0.6 }, glass = { 3, 1.5 }, dirt = { 0.8, 1.6 }, rock = { 1, 0.45 } }
local sizes = {
	bullet = gun, rifle = gun, heavy = gun,
	shot = { concrete = { 1, 0.6 }, brick = { 1.1, 0.8 }, plaster = { 1.1, 2 }, tile = { 1.2, 0.7 }, wood = { 0.9, 1.3 }, metal = { 0.6, 0.45 }, glass = { 2, 1.5 }, dirt = { 0.95, 1.4 }, rock = { 0.85, 0.5 } },
	gouge = { concrete = { 1, 0.9 }, brick = { 1.2, 0.9 }, plaster = { 1, 1.3 }, tile = { 1.3, 0.9 }, wood = { 0.8, 1.3 }, metal = { 0.6, 1.1 }, glass = { 3, 1.5 }, dirt = { 1, 1.2 }, rock = { 0.9, 0.7 } },
	exit = { concrete = { 1.25, 0.75 }, brick = { 1.4, 0.9 }, plaster = { 1.4, 0.8 }, tile = { 1.5, 0.7 }, wood = { 1, 1 }, metal = { 0.7, 0.5 }, glass = { 2, 1 }, dirt = { 0.9, 0.6 }, rock = { 1.1, 0.6 } },
	blast = { concrete = { 1, 1 }, brick = { 1.15, 1.2 }, plaster = { 1.4, 1.7 }, tile = { 1.15, 1 }, wood = { 1.25, 1.4 }, metal = { 0.6, 0.75 }, glass = { 1.7, 1.4 }, dirt = { 1.2, 0.95 }, rock = { 0.9, 0.85 } },
	breach = { concrete = { 1, 1 }, brick = { 1.1, 1 }, plaster = { 1.15, 1.2 }, tile = { 1, 1 }, wood = { 1.1, 1.1 }, metal = { 0.85, 0.9 }, glass = { 1.4, 1.2 }, dirt = { 0.7, 0.6 }, rock = { 0.85, 0.8 } },
	pick = { concrete = { 0.85, 0.95 }, brick = { 1.05, 1.1 }, plaster = { 1.1, 1.5 }, tile = { 1.2, 0.75 }, wood = { 0.65, 0.9 }, metal = { 0.35, 0.35 }, glass = { 1.7, 1.2 }, dirt = { 1, 1.2 }, rock = { 0.8, 0.65 } },
	shovel = { plaster = { 0.6, 0.6 }, wood = { 0.35, 0.4 }, glass = { 1.4, 1.2 }, dirt = { 1.1, 1.1 } },
	sledge = { concrete = { 0.95, 0.9 }, brick = { 1.2, 1.2 }, plaster = { 1.35, 1.7 }, tile = { 1.3, 0.8 }, wood = { 1.05, 1.3 }, metal = { 0.55, 0.5 }, glass = { 1.8, 1.5 }, dirt = { 0.6, 0.5 }, rock = { 0.85, 0.75 } },
	drill = { concrete = { 1, 1 }, brick = { 1.1, 1.1 }, plaster = { 1.1, 1.4 }, tile = { 1.1, 1 }, wood = { 0.8, 0.9 }, metal = { 0.7, 0.7 }, glass = { 1.6, 1.2 }, dirt = { 1.1, 1.2 }, rock = { 0.9, 0.8 } },
	torch = { plaster = { 1.2, 0.7 }, wood = { 1.4, 0.8 }, metal = { 1, 1 }, glass = { 1.2, 1 } },
	smash = { concrete = { 1, 0.85 }, brick = { 1.05, 0.95 }, plaster = { 1.2, 1.5 }, tile = { 1.1, 0.8 }, wood = { 1.1, 1.3 }, metal = { 0.7, 0.6 }, glass = { 1.7, 1.4 }, dirt = { 0.9, 0.6 }, rock = { 0.7, 0.45 } },
}
sizes.burn = { concrete = { 1, 0.5 }, brick = { 1, 0.6 }, plaster = { 1.3, 1.3 }, tile = { 1, 0.5 }, wood = { 1.35, 1.3 }, glass = { 1.5, 1 } }
sizes.laser = {}
for cat in pairs(MB.Kinds.laser) do sizes.laser[cat] = { 1, 1 } end
sizes.fail = {}
for cat in pairs(MB.Kinds.laser) do sizes.fail[cat] = { 1, 1 } end
-- p: form of the hole (1 a cone, 2 a bowl, 4 a straight shaft with a flat end). a: how ragged.
local forms = {
	burn = { 1.8, 1.4 }, laser = { 4, 0 }, fail = { 2.6, 1.3 },
	bullet = { 1.6, 1.3 }, rifle = { 1.8, 1.25 }, heavy = { 1.7, 1.35 }, shot = { 2.1, 1.45 }, gouge = { 2, 1 }, exit = { 1.4, 1.45 }, blast = { 1.9, 1.05 }, breach = { 3, 0.8 },
	pick = { 1.35, 1.15 }, shovel = { 2.6, 0.7 }, sledge = { 1.8, 1.15 }, drill = { 3.4, 0.6 }, torch = { 4, 0.3 }, smash = { 2.3, 1.2 },
}
local ragged = { brick = 1.15, plaster = 1.1, tile = 1.2, wood = 1.25, glass = 1.3, dirt = 0.6, rock = 1.1 }
local fits, widest = {}, {}
for kind, t in pairs(sizes) do
	fits[kind] = {}
	local most = 1
	for cat, v in pairs(t) do
		if MB.Kinds[kind][cat] >= 0.2 then
			local a = forms[kind][2] * (ragged[cat] or 1)
			if cat == "metal" then a = kind == "blast" and 1.4 or a * 0.5 end -- bangs tear metal open, everything else leaves clean edges
			local p = forms[kind][1]
			-- wood splits along the grain
			local along, across = 1, 1
			if cat == "wood" and kind ~= "torch" and kind ~= "drill" and kind ~= "laser" then along, across = kind == "breach" and 1.15 or 1.45, kind == "breach" and 1 or 0.85 end
			fits[kind][cat] = { w = v[1], d = v[2], p = p, q = p / (p - 1), a = math.min(a, 1.5), along = along, across = across }
			most = math.max(most, v[1] * along, v[2])
		end
	end
	widest[kind] = most
end
widest.snap, widest.drop = 1, 1 -- drop: no hole at all, a part that comes loose as it is
function MB.Fit(kind, cat) return fits[kind] and fits[kind][cat] end
-- No hole of this cut reaches farther than this.
function MB.CutReach(c) return math.max(c.r, c.depth) * widest[c.kind] * 1.7 + 4 end

--[[ Guns. r, d: size of a hole in units; ref: damage of one hit it is meant for; hp: share of a material's toughness it takes; pen: how well it goes through. ]]
MB.Guns = {
	bullet = { r = 3.4, d = 8, ref = 12, hp = 1, pen = 0.9 },
	rifle = { r = 3.8, d = 15, ref = 25, hp = 0.75, pen = 1.7 },
	heavy = { r = 5.6, d = 26, ref = 80, hp = 0.4, pen = 2.4 },
	shot = { r = 8, d = 6, ref = 8, hp = 0.9, pen = 0.35 },
}
local ammo = {
	{ "shot", "buck", "shot", "gauge", "slug", "12g" },
	{ "heavy", "sniper", "50", "338", "308", "762x54", "lapua", "magnum", "357", "gauss", "airboat", "deagle" },
	{ "rifle", "ar2", "rifle", "556", "5.56", "545", "5.45", "762", "7.62", "xbow", "helicopter", "combine" },
	{ "bullet", "pistol", "smg", "9mm", "9x19", "45", "alyx" },
}
local known = {}
function MB.GunClass(name, dmg, num)
	if (num or 1) >= 4 then return "shot" end
	if isnumber(name) then name = game.GetAmmoName(name) end
	name = tostring(name or ""):lower()
	local k = known[name]
	if k == nil then
		k = false
		for _, w in ipairs(ammo) do
			for i = 2, #w do if name:find(w[i], 1, true) then k = w[1] break end end
			if k then break end
		end
		known[name] = k
	end
	if k == "shot" and dmg > 40 then return "heavy" end -- a slug
	if not k or k == "bullet" then return dmg >= 70 and "heavy" or dmg >= 24 and not k and "rifle" or "bullet" end
	return k
end

-- Texture name -> category. Read top to bottom, first match wins.
local words = {
	{ "sky", "toolsskybox" },
	{ "glass", "glass", "window" },
	{ "dirt", "grass", "dirt", "sand", "mud", "gravel", "snow", "nature/blend", "ground", "forest", "soil", "leaves" },
	{ "rock", "rock", "cliff", "stone", "cave", "granite", "marble" },
	{ "brick", "brick", "cinder", "cobble" },
	{ "wood", "wood", "plank", "parquet", "plywood", "crate" },
	{ "metal", "metal", "steel", "iron", "rust", "vent", "grate", "duct", "combine", "alumin", "chrome", "copper", "girder" },
	{ "tile", "tile", "ceramic", "bathroom", "linoleum" },
	{ "plaster", "plaster", "drywall", "wallpaper", "ceiling", "carpet", "stucco", "office", "cardboard", "paint" },
	{ "concrete", "concrete", "cement", "asphalt", "road", "pavement", "sidewalk" },
}
local props = { metal = "metal", metalpanel = "metal", metalgrate = "metal", metalvent = "metal", solidmetal = "metal", chain = "metal", chainlink = "metal", metalvehicle = "metal",
	concrete = "concrete", concrete_block = "concrete", asphalt = "concrete", brick = "brick", rock = "rock", boulder = "rock", tile = "tile", ceiling_tile = "plaster", plaster = "plaster",
	wood = "wood", wood_plank = "wood", wood_panel = "wood", wood_solid = "wood", woodpanel = "wood", glass = "glass", glassbottle = "glass", window = "glass",
	dirt = "dirt", grass = "dirt", sand = "dirt", mud = "dirt", gravel = "dirt", snow = "dirt", carpet = "plaster", cardboard = "plaster", rubber = "plaster", plastic = "plaster" }



-- Only the server decides this, and tells clients, so everybody cuts exactly the same hole.
function MB.Categorise(tex)
	tex = tex:lower()
	if tex:find("toolsskybox", 1, true) then return "sky" end
	local seen = tex
	for _ = 1, 3 do -- follow "include"s of patched map materials
		local txt = file.Read("materials/" .. seen .. ".vmt", "GAME")
		if not txt then break end
		txt = txt:lower()
		local sp = txt:match("%$surfaceprop\"?%s+\"?([%w_]+)")
		if sp and props[sp] then return props[sp] end
		local inc = txt:match("\"?include\"?%s+\"?materials/([^\"%s]+)%.vmt")
		if not inc then break end
		seen = inc
	end
	local last = tex:match("[^/]+$") or tex
	if (last:find("concrete", 1, true) or last:find("cement", 1, true)) and not last:find("grass", 1, true) and not last:find("dirt", 1, true) then return "concrete" end -- "concrete_ground" is no earth
	for _, w in ipairs(words) do
		for i = 2, #w do if tex:find(w[i], 1, true) then return w[1] end end
	end
	return "concrete"
end

-- A little random generator that gives the same numbers everywhere for the same seed.
-- Same for the surface of a prop.
function MB.SurfaceCat(sp)
	sp = (sp or ""):lower()
	if props[sp] then return props[sp] end
	for _, w in ipairs(words) do for i = 2, #w do if sp:find(w[i], 1, true) then return w[1] end end end
	return sp:find("canister") and "metal" or sp:find("plastic") and "plaster" or "wood"
end

MB.Ease = MB.Ease or function() return 1 end -- see sh_clock

function MB.Random(seed)
	local s = seed % 2147483647
	if s <= 0 then s = s + 2147483646 end
	return function(a, b)
		s = s * 16807 % 2147483647
		local f = (s - 1) / 2147483646
		return a and a + (b - a) * f or f
	end
end
