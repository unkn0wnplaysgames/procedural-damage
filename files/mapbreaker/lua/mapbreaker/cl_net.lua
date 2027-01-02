-- Follows the server's holes, in order.
local jobs = {}

function MB.ReadCut()
	local c = {}
	c.x, c.y, c.z = net.ReadFloat(), net.ReadFloat(), net.ReadFloat()
	c.dx, c.dy, c.dz = net.ReadFloat(), net.ReadFloat(), net.ReadFloat()
	c.r, c.depth = net.ReadFloat(), net.ReadFloat()
	c.seed, c.kind = net.ReadUInt(31), MB.KindNames[net.ReadUInt(5)]
	if c.kind == "drop" then
		c.list = {}
		for i = 1, net.ReadUInt(11) * 4 do c.list[i] = net.ReadFloat() end
	end
	return c
end

local parts, partId = {}, -1
net.Receive("mb_sync", function()
	local id, i, n = net.ReadUInt(16), net.ReadUInt(8), net.ReadUInt(8)
	if id ~= partId then parts, partId = {}, id end
	parts[i] = net.ReadData(net.ReadUInt(16))
	if #parts < n then return end
	local s = util.Decompress(table.concat(parts)) or ""
	parts, partId = {}, -1
	local rows = string.Explode("\n", s)
	local cats, cuts = {}, {}
	for a, b in rows[1]:gmatch("(%d+)=(%a+)") do cats[tonumber(a)] = b end
	for r = 2, #rows do
		local v = string.Explode(" ", rows[r])
		local list = v[11] and {}
		if list then for i, x in ipairs(string.Explode(",", v[11])) do list[i] = tonumber(x) end end
		if #v >= 10 then
			for k = 1, 10 do v[k] = tonumber(v[k]) end
			cuts[#cuts + 1] = { x = v[1], y = v[2], z = v[3], dx = v[4], dy = v[5], dz = v[6], r = v[7], depth = v[8], seed = v[9], kind = MB.KindNames[v[10]], list = list }
		end
	end
	jobs = { { sync = true, cats = cats, cuts = cuts, at = 0 } } -- anything older is part of this already
end)

net.Receive("mb_cut", function()
	local n = net.ReadUInt(14)
	jobs[#jobs + 1] = { n = n, cut = MB.ReadCut() }
end)

local changedAll
local free, batch = 0, nil
hook.Add("Think", "mb_net", function()
	local W = MB.World
	if not W then return end
	if MB.Building() then
		MB.BuildStep((#jobs > 8 and 0.0075 or #jobs > 4 and 0.0045 or 0.003) * math.max(MB.Ease(), 0.6))
		if MB.Building() then return end
	end
	local sync = jobs[1] and jobs[1].sync
	if sync and MB.Cutting() then MB.DropCut() batch = nil end
	if #jobs == 0 and not MB.Cutting() then return end
	local t = SysTime()
	if t < free and not sync and not MB.Cutting() then return end
	batch = batch or { all = {}, cuts = {}, at = t }
	local all, cuts = batch.all, batch.cuts
	while (MB.Cutting() or #jobs > 0) and SysTime() - t < (#jobs > 6 and 0.009 or 0.006) * math.max(MB.Ease(), 0.6) do
		if MB.Cutting() then
			if not MB.CutStep(0.005) then return end
			continue
		end
		local j = jobs[1]
		if j.sync and #cuts > 0 then break end
		if j.sync then
			if j.at == 0 then
				W.cats = j.cats
				if #MB.Cuts > 0 then MB.Reset() MB.RemeshAll() MB.ClearGibs() MB.ClearBugs() end
				MB.ClearSpill()
				MB.ClearCracks()
				MB.ClearStressMarks()
				MB.Ready = true
				changedAll = {}
			end
			j.at = j.at + 1
			local c = j.cuts[j.at]
			if c then
				local _, changed = MB.ApplyCut(c)
				for b in pairs(changed or {}) do changedAll[b] = true end
			else
				MB.Remesh(changedAll)
				MB.Lamp.Changed(changedAll)
				MB.Leaks, MB.Rods = {}, {} -- old damage has run dry
				for _, q in ipairs(MB.Cuts) do MB.Spill(q) end
				for i = math.max(#MB.Cuts - 150, 1), #MB.Cuts do MB.Crack(MB.Cuts[i], changedAll) end
				changedAll = nil
				table.remove(jobs, 1)
			end
		elseif not W.cats then return
		else
			table.remove(jobs, 1)
			if j.n == #MB.Cuts + 1 then
				MB.CutStart(j.cut, function(broken, changed, lo, hi)
				if changed and next(changed) then
					for b in pairs(changed) do all[b] = true end
					cuts[#cuts + 1] = j.cut
					MB.CutEffects(j.cut, broken)
					MB.WakeGibs(lo, hi)
					MB.WakeWater(lo, hi)
				end
				end)
			elseif j.n > #MB.Cuts + 1 and (MB.askAt or 0) < RealTime() then -- missed something: get the lot again
				MB.askAt = RealTime() + 3
				net.Start("mb_ready") net.SendToServer()
			end
		end
	end
	if MB.Cutting() then return end
	-- what the holes look like takes far longer than making them: first all that are waiting, or we'd fall ever further behind the server
	if jobs[1] and not jobs[1].sync and #cuts > 0 and #cuts < 40 and SysTime() - batch.at < 1 then return end
	batch = nil
	free = SysTime() + math.min((SysTime() - t) * 1.5, 0.2)
	if #cuts > 0 then
		MB.RemeshSoon(all, function()
			MB.AfterBuild(cuts)
			MB.Lamp.Changed(all)
			for _, c in ipairs(cuts) do
				MB.Spill(c, all)
				MB.Crack(c, all)
				MB.RedoStress(c, all)
				if c.earth then MB.Bugs(c) end
			end
		end)
	end
end)
