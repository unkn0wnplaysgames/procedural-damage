--[[ When a frame takes long, data/mapbreaker_freeze_client.txt (and _server) says how much of it was this addon and which part,
     so that there is something to go by. ]]
-- Errors are written down as well: data/mapbreaker_errors_client.txt (and _server).
local seen, errors = {}, 0
hook.Add("OnLuaError", "mb_errors", function(what, realm, stack, addon)
	what = tostring(what)
	if seen[what] or errors >= 60 then return end
	seen[what], errors = true, errors + 1
	local out = { os.date("%d %b %H:%M:%S "), game.GetMap(), " [", tostring(addon or "?"), "] ", what, "\n" }
	for i, s in ipairs(istable(stack) and stack or {}) do
		if i > 8 then break end
		out[#out + 1] = "    " .. tostring(s.File) .. ":" .. tostring(s.Line) .. " " .. tostring(s.Function) .. "\n"
	end
	file[errors == 1 and "Write" or "Append"]("mapbreaker_errors_" .. (CLIENT and "client" or "server") .. ".txt", table.concat(out))
end)

--[[ How much there is to spare: 1 when the game runs smoothly, down to 0.35 when it struggles. What is only for show
     (rubble, how far it is drawn, how fast new holes get their looks) goes by this. ]]
local ease, lastAt = 1, nil
function MB.Ease() return ease end
if CLIENT then
	hook.Add("Think", "mb_ease", function()
		local t = SysTime()
		local gap = lastAt and math.min(t - lastAt, 0.15) or 0.01
		lastAt = t
		local want = math.Clamp((0.05 - gap) / 0.03, 0, 1) * 0.65 + 0.35 -- 50 fps and up: all of it; 20 and below: a third
		ease = ease + (want - ease) * math.min(gap * 1.5, 0.2)
	end)
end

local now, count = SysTime, collectgarbage
local spent, lines, last, mem = {}, 0, nil, 0
local WATCH = { "Think", "Tick", "PreRender", "RenderScene", "PreDrawOpaqueRenderables", "PostDrawOpaqueRenderables", "PreDrawTranslucentRenderables",
	"PostDrawTranslucentRenderables", "PostDrawSkyBox", "SetupPlayerVisibility", "Move" }

function MB.Took(what, t) spent[what] = (spent[what] or 0) + t end

--[[ Any addon that answers Think or Tick (a stray "return true" is enough) keeps it from all hooks that come after it. Nothing of ours would
     move any more, and nobody would know why. Hooks that aren't asked for a while are called from a timer instead. ]]
local helped, helping = {}, false
MB.Blocked = 0
local function help()
	local all, n = hook.GetTable(), 0
	for _, w in ipairs(helped) do
		w.missed = w.missed + 1
		if w.missed > 12 and all[w.event] and all[w.event][w.id] == w.f then
			n = n + 1
			helping = true
			ProtectedCall(w.f)
			helping = false
		end
	end
	if n > 0 and MB.Blocked == 0 then print("[Procedural Damage] another addon keeps " .. n .. " of our hooks from running; they are called in another way now") end
	MB.Blocked = n
end

local function watch()
	local all = hook.GetTable()
	for _, event in ipairs(WATCH) do
		local mine = {}
		for id, f in pairs(all[event] or {}) do
			if isstring(id) and id:sub(1, 3) == "mb_" and id ~= "mb_clock" and isfunction(f) then mine[id] = f end
		end
		for id, f in pairs(mine) do
			local name = id:sub(4)
			local w = { event = event, id = id, missed = 0 }
			if event == "Think" or event == "Tick" then helped[#helped + 1] = w end
			w.f = function(...)
				if not helping then w.missed = 0 end
				local t = now()
				local a, b, c = f(...)
				spent[name] = (spent[name] or 0) + now() - t
				return a, b, c
			end
			hook.Add(event, id, w.f)
		end
	end
end

local file_ = "mapbreaker_freeze_" .. (CLIENT and "client" or "server") .. ".txt"
local function look()
	local t = now()
	local gap = last and t - last or 0
	last = t
	if gap > 0.09 and gap < 5 and lines < 150 and MB.Cuts and #MB.Cuts > 0 and (SERVER or system.HasFocus()) then
		local list, sum = {}, 0
		for k, v in pairs(spent) do sum = sum + v if v > 0.002 then list[#list + 1] = { k, v } end end
		table.sort(list, function(a, b) return a[2] > b[2] end)
		for i, q in ipairs(list) do list[i] = i <= 6 and q[1] .. " " .. math.Round(q[2] * 1000) or nil end
		local m = count("count") / 1024
		lines = lines + 1
		file[lines == 1 and "Write" or "Append"](file_, string.format("%s %s  %d ms, of that this addon %d ms (%s)  memory %d MB (%+d)  holes %d  pieces %d  things %d\n",
			os.date("%H:%M:%S"), game.GetMap(), gap * 1000, sum * 1000, table.concat(list, ", "), m, m - mem, #MB.Cuts, #ents.FindByClass("mb_chunk"), ents.GetCount()))
	end
	mem = count("count") / 1024
	for k in pairs(spent) do spent[k] = nil end
end
local started
timer.Create("mb_clock", 1, 0, function()
	if started or not MB.World then return end
	started = true
	timer.Remove("mb_clock")
	watch()
	timer.Create("mb_help", 0, 0, help)
	hook.Add(CLIENT and "Think" or "Tick", "mb_clock", look)
end)
