hook.Add("AddToolMenuCategories", "mb_menu", function() spawnmenu.AddToolCategory("Utilities", "Procedural Damage", "Procedural Damage") end)
hook.Add("PopulateToolMenu", "mb_menu", function()
	spawnmenu.AddToolMenuOption("Utilities", "Procedural Damage", "mb_server", "Server", "", "", function(p)
		-- On somebody else's server the game won't let a menu change its settings, so there the server is asked to do it.
		local far = not MB.Hosting()
		local shown = {}
		local function set(name, v) if far then RunConsoleCommand("mb_set", name, tostring(v)) else RunConsoleCommand(name, tostring(v)) end end
		local function box(label, name)
			local c = p:CheckBox(label, not far and name or nil)
			if not far then return end
			c:SetChecked(GetConVar(name):GetBool())
			function c:OnChange(on) set(name, on and 1 or 0) end
			shown[name] = c
		end
		local function slider(label, name, lo, hi, places)
			local c = p:NumSlider(label, not far and name or nil, lo, hi, places)
			if not far then return end
			c:SetValue(GetConVar(name):GetFloat())
			function c:OnValueChanged(v) timer.Create("mb_set_" .. name, 0.3, 1, function() set(name, math.Round(v, places)) end) end
		end
		local function button(label, want)
			local c = p:Button(label)
			function c:DoClick()
				for name, v in pairs(want) do
					set(name, v)
					if IsValid(shown[name]) then shown[name]:SetChecked(v == 1) end
				end
				surface.PlaySound("buttons/button14.wav")
			end
		end
		p:Help("Only admins can change these.")
		box("Map destruction", "mb_enabled")

		p:Help("What can break things:")
		button("Only explosions", { mb_enabled = 1, mb_explosions = 1, mb_bullets = 0, mb_impacts = 0, mb_tools = 0 })
		button("Everything", { mb_enabled = 1, mb_explosions = 1, mb_bullets = 1, mb_impacts = 1, mb_tools = 1 })
		box("Explosions (all addons)", "mb_explosions")
		box("Bullets", "mb_bullets")
		box("Fast, heavy props and vehicles", "mb_impacts")
		box("Hand tools and melee weapons", "mb_tools")
		box("Bullets go through thin walls", "mb_penetration")

		p:Help("Fire:")
		box("Fire burns buildings down", "mb_fire")
		box("Explosions start fires", "mb_fire_blasts")
		slider("How fast it spreads", "mb_fire_speed", 0.25, 4, 2)
		slider("Most places burning at once", "mb_maxfires", 5, 150, 0)
		p:Button("Put out all fires", "mb_fire_out")

		p:Help("How much breaks:")
		slider("Hole size", "mb_power", 0.25, 3, 2)
		slider("Hole depth", "mb_depth", 0.5, 3, 2)
		slider("Walls behind the first", "mb_walls", 0, 8, 0)
		box("Props get holes too", "mb_props")
		box("Cut-off pieces of map fall and become props", "mb_collapse")
		box("Weakened structures crack and give way", "mb_stress")
		slider("Most cut-off pieces", "mb_maxchunks", 0, 300, 0)
		slider("Most holes", "mb_maxcuts", 50, 6000, 0)

		p:Help("Other:")
		box("Flashlights shine through holes", "mb_flashlight")
		box("Tools and explosives hurt NPCs, ragdolls and turrets", "mb_hurt_npcs")
		if not far then p:CheckBox("Use the DLL if installed (from the next map on)", "mb_dll") end
		p:Button("Repair the whole map", "mb_repair_all")
		p:Button("Not working? Print a report to the console", "mb_status")
	end)
	spawnmenu.AddToolMenuOption("Utilities", "Procedural Damage", "mb_client", "Graphics", "", "", function(p)
		p:NumSlider("Light detail in holes", "mb_quality", 1, 3, 0)
		p:CheckBox("Bars, pipes and cables inside walls", "mb_inside")
		p:CheckBox("Cracks and flakes around holes", "mb_cracks")
		p:CheckBox("Light falls through holes", "mb_spill")
		p:CheckBox("Worms, bugs and roots in dug up earth", "mb_bugs")
		p:CheckBox("Realistic water behind holes", "mb_water")
		p:CheckBox("Smoke above fires", "mb_fire_smoke")
		p:CheckBox("Reflections behind holes", "mb_shine")
		p:Help("With the Procedural Damage DLL installed:")
		p:CheckBox("Really cut walls out of the picture", "mb_dll_walls")
		p:CheckBox("Draw rooms the map thinks are hidden", "mb_dll_rooms")
		p:CheckBox("Let light fall through holes", "mb_dll_light")
		p:NumSlider("Pieces of rubble", "mb_rubble", 0, 600, 0)
	end)
end)
language.Add("mb_ent_molotov", "Molotov")
language.Add("mb_dynamite", "Dynamite")
language.Add("mb_c4", "C4")
language.Add("mb_breach", "Breaching Charge")
language.Add("mb_barrel", "Blast Barrel")
