--[[ The optional DLL (garrysmod/lua/bin/gmsv_mapbreaker_win64.dll and gmcl_mapbreaker_win64.dll).
     With it the map in the engine's memory is cut for real: walls stop being solid and stop being drawn. Without it, or
     when anything about the game or the map isn't exactly as expected, everything works the way it did before.
     It only works in games this computer hosts itself. ]]
MB.cvDll = CreateConVar("mb_dll", "1", bit.bor(FCVAR_ARCHIVE, FCVAR_REPLICATED), "Use the Procedural Damage DLL if it is installed (takes effect on the next map)", 0, 1)

-- Says in the console and in data/mapbreaker_dll_*.txt how the DLL is doing, so that there is something to look at afterwards.
local noted = 0
function MB.Note(what)
	print("[Procedural Damage] DLL, " .. what)
	noted = noted + 1
	if noted > 50 then return end
	local name = "mapbreaker_dll_" .. (SERVER and "server" or "client") .. ".txt"
	local line = os.date("%d %b %H:%M:%S ") .. game.GetMap() .. " " .. (jit and jit.arch or "?") .. " " .. what .. "\n"
	if noted == 1 then file.Write(name, line) else file.Append(name, line) end
end

local N
MB.DllWhy = "not looked for yet"
function MB.NativeModule()
	if N ~= nil then return N end
	N = false
	if not MB.cvDll:GetBool() then MB.DllWhy = "switched off (mb_dll 0)" return N end
	if not util.IsBinaryModuleInstalled or not util.IsBinaryModuleInstalled("mapbreaker") then MB.DllWhy = "not installed" return N end
	local ok, err = pcall(require, "mapbreaker")
	if not ok then MB.DllWhy = "didn't load: " .. tostring(err) return N end
	if not istable(mapbreaker_native) or mapbreaker_native.Version ~= 1 then MB.DllWhy = "wrong version" return N end
	N = mapbreaker_native
	return N
end

if CLIENT then
	-- Is this the computer the game runs on?
	function MB.Hosting()
		if game.SinglePlayer() then return true end
		local me = LocalPlayer()
		return IsValid(me) and me.IsListenServerHost and me:IsListenServerHost() or false
	end
	function MB.RealHit() return GetGlobalBool("mb_real", false) and MB.Hosting() end
	return
end

---- Server: what is solid ----

local real = false
function MB.RealHit() return real end

local function off(why)
	if real then
		MB.NativeModule().Reset()
		MB.NativeModule().Close()
		MB.Note("collision: back to the old way: " .. tostring(why))
	end
	real, MB.DllWhy = false, tostring(why)
	SetGlobalBool("mb_real", false)
end

function MB.NativeStart(W)
	real = false
	SetGlobalBool("mb_real", false)
	local n = W.nums
	local M = MB.NativeModule()
	if M and n then
		local ok, why = M.Open(n.planes, n.leafbrushes, n.brushes, n.leafs, n.nodes)
		if ok then real, MB.DllWhy = true, "working" SetGlobalBool("mb_real", true)
		else MB.DllWhy = why end
	end
	MB.Note("collision: " .. MB.DllWhy)
end

-- Hands the changed solids to the engine. All or nothing: if one doesn't fit, everything goes back to the old way.
function MB.NativeSet(changed)
	if not real then return end
	local W, M = MB.World, MB.NativeModule()
	for b in pairs(changed) do
		if b.pieces and b.sent ~= b.pieces and not b.disp then
			local id = b.id
			if id < 0 then -- ground we added
				if not b.nid then W.nextId = (W.nextId or W.nums.brushes) + 1 b.nid = W.nextId end
				id = b.nid
			end
			local list = {}
			for i, p in ipairs(b.pieces) do
				local t, n = {}, 0
				for k = 1, #p do
					local f = p[k]
					t[n + 1], t[n + 2], t[n + 3], t[n + 4] = f[1], f[2], f[3], f[4]
					n = n + 4
				end
				list[i] = t
			end
			local ok, why = M.Set(id, list, b.contents or 1)
			if not ok then off(why) return end
			b.sent = b.pieces
		end
	end
end

function MB.NativeReset()
	if not real then return end
	MB.NativeModule().Reset()
	MB.World.nextId = nil
	for _, b in ipairs(MB.World.brushes) do b.sent = nil end
end

hook.Add("ShutDown", "mb_native", function() if N then N.Close() end real = false end)

concommand.Add("mb_dll_status", function(ply)
	if IsValid(ply) and not ply:IsAdmin() then return end
	print("[Procedural Damage] DLL, collision: " .. MB.DllWhy)
	if real then print(("  %d pieces standing in, %d of 65535 list places used, %d sides"):format(MB.NativeModule().Stats())) end
end)
