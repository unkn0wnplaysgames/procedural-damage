-- Keeps everybody's map in the same state, whenever they join.
util.AddNetworkString("mb_sync")
util.AddNetworkString("mb_ready")

local function pack()
	local W = MB.World
	local cats = {}
	for i, c in pairs(W.cats) do cats[#cats + 1] = i .. "=" .. c end
	local rows = {}
	for i, c in ipairs(MB.Cuts) do
		rows[i] = table.concat({ c.x, c.y, c.z, c.dx, c.dy, c.dz, c.r, c.depth, c.seed, MB.KindID[c.kind], c.list and table.concat(c.list, ",") }, " ")
	end
	return util.Compress(table.concat(cats, ",") .. "\n" .. table.concat(rows, "\n"))
end

local id = 0
function MB.SendAll(ply)
	if not MB.World or not MB.Ready then return end
	MB.FinishCut()
	local data = pack()
	id = (id + 1) % 65536
	local n = math.ceil(#data / 60000)
	for i = 1, n do
		local s = data:sub((i - 1) * 60000 + 1, i * 60000)
		net.Start("mb_sync")
		net.WriteUInt(id, 16) net.WriteUInt(i, 8) net.WriteUInt(n, 8)
		net.WriteUInt(#s, 16) net.WriteData(s, #s)
		if ply then net.Send(ply) else net.Broadcast() end
	end
end

local waiting = {}
net.Receive("mb_ready", function(_, ply)
	if (ply.mbAsked or 0) > CurTime() then return end
	ply.mbAsked = CurTime() + 2
	MB.TellLamps(ply)
	if MB.Ready then MB.SendAll(ply) MB.SendProps(ply) MB.SendPanes(ply) else waiting[ply] = true end
end)
hook.Add("MapBreakerReady", "mb_net", function()
	for p in pairs(waiting) do if IsValid(p) then MB.SendAll(p) end end
	waiting = {}
end)

---- Lights of the map that can be switched or dimmed ----

util.AddNetworkString("mb_lamps")
local lamps, told = {}, {} -- style -> brightness
local function tell(ply)
	local n = math.min(table.Count(lamps), 63)
	net.Start("mb_lamps")
	net.WriteUInt(n, 6)
	for st, k in pairs(lamps) do
		if n == 0 then break end
		n = n - 1
		net.WriteUInt(st, 6) net.WriteFloat(k)
	end
	if ply then net.Send(ply) else net.Broadcast() end
end
MB.TellLamps = tell

-- Weather and day/night addons dim the map with this. "a" is dark, "m" is normal; flickering ones count as their average.
MB.LightStyle = MB.LightStyle or engine.LightStyle
function engine.LightStyle(st, pattern, ...)
	if isnumber(st) and st >= 0 and st < 64 and isstring(pattern) and #pattern > 0 then
		local sum = 0
		for i = 1, #pattern do sum = sum + pattern:byte(i) - 97 end
		lamps[st] = math.Clamp(sum / #pattern / 12, 0, 2.1)
	end
	return MB.LightStyle(st, pattern, ...)
end
timer.Create("mb_lamps", 1, 0, function()
	for _, e in ipairs(ents.FindByClass("light*")) do
		local st = tonumber(e:GetInternalVariable("style") or e:GetInternalVariable("m_iStyle") or e:GetKeyValues().style)
		if st and st >= 32 and st < 64 then lamps[st] = e:HasSpawnFlags(1) and 0 or 1 end -- the engine keeps this flag up to date
	end
	if (MB.lampsAt or 0) > CurTime() then return end
	for st, k in pairs(lamps) do
		if math.abs((told[st] or 1) - k) > 0.06 then
			told = table.Copy(lamps)
			MB.lampsAt = CurTime() + 4 -- slow sunsets come in steps
			tell()
			return
		end
	end
end)
