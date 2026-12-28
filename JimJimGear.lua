--JimJimGear

-- to do:
-- implement classic direct % crit and direct % hit
-- Needing on meteor shard as a mage
--	In general, needing on one-handers that are near-worthless.  The plan is to only roll if it passes a minimum threshold.  That threshold should be 3x the highest weight among the 5 main stats.
-- Don't roll on loot I already have in my bag
-- Greeded in something within 5 levels that was an upgrade.  Specifically, Gauntlets of Divinity versus equipped Algae Fists.

-- accomodate for "no item link received"
-- fix guild repairs
-- other non-gear it should let you roll
-- add rolling on offset
-- factor in racial weapon bonuses
-- eye of arachnida slot nil error

---@type JimJimGearAddon
local _, T = ...

---Current TOC version
---you should know how this versions works to compare.
---Example WoW Version to TOC Version:
--- - v1.2.0 -> 10200
--- - v3.4.3 -> 30403
--- - v9.7.2 -> 90702
--- - v10.0.1 -> 100001
---
---Start numbers for every expansion:
--- - Vanilla: 10000
--- - TBC: 20000
--- - WotLK: 30000
--- - Cata: 40000
--- - MoP: 50000
--- - WoD: 60000
--- - Legion: 70000
--- - BfA: 80000
--- - SL: 90000
--- - DF: 100000
--- - TWW: 110000
--- - Midnight: 120000
local TOC_VERSION_CURRENT = select(4, GetBuildInfo())
local TOC_VERSION_TBC = 20000
local TOC_VERSION_WOTLK = 30000
local TOC_VERSION_CATA = 40000
local TOC_VERSION_MOP = 50000
local TOC_VERSION_WOD = 60000
local TOC_VERSION_LEGION = 70000
local TOC_VERSION_BFA = 80000
local TOC_VERSION_SL = 90000
local TOC_VERSION_DF = 100000
local TOC_VERSION_TWW = 110000
local TOC_VERSION_MIDNIGHT = 120000

---WoW Forever runs the modern (Mainline) UI engine and API but reports a 1.x interface number (16001),
---so TOC_VERSION_CURRENT alone must not be used to decide which API family is present.
---The TOC range is a fallback in case the project constant is renamed before launch.
local IS_WOW_FOREVER = (WOW_PROJECT_CAMELOT ~= nil and WOW_PROJECT_ID == WOW_PROJECT_CAMELOT)
	or (type(TOC_VERSION_CURRENT) == "number" and TOC_VERSION_CURRENT >= 16000 and TOC_VERSION_CURRENT < TOC_VERSION_TBC)

local _ --prevent taint when using throwaway variable
local next = next -- bind next locally for speed
--local lastlink
JimJimGearActionQueue = {}
local queueQueueRebuild
local weapons
local tUpdate = 0
local shouldPrintHelp = false
local maxPlayerLevel = (GetMaxPlayerLevel and GetMaxPlayerLevel())
	or (GetMaxLevelForExpansionLevel and GetExpansionLevel and GetMaxLevelForExpansionLevel(GetExpansionLevel()))
	or 60
local L = T.Localization
local ContainerIDToInventoryID = ContainerIDToInventoryID or (C_Container and C_Container.ContainerIDToInventoryID)
local GetContainerNumFreeSlots = GetContainerNumFreeSlots or (C_Container and C_Container.GetContainerNumFreeSlots)
local GetContainerNumSlots = GetContainerNumSlots or (C_Container and C_Container.GetContainerNumSlots)
local GetDetailedItemLevelInfo = (C_Item and C_Item.GetDetailedItemLevelInfo) or GetDetailedItemLevelInfo
local GetItemCount = (C_Item and function(info, includeBank, includeUses, includeReagentBank, includeAccountBank)
	if info then
		return C_Item.GetItemCount(info, includeBank or false, includeUses or false, includeReagentBank or true, includeAccountBank or true)
	end
end) or GetItemCount
local GetItemInfo = GetItemInfo or (C_Item and C_Item.GetItemInfo)
local GetItemInfoInstant = GetItemInfoInstant or (C_Item and C_Item.GetItemInfoInstant)
local GetItemInventorySlotInfo = GetItemInventorySlotInfo or (C_Item and C_Item.GetItemInventorySlotInfo)
local GetItemSpell = GetItemSpell or (C_Item and C_Item.GetItemSpell)
local GetMouseFocus = GetMouseFocus or (GetMouseFoci and (function()
	local frames = GetMouseFoci()
	return frames and frames[1];
end))
local GetNumTalentTabs = GetNumTalentTabs or GetNumSpecializations
local GetSpecialization = GetSpecialization or (C_SpecializationInfo and C_SpecializationInfo.GetSpecialization)
local GetSpecializationInfo = GetSpecializationInfo or (C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfo)
local InterfaceOptions_AddCategory = InterfaceOptions_AddCategory or function(frame, addOn, position)
	frame.OnCommit = frame.okay
	frame.OnDefault = frame.default
	frame.OnRefresh = frame.refresh

	if frame.parent then
		local category = Settings.GetCategory(frame.parent)
		local subcategory, layout = Settings.RegisterCanvasLayoutSubcategory(category, frame, frame.name)
		return subcategory, category
	else
		local category, layout = Settings.RegisterCanvasLayoutCategory(frame, frame.name, frame.name)
		Settings.RegisterAddOnCategory(category)
		return category
	end
end
local InterfaceOptionsFrame_OpenToCategory = InterfaceOptionsFrame_OpenToCategory or Settings.OpenToCategory
local IsPlayerSpell = C_SpellBook and C_SpellBook.IsSpellKnown or IsPlayerSpell
local PickupContainerItem = PickupContainerItem or (C_Container and C_Container.PickupContainerItem)
local UseContainerItem = UseContainerItem or (C_Container and C_Container.UseContainerItem)
ITEM_UNIQUE_EQUIPPABLE_SANITIZED_PATTERN = select(1,string.gsub(ITEM_UNIQUE_EQUIPPABLE,"%-","%%-"))
JimJimGearWouldRoll = "nil"
JimJimGearSomeItemDataIsMissing = nil
JimJimGearFirstEquippableBagSlot = ContainerIDToInventoryID(1) or 20
JimJimGearLastEquippableBagSlot = ContainerIDToInventoryID(NUM_BAG_SLOTS) or 23
JimJimGearEquippableBagSlots = {}
--initialize equippable bag slots table
for i = BACKPACK_CONTAINER+1, NUM_BAG_SLOTS do
	table.insert(JimJimGearEquippableBagSlots, JimJimGearFirstEquippableBagSlot+i-1)
end

--initialize gear slot names table
JimJimGearSlotNames = {}
--PaperDollItemsFrame may not exist yet when this file loads (e.g. on WoW Forever)
for _,v in pairs(PaperDollItemsFrame and {PaperDollItemsFrame:GetChildren()} or {}) do
	if v.GetID and v.GetName then
		local slotID = v:GetID()
		if slotID >= INVSLOT_FIRST_EQUIPPED and slotID <= INVSLOT_LAST_EQUIPPED then
			JimJimGearSlotNames[slotID] = _G[strupper(strsub(v:GetName(), 10))]
		end
	end
end

function JimJimGearSerializeTable(val, name, skipnewlines, depth)
	skipnewlines = skipnewlines or false
	depth = depth or 0

	local tmp = string.rep(" ", depth)

	if name then tmp = tmp .. name .. " = " end

	if type(val) == "table" then
		tmp = tmp .. "{" .. (not skipnewlines and "\n" or "")

		for k, v in pairs(val) do
			tmp =  tmp .. JimJimGearSerializeTable(v, k, skipnewlines, depth + 1) .. "," .. (not skipnewlines and "\n" or "")
		end

		tmp = tmp .. string.rep(" ", depth) .. "}"
	elseif type(val) == "number" then
		tmp = tmp .. tostring(val)
	elseif type(val) == "string" then
		tmp = tmp .. string.format("%q", val)
	elseif type(val) == "boolean" then
		tmp = tmp .. (val and "true" or "false")
	else
		tmp = tmp .. "\"[inserializeable datatype:" .. type(val) .. "]\""
	end

	return tmp
end

function JimJimGearStringHash(text)
	local counter = 1
	local len = string.len(text)
	for i = 1, len, 3 do
		counter = math.fmod(counter*8161, 4294967279) +  -- 2^32 - 17: Prime!
		(string.byte(text,i)*16776193) +
		((string.byte(text,i+1) or (len-i+256))*8372226) +
		((string.byte(text,i+2) or (len-i+256))*3932164)
	end
	return math.fmod(counter, 4294967291) -- 2^32 - 5: Prime (and different from the prime in the loop)
end

--names of verbosity levels
local verbosityNames = {
	[0] = "errors",
	"info",
	"details",
	"debug",
}
-- set default value if key unknown
setmetatable(verbosityNames, {__index = function () return "funky" end})

function JimJimGearGetAllowedVerbosityName(allowedverbosity)
	return verbosityNames[allowedverbosity]
end

--printing function to check allowed verbosity level
function JimJimGearPrint(text, verbosity)
	if verbosity == nil then verbosity = 0 end
	if (JimJimGearDB.AllowedVerbosity == nil) or (verbosity <= JimJimGearDB.AllowedVerbosity) then
		print(text)
	end
end

--initialize table for storing saved variables
if (not JimJimGearDB) then JimJimGearDB = {} end

--initialize item info cache for quicker repeat lookups
-- JimJimGearItemInfoCache = {}

--fill class lists for lookups later
local playerIsFemale = (C_PlayerInfo.GetSex(PlayerLocation:CreateFromUnit("player")) == 1)
if _G.FillLocalizedClassList then
	JimJimGearClassList = {}
	FillLocalizedClassList(JimJimGearClassList, playerIsFemale)
else
	JimJimGearClassList = LocalizedClassList(playerIsFemale)
end
if not JimJimGearClassList["DEATHKNIGHT"] then JimJimGearClassList["DEATHKNIGHT"] = "Death Knight" end
if not JimJimGearClassList["DEMONHUNTER"] then JimJimGearClassList["DEMONHUNTER"] = "Demon Hunter" end
if not JimJimGearClassList["EVOKER"] then JimJimGearClassList["EVOKER"] = "Evoker" end
if not JimJimGearClassList["MONK"] then JimJimGearClassList["MONK"] = "Monk" end
JimJimGearReverseClassList = {}
for k, v in pairs(JimJimGearClassList) do
	JimJimGearReverseClassList[v] = k
end

JimJimGearClassIDList = {
	[1] = {
		fileName="WARRIOR",
		localizedName=JimJimGearClassList["WARRIOR"]
	},
	[2] = {
		fileName="PALADIN",
		localizedName=JimJimGearClassList["PALADIN"]
	},
	[3] = {
		fileName="HUNTER",
		localizedName=JimJimGearClassList["HUNTER"]
	},
	[4] = {
		fileName="ROGUE",
		localizedName=JimJimGearClassList["ROGUE"]
	},
	[5] = {
		fileName="PRIEST",
		localizedName=JimJimGearClassList["PRIEST"]
	},
	[6] = {
		fileName="DEATHKNIGHT",
		localizedName=JimJimGearClassList["DEATHKNIGHT"]
	},
	[7] = {
		fileName="SHAMAN",
		localizedName=JimJimGearClassList["SHAMAN"]
	},
	[8] = {
		fileName="MAGE",
		localizedName=JimJimGearClassList["MAGE"]
	},
	[9] = {
		fileName="WARLOCK",
		localizedName=JimJimGearClassList["WARLOCK"]
	},
	[10] = {
		fileName="MONK",
		localizedName=JimJimGearClassList["MONK"]
	},
	[11] = {
		fileName="DRUID",
		localizedName=JimJimGearClassList["DRUID"]
	},
	[12] = {
		fileName="DEMONHUNTER",
		localizedName=JimJimGearClassList["DEMONHUNTER"]
	},
	[13] = {
		fileName="EVOKER",
		localizedName=JimJimGearClassList["EVOKER"]
	}
}
JimJimGearReverseClassIDList = {}
for k, v in pairs(JimJimGearClassIDList) do
	JimJimGearReverseClassIDList[v.fileName] = {}
	JimJimGearReverseClassIDList[v.fileName].id = k
	JimJimGearReverseClassIDList[v.fileName].localizedName = v.localizedName
end

--initialize missing saved variables with default values; call only after PLAYER_ENTERING_WORLD
function JimJimGearInitializeDB(defaults, reset)
	if JimJimGearDB == nil or reset ~= nil then JimJimGearDB = {} end
	for k,v in pairs(defaults) do
		if _G["JimJimGearDB"][k] == nil then
			_G["JimJimGearDB"][k] = v
		end
	end
end

local JimJimGearForeverSpecOrder = {
	["DRUID"]   = { "Balance", "Feral Combat", "Restoration" },
	["HUNTER"]  = { "Beast Mastery", "Marksmanship", "Survival" },
	["MAGE"]    = { "Arcane", "Fire", "Frost" },
	["PALADIN"] = { "Holy", "Protection", "Retribution" },
	["PRIEST"]  = { "Discipline", "Holy", "Shadow" },
	["ROGUE"]   = { "Assassination", "Combat", "Subtlety" },
	["SHAMAN"]  = { "Elemental", "Enhancement", "Restoration" },
	["WARLOCK"] = { "Affliction", "Demonology", "Destruction" },
	["WARRIOR"] = { "Arms", "Fury", "Protection" },
}

local function JimJimGearMatchForeverSpecIndex(class, rawName)
	local specs = JimJimGearForeverSpecOrder[class]
	if (not specs) or (not rawName) then return nil end
	local lower = string.lower(rawName)
	for i = 1, #specs do
		if string.lower(specs[i]) == lower then
			return i
		end
	end
	if class == "DRUID" and lower == "feral" then
		return 2
	end
	return nil
end

function JimJimGearGetForeverTalentTreePoints()
	local class = UnitClassBase("player")
	local specs = JimJimGearForeverSpecOrder[class]
	if not specs then return nil, nil end

	-- 1) Classic GetTalentTabInfo (if exposed and returning 3 trees)
	if _G.GetNumTalentTabs and _G.GetTalentTabInfo then
		local numTabs = _G.GetNumTalentTabs()
		if numTabs and numTabs >= 3 then
			local pts = { 0, 0, 0 }
			local valid = false
			for i = 1, 3 do
				local a1, a2, a3, _, a5 = _G.GetTalentTabInfo(i)
				if type(a5) == "number" then
					local idx = JimJimGearMatchForeverSpecIndex(class, a2) or i
					pts[idx] = a5
					valid = true
				elseif type(a3) == "number" then
					local idx = JimJimGearMatchForeverSpecIndex(class, a1) or i
					pts[idx] = a3
					valid = true
				end
			end
			if valid then
				return pts, specs
			end
		end
	end

	-- 2) Modern C_Traits / C_ClassTalents API (WoW Forever runs on the Mainline UI engine)
	if C_Traits and C_Traits.GetConfigInfo and C_Traits.GetTreeNodes and C_Traits.GetNodeInfo then
		local configID = C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_ClassTalents.GetActiveConfigID()
		if (not configID) and C_Traits.GetConfigsByType and Enum and Enum.TraitConfigType and Enum.TraitConfigType.Combat then
			local configs = C_Traits.GetConfigsByType(Enum.TraitConfigType.Combat)
			configID = configs and configs[1]
		end
		if configID then
			local configInfo = C_Traits.GetConfigInfo(configID)
			local treeIDs = configInfo and configInfo.treeIDs
			if treeIDs and #treeIDs >= 3 then
				-- 2A) Each of the 3 talent trees has its own treeID
				local pts = { 0, 0, 0 }
				for idx = 1, 3 do
					local treeID = treeIDs[idx]
					local targetIdx = idx
					if C_Traits.GetTreeInfo then
						local treeInfo = C_Traits.GetTreeInfo(configID, treeID)
						local matched = treeInfo and JimJimGearMatchForeverSpecIndex(class, treeInfo.name)
						if matched then targetIdx = matched end
					end
					local treeNodes = C_Traits.GetTreeNodes(treeID)
					if treeNodes then
						local sum = 0
						for _, nodeID in ipairs(treeNodes) do
							local nodeInfo = C_Traits.GetNodeInfo(configID, nodeID)
							if nodeInfo then
								sum = sum + (nodeInfo.ranksPurchased or nodeInfo.currentRank or nodeInfo.activeRank or 0)
							end
						end
						pts[targetIdx] = sum
					end
				end
				return pts, specs
			elseif treeIDs and #treeIDs >= 1 then
				-- 2B) All 3 talent trees share one (or two) treeID(s), separated either by subTreeID or horizontal posX
				local nodes = {}
				local subTreePoints = {}
				local subTreeMinX = {}
				local subTreeOrder = {}
				local subTreeSeen = {}
				for _, treeID in ipairs(treeIDs) do
					local treeNodes = C_Traits.GetTreeNodes(treeID)
					if treeNodes then
						for _, nodeID in ipairs(treeNodes) do
							local nodeInfo = C_Traits.GetNodeInfo(configID, nodeID)
							if nodeInfo then
								local ranks = nodeInfo.ranksPurchased or nodeInfo.currentRank or nodeInfo.activeRank or 0
								if nodeInfo.subTreeID and nodeInfo.subTreeID ~= 0 then
									local st = nodeInfo.subTreeID
									if not subTreeSeen[st] then
										subTreeSeen[st] = true
										table.insert(subTreeOrder, st)
									end
									subTreePoints[st] = (subTreePoints[st] or 0) + ranks
									if nodeInfo.posX and ((not subTreeMinX[st]) or nodeInfo.posX < subTreeMinX[st]) then
										subTreeMinX[st] = nodeInfo.posX
									end
								end
								if nodeInfo.posX then
									table.insert(nodes, { posX = nodeInfo.posX, ranks = ranks })
								end
							end
						end
					end
				end

				-- 2B-i) Prefer subTreeID grouping when 3 sub-trees exist
				if #subTreeOrder >= 3 then
					table.sort(subTreeOrder, function(a, b)
						return (subTreeMinX[a] or a) < (subTreeMinX[b] or b)
					end)
					local pts = { 0, 0, 0 }
					for i = 1, 3 do
						local st = subTreeOrder[i]
						local targetIdx = i
						if C_Traits.GetSubTreeInfo then
							local stInfo = C_Traits.GetSubTreeInfo(configID, st)
							local matched = stInfo and JimJimGearMatchForeverSpecIndex(class, stInfo.name)
							if matched then targetIdx = matched end
						end
						pts[targetIdx] = subTreePoints[st] or 0
					end
					return pts, specs
				end

				-- 2B-ii) Fallback: partition nodes left-to-right into the 3 classic trees using posX gaps or thirds
				if #nodes >= 3 then
					local uniqueXMap = {}
					local uniqueX = {}
					for _, n in ipairs(nodes) do
						if not uniqueXMap[n.posX] then
							uniqueXMap[n.posX] = true
							table.insert(uniqueX, n.posX)
						end
					end
					table.sort(uniqueX)
					if #uniqueX >= 3 then
						local minX = uniqueX[1]
						local maxX = uniqueX[#uniqueX]
						local split1, split2
						local gaps = {}
						local minGap = nil
						for k = 1, #uniqueX - 1 do
							local g = uniqueX[k + 1] - uniqueX[k]
							if g > 0 then
								table.insert(gaps, { gap = g, mid = (uniqueX[k] + uniqueX[k + 1]) / 2 })
								if (not minGap) or g < minGap then minGap = g end
							end
						end
						if #gaps >= 2 and minGap then
							table.sort(gaps, function(a, b) return a.gap > b.gap end)
							if gaps[2].gap > minGap * 1.25 then
								split1 = math.min(gaps[1].mid, gaps[2].mid)
								split2 = math.max(gaps[1].mid, gaps[2].mid)
							end
						end
						if not split1 then
							local span = maxX - minX
							split1 = minX + (span / 3)
							split2 = minX + (2 * span / 3)
						end
						local pts = { 0, 0, 0 }
						for _, n in ipairs(nodes) do
							if n.ranks > 0 then
								if n.posX < split1 then
									pts[1] = pts[1] + n.ranks
								elseif n.posX < split2 then
									pts[2] = pts[2] + n.ranks
								else
									pts[3] = pts[3] + n.ranks
								end
							end
						end
						return pts, specs
					end
				end
			end
		end
	end

	return nil, specs
end

-- Specializations appeared only in Mists Of Pandaria. We also have make changes to Cataclysm with preferred talent tree
-- later
if IS_WOW_FOREVER then
	function JimJimGearDetectSpec()
		-- Each class in WoW Forever has 3 classic talent trees (stored via C_Traits or GetTalentTabInfo).
		-- Pick the tree with the most points spent; fall back to "None" when no talent points are allocated yet.
		local pts, specs = JimJimGearGetForeverTalentTreePoints()
		if pts and specs then
			local highestSpec = nil
			local highestPoints = 0
			for i = 1, #specs do
				local p = pts[i] or 0
				if p > highestPoints then
					highestPoints = p
					highestSpec = specs[i]
				end
			end
			if highestSpec then
				return highestSpec
			end
		end
		return "None"
	end
elseif TOC_VERSION_CURRENT < TOC_VERSION_MOP then
	function JimJimGearDetectSpec()
		-- GetSpecialization() doesn't exist until MoP
		-- Instead, this finds the talent tree where the most points are allocated.
		local highestSpec = nil
		local highestPointsSpent = nil
		local numTalentTabs = GetNumTalentTabs()
		if (not numTalentTabs) or (numTalentTabs < 2) then
			JimJimGearPrint("JimJimGear: numTalentTabs in JimJimGearGetSpec() is "..tostring(numTalentTabs),0)
		end
		-- It needs a condition of being above 0 or else it will assign highestSpec to the first talent tree even if there are 0 points in it.
		local _, spec, _, _, pointsSpent = GetTalentTabInfo(1)
		if pointsSpent and pointsSpent >= 0 then
			highestPointsSpent = pointsSpent
			if pointsSpent > 0 then highestSpec = spec end
			for i = 2, numTalentTabs do
				local _, spec, _, _, pointsSpent = GetTalentTabInfo(i)
				if (pointsSpent > highestPointsSpent) then
					highestPointsSpent = pointsSpent
					highestSpec = spec
				end
			end
		else
			for i = 1, numTalentTabs do
				local spec, _, pointsSpent = GetTalentTabInfo(i)
				if (highestPointsSpent == nil or pointsSpent > highestPointsSpent) then
					highestPointsSpent = pointsSpent
					highestSpec = spec
				end
			end
		end
		if (highestPointsSpent == 0) then
			return "None"
		end

		-- If they're feral, determine if they're a tank and call it Guardian.
		if (highestSpec == "Feral" or highestSpec == "Feral Combat") then
			local tankiness = 0
			if TOC_VERSION_CURRENT < TOC_VERSION_WOTLK then
				tankiness = tankiness + select(5, GetTalentInfo(2, 3)) * 1.0 --Feral Instinct
				tankiness = tankiness + select(5, GetTalentInfo(2, 7)) * 5 --Feral Charge
				tankiness = tankiness + select(5, GetTalentInfo(2, 5)) * 0.5 --Thick Hide
				tankiness = tankiness + select(5, GetTalentInfo(2, 9)) * -100 --Improved Shred
				tankiness = tankiness + select(5, GetTalentInfo(2, 12)) * 100 --Primal Fury
			else
				tankiness = tankiness + select(5, GetTalentInfo(2, 15)) * 3 --Survival Instincts
				tankiness = tankiness + select(5, GetTalentInfo(2, 10)) * 1 --Feral Charge
				tankiness = tankiness + select(5, GetTalentInfo(2, 22)) * 1 --Primal Precision
				tankiness = tankiness + select(5, GetTalentInfo(2, 1)) * 1 --Thick Hide
				tankiness = tankiness + select(5, GetTalentInfo(2, 19)) * -100 --Predatory Instincts
				tankiness = tankiness + select(5, GetTalentInfo(2, 28)) * 100 --Protector of the Pack
			end
			if (tankiness >= 5) then return "Guardian" end
		end

		return highestSpec
	end
else
	function JimJimGearDetectSpec()
		local currentSpec = GetSpecialization()
		local currentSpecName = currentSpec and select(2, GetSpecializationInfo(currentSpec)) or "None"
		if (currentSpec == 5) then
			return "None"
		else
			return currentSpecName
		end
	end
end

function JimJimGearGetDefaultOverrideSpec()
	local className = UnitClass("player")
	local spec = JimJimGearDetectSpec()
	if spec then
		return className..": "..spec
	end
end

function JimJimGearGetLockedGearSlotLabel(slot)
	if slot >= INVSLOT_FIRST_EQUIPPED and slot <= INVSLOT_LAST_EQUIPPED then
		local slotName = JimJimGearSlotNames[slot] or GetItemInventorySlotInfo(slot)
		return tostring(slot)..(slotName and ": "..slotName or "")
	elseif slot >= JimJimGearFirstEquippableBagSlot and slot <= JimJimGearLastEquippableBagSlot then
		local slotNumber = slot-JimJimGearFirstEquippableBagSlot+1
		local slotName = (BAGSLOT or "Bag").." "..tostring(slotNumber)
		return tostring(slot)..(slotName and ": "..slotName or "")
	else
		return tostring(slot)
	end
end

function JimJimGearGetDefaultLockedGearSlots()
	local lockedGearSlots = {}
	for slot = INVSLOT_FIRST_EQUIPPED, JimJimGearLastEquippableBagSlot do
		if slot <= INVSLOT_LAST_EQUIPPED or slot >= JimJimGearFirstEquippableBagSlot then
			lockedGearSlots[slot] = {
				["label"] = JimJimGearGetLockedGearSlotLabel(slot),
				["enabled"] = false
			}
		end
	end
	return lockedGearSlots
end

function JimJimGearGetLockedGearSlots()
	if not JimJimGearDB.LockedGearSlots then
		JimJimGearDB.LockedGearSlots = JimJimGearGetDefaultLockedGearSlots()
	end
	return JimJimGearDB.LockedGearSlots
end

function JimJimGearFixLockedGearSlots() -- finds missing slots and adds them, in case Blizzard changed them around
	if not JimJimGearDB.LockedGearSlots then JimJimGearDB.LockedGearSlots = JimJimGearGetDefaultLockedGearSlots() return end
	for slot = INVSLOT_FIRST_EQUIPPED, JimJimGearLastEquippableBagSlot do
		if slot <= INVSLOT_LAST_EQUIPPED or slot >= JimJimGearFirstEquippableBagSlot then
			if not JimJimGearDB.LockedGearSlots[slot] then
				JimJimGearDB.LockedGearSlots[slot] = {
					["label"] = JimJimGearGetLockedGearSlotLabel(slot),
					["enabled"] = false
				}
			elseif JimJimGearDB.LockedGearSlots[slot].label then
				JimJimGearDB.LockedGearSlots[slot].label = JimJimGearGetLockedGearSlotLabel(slot)
			end
		end
	end
end

--an invisible tooltip that JimJimGear can scan for various information
local tooltipFrame = CreateFrame("GameTooltip", "JimJimGearTooltip", UIParent, "GameTooltipTemplate")

--the main frame
JimJimGearFrame = CreateFrame("Frame", nil, UIParent)
JimJimGearFrame:SetWidth(1) JimJimGearFrame:SetHeight(1)
JimJimGearFrame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0)

local E = 0.000001 --epsilon; non-zero value that's insignificantly different from 0, used here for the purpose of valuing gear that has higher stats that give the player "almost no benefit"
-- regex for finding 0 in this block to replace with E: (?<=[^ ] = )0(?=[^\.0-9])
if IS_WOW_FOREVER then
	-- WoW Forever (level 60): unified Hit (10 rating = 1%), unified Crit (14 rating = 1%), Expertise (10 rating = 1%),
	-- Armor Penetration, Spell Penetration / Piercing, and Bonus Healing -> 1/3 Spell Damage.
	-- Physical specs are anchored on AttackPower = 1.0; caster/healer specs on SpellPower = 1.0.
	JimJimGearDefaultWeights = {
		["DRUID"] = {
			["None"] = {
				-- General leveling/hybrid Druid: leans Feral melee for soloing while still respecting caster stats
				Strength = 1.6, Agility = 1.8, Stamina = 0.45, Intellect = 0.4, Spirit = 0.25,
				Armor = 0.02, Dodge = 0.1, Parry = E, Block = E, Defense = E,
				SpellPower = 0.5, SpellPenetration = 0.05, Haste = 1.0, Mp5 = 0.3,
				AttackPower = 0.85, ArmorPenetration = 0.8, Crit = 1.4, SpellCrit = E, Hit = 1.8, SpellHit = E,
				Expertise = 1.4, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.15, DamageProc = 0.33, DamageSpellProc = 0.25, MeleeProc = 0.33, RangedProc = E,
				DPS = 3.5, Damage = 0.4
			},
			["Balance"] = {
				Strength = E, Agility = E, Stamina = 0.25, Intellect = 0.55, Spirit = 0.3,
				Armor = 0.005, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = 0.05, Haste = 0.95, Mp5 = 0.4,
				AttackPower = E, ArmorPenetration = E, Crit = 1.0, SpellCrit = E, Hit = 1.45, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.05, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			},
			["Feral"] = {
				Strength = 2.0, Agility = 2.15, Stamina = 0.3, Intellect = 0.1, Spirit = 0.1,
				Armor = 0.01, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.25, Mp5 = E,
				AttackPower = 1.0, ArmorPenetration = 1.2, Crit = 1.75, SpellCrit = E, Hit = 2.3, SpellHit = E,
				Expertise = 2.1, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 4.5, Damage = 0.5
			},
			["Feral Combat"] = {
				Strength = 2.0, Agility = 2.15, Stamina = 0.3, Intellect = 0.1, Spirit = 0.1,
				Armor = 0.01, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.25, Mp5 = E,
				AttackPower = 1.0, ArmorPenetration = 1.2, Crit = 1.75, SpellCrit = E, Hit = 2.3, SpellHit = E,
				Expertise = 2.1, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 4.5, Damage = 0.5
			},
			["Guardian"] = {
				Strength = 1.5, Agility = 1.85, Stamina = 2.4, Intellect = E, Spirit = E,
				Armor = 0.25, Dodge = 1.6, Parry = E, Block = E, Defense = 1.8,
				SpellPower = E, SpellPenetration = E, Haste = 0.7, Mp5 = E,
				AttackPower = 0.75, ArmorPenetration = 0.5, Crit = 1.0, SpellCrit = E, Hit = 1.7, SpellHit = E,
				Expertise = 1.6, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.25, DamageSpellProc = E, MeleeProc = 0.25, RangedProc = E,
				DPS = 3.5, Damage = 0.4
			},
			["Restoration"] = {
				Strength = E, Agility = E, Stamina = 0.25, Intellect = 0.85, Spirit = 0.8,
				Armor = 0.005, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = E, Haste = 0.85, Mp5 = 1.85,
				AttackPower = E, ArmorPenetration = E, Crit = 0.6, SpellCrit = E, Hit = E, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.33, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			}
		},
		["HUNTER"] = {
			["None"] = {
				weapons = "ranged",
				Strength = 0.05, Agility = 2.4, Stamina = 0.3, Intellect = 0.35, Spirit = 0.1,
				Armor = 0.005, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.35, Mp5 = 0.2,
				AttackPower = 1.0, ArmorPenetration = 1.15, Crit = 1.8, SpellCrit = E, Hit = 2.4, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.05, RangedProc = 0.33,
				DPS = 5.5, Damage = 1.0
			},
			["Beast Mastery"] = {
				weapons = "ranged",
				Strength = 0.05, Agility = 2.35, Stamina = 0.3, Intellect = 0.35, Spirit = 0.1,
				Armor = 0.005, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.5, Mp5 = 0.2,
				AttackPower = 1.05, ArmorPenetration = 1.1, Crit = 1.75, SpellCrit = E, Hit = 2.4, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.05, RangedProc = 0.33,
				DPS = 5.5, Damage = 0.9
			},
			["Marksmanship"] = {
				weapons = "ranged",
				Strength = E, Agility = 2.45, Stamina = 0.25, Intellect = 0.35, Spirit = 0.1,
				Armor = 0.005, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.35, Mp5 = 0.2,
				AttackPower = 1.0, ArmorPenetration = 1.25, Crit = 1.9, SpellCrit = E, Hit = 2.45, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.05, RangedProc = 0.33,
				DPS = 5.5, Damage = 1.2
			},
			["Survival"] = {
				weapons = "ranged",
				Strength = 0.15, Agility = 2.55, Stamina = 0.3, Intellect = 0.35, Spirit = 0.1,
				Armor = 0.005, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.3, Mp5 = 0.2,
				AttackPower = 1.0, ArmorPenetration = 1.1, Crit = 1.85, SpellCrit = E, Hit = 2.4, SpellHit = E,
				Expertise = 0.2, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.15, RangedProc = 0.33,
				DPS = 5.5, Damage = 1.0
			}
		},
		["MAGE"] = {
			["None"] = {
				Strength = E, Agility = E, Stamina = 0.25, Intellect = 0.55, Spirit = 0.25,
				Armor = 0.005, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = 0.05, Haste = 0.95, Mp5 = 0.35,
				AttackPower = E, ArmorPenetration = E, Crit = 1.0, SpellCrit = E, Hit = 1.45, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			},
			["Arcane"] = {
				Strength = E, Agility = E, Stamina = 0.25, Intellect = 0.7, Spirit = 0.3,
				Armor = 0.005, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = 0.05, Haste = 1.05, Mp5 = 0.45,
				AttackPower = E, ArmorPenetration = E, Crit = 0.95, SpellCrit = E, Hit = 1.45, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			},
			["Fire"] = {
				Strength = E, Agility = E, Stamina = 0.25, Intellect = 0.55, Spirit = 0.2,
				Armor = 0.005, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = 0.05, Haste = 0.9, Mp5 = 0.3,
				AttackPower = E, ArmorPenetration = E, Crit = 1.15, SpellCrit = E, Hit = 1.45, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			},
			["Frost"] = {
				Strength = E, Agility = E, Stamina = 0.25, Intellect = 0.55, Spirit = 0.25,
				Armor = 0.005, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = 0.05, Haste = 1.0, Mp5 = 0.35,
				AttackPower = E, ArmorPenetration = E, Crit = 0.95, SpellCrit = E, Hit = 1.45, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			}
		},
		["PALADIN"] = {
			["None"] = {
				weapons = "2h",
				Strength = 2.0, Agility = 1.0, Stamina = 0.4, Intellect = 0.35, Spirit = 0.1,
				Armor = 0.01, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 0.35, SpellPenetration = E, Haste = 1.2, Mp5 = 0.25,
				AttackPower = 1.0, ArmorPenetration = 0.9, Crit = 1.65, SpellCrit = E, Hit = 2.3, SpellHit = E,
				Expertise = 1.9, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.1, DamageProc = 0.33, DamageSpellProc = 0.15, MeleeProc = 0.33, RangedProc = E,
				DPS = 4.5, Damage = 1.4
			},
			["Holy"] = {
				Strength = E, Agility = E, Stamina = 0.25, Intellect = 1.0, Spirit = 0.15,
				Armor = 0.005, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = E, Haste = 0.8, Mp5 = 1.75,
				AttackPower = E, ArmorPenetration = E, Crit = 0.95, SpellCrit = E, Hit = E, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.33, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			},
			["Protection"] = {
				weapons = "weapon and shield",
				Strength = 1.4, Agility = 0.9, Stamina = 2.2, Intellect = 0.4, Spirit = 0.1,
				Armor = 0.12, Dodge = 1.45, Parry = 1.45, Block = 0.7, Defense = 2.4,
				SpellPower = 1.15, SpellPenetration = E, Haste = 0.6, Mp5 = 0.4,
				AttackPower = 0.5, ArmorPenetration = 0.2, Crit = 0.7, SpellCrit = E, Hit = 1.65, SpellHit = E,
				Expertise = 1.4, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.05, DamageProc = 0.25, DamageSpellProc = 0.25, MeleeProc = 0.2, RangedProc = E,
				DPS = 2.2, Damage = 0.4
			},
			["Retribution"] = {
				weapons = "2h",
				Strength = 2.05, Agility = 1.05, Stamina = 0.3, Intellect = 0.3, Spirit = 0.1,
				Armor = 0.005, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 0.4, SpellPenetration = E, Haste = 1.3, Mp5 = 0.2,
				AttackPower = 1.0, ArmorPenetration = 0.95, Crit = 1.75, SpellCrit = E, Hit = 2.35, SpellHit = E,
				Expertise = 2.0, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.05, DamageProc = 0.33, DamageSpellProc = 0.15, MeleeProc = 0.33, RangedProc = E,
				DPS = 4.5, Damage = 1.5
			}
		},
		["PRIEST"] = {
			["None"] = {
				Strength = E, Agility = E, Stamina = 0.3, Intellect = 0.6, Spirit = 0.55,
				Armor = 0.005, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = 0.05, Haste = 0.9, Mp5 = 0.85,
				AttackPower = E, ArmorPenetration = E, Crit = 0.85, SpellCrit = E, Hit = 1.25, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.2, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			},
			["Discipline"] = {
				Strength = E, Agility = E, Stamina = 0.3, Intellect = 0.9, Spirit = 0.8,
				Armor = 0.005, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = E, Haste = 0.85, Mp5 = 1.85,
				AttackPower = E, ArmorPenetration = E, Crit = 0.65, SpellCrit = E, Hit = E, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.33, DamageProc = 0.05, DamageSpellProc = 0.05, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			},
			["Holy"] = {
				Strength = E, Agility = E, Stamina = 0.25, Intellect = 0.85, Spirit = 0.9,
				Armor = 0.005, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = E, Haste = 0.8, Mp5 = 1.9,
				AttackPower = E, ArmorPenetration = E, Crit = 0.6, SpellCrit = E, Hit = E, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.33, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			},
			["Shadow"] = {
				Strength = E, Agility = E, Stamina = 0.3, Intellect = 0.5, Spirit = 0.35,
				Armor = 0.005, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = 0.05, Haste = 1.0, Mp5 = 0.4,
				AttackPower = E, ArmorPenetration = E, Crit = 0.9, SpellCrit = E, Hit = 1.45, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.05, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			}
		},
		["ROGUE"] = {
			["None"] = {
				weapons = "dual wield",
				Strength = 1.0, Agility = 1.95, Stamina = 0.3, Intellect = E, Spirit = E,
				Armor = 0.005, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.35, Mp5 = E,
				AttackPower = 1.0, ArmorPenetration = 1.2, Crit = 1.7, SpellCrit = E, Hit = 2.4, SpellHit = E,
				Expertise = 2.15, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 5.0, Damage = 0.9
			},
			["Assassination"] = {
				weapons = "dagger and any",
				Strength = 1.0, Agility = 1.95, Stamina = 0.25, Intellect = E, Spirit = E,
				Armor = 0.005, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.4, Mp5 = E,
				AttackPower = 1.0, ArmorPenetration = 1.05, Crit = 1.75, SpellCrit = E, Hit = 2.45, SpellHit = E,
				Expertise = 2.1, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 5.0, Damage = 0.8
			},
			["Combat"] = {
				weapons = "dual wield",
				Strength = 1.0, Agility = 1.95, Stamina = 0.25, Intellect = E, Spirit = E,
				Armor = 0.005, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.45, Mp5 = E,
				AttackPower = 1.0, ArmorPenetration = 1.3, Crit = 1.7, SpellCrit = E, Hit = 2.45, SpellHit = E,
				Expertise = 2.25, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 5.2, Damage = 1.0
			},
			["Subtlety"] = {
				weapons = "dagger and any",
				Strength = 1.0, Agility = 2.05, Stamina = 0.3, Intellect = E, Spirit = E,
				Armor = 0.005, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.25, Mp5 = E,
				AttackPower = 1.0, ArmorPenetration = 1.2, Crit = 1.8, SpellCrit = E, Hit = 2.35, SpellHit = E,
				Expertise = 2.1, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 5.0, Damage = 1.1
			}
		},
		["SHAMAN"] = {
			["None"] = {
				-- General leveling Shaman: balanced toward Enhancement melee with Spell/Int support
				Strength = 1.6, Agility = 1.3, Stamina = 0.35, Intellect = 0.5, Spirit = 0.2,
				Armor = 0.01, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 0.65, SpellPenetration = 0.05, Haste = 1.1, Mp5 = 0.35,
				AttackPower = 0.85, ArmorPenetration = 0.7, Crit = 1.45, SpellCrit = E, Hit = 1.9, SpellHit = E,
				Expertise = 1.3, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.15, DamageProc = 0.33, DamageSpellProc = 0.25, MeleeProc = 0.33, RangedProc = E,
				DPS = 3.5, Damage = 0.8
			},
			["Elemental"] = {
				Strength = E, Agility = E, Stamina = 0.25, Intellect = 0.55, Spirit = 0.15,
				Armor = 0.005, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = 0.05, Haste = 0.95, Mp5 = 0.45,
				AttackPower = E, ArmorPenetration = E, Crit = 1.1, SpellCrit = E, Hit = 1.45, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.05, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			},
			["Enhancement"] = {
				weapons = "dual wield",
				Strength = 2.0, Agility = 1.45, Stamina = 0.3, Intellect = 0.4, Spirit = 0.1,
				Armor = 0.005, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 0.55, SpellPenetration = E, Haste = 1.35, Mp5 = 0.2,
				AttackPower = 1.0, ArmorPenetration = 0.9, Crit = 1.75, SpellCrit = E, Hit = 2.4, SpellHit = E,
				Expertise = 2.1, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.05, DamageProc = 0.33, DamageSpellProc = 0.2, MeleeProc = 0.33, RangedProc = E,
				DPS = 4.8, Damage = 1.3
			},
			["Restoration"] = {
				Strength = E, Agility = E, Stamina = 0.25, Intellect = 0.85, Spirit = 0.25,
				Armor = 0.005, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = E, Haste = 0.85, Mp5 = 2.0,
				AttackPower = E, ArmorPenetration = E, Crit = 0.65, SpellCrit = E, Hit = E, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.33, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			}
		},
		["WARLOCK"] = {
			["None"] = {
				Strength = E, Agility = E, Stamina = 0.45, Intellect = 0.5, Spirit = 0.1,
				Armor = 0.005, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = 0.05, Haste = 0.95, Mp5 = 0.1,
				AttackPower = E, ArmorPenetration = E, Crit = 0.95, SpellCrit = E, Hit = 1.45, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			},
			["Affliction"] = {
				Strength = E, Agility = E, Stamina = 0.45, Intellect = 0.5, Spirit = 0.15,
				Armor = 0.005, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = 0.05, Haste = 1.05, Mp5 = 0.1,
				AttackPower = E, ArmorPenetration = E, Crit = 0.85, SpellCrit = E, Hit = 1.45, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			},
			["Demonology"] = {
				Strength = E, Agility = E, Stamina = 0.55, Intellect = 0.55, Spirit = 0.1,
				Armor = 0.005, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = 0.05, Haste = 0.95, Mp5 = 0.1,
				AttackPower = E, ArmorPenetration = E, Crit = 0.95, SpellCrit = E, Hit = 1.45, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			},
			["Destruction"] = {
				Strength = E, Agility = E, Stamina = 0.4, Intellect = 0.5, Spirit = 0.1,
				Armor = 0.005, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = 0.05, Haste = 0.95, Mp5 = 0.1,
				AttackPower = E, ArmorPenetration = E, Crit = 1.1, SpellCrit = E, Hit = 1.45, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			}
		},
		["WARRIOR"] = {
			["None"] = {
				Strength = 2.05, Agility = 1.2, Stamina = 0.4, Intellect = E, Spirit = E,
				Armor = 0.01, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.3, Mp5 = E,
				AttackPower = 1.0, ArmorPenetration = 1.25, Crit = 1.8, SpellCrit = E, Hit = 2.4, SpellHit = E,
				Expertise = 2.1, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 5.0, Damage = 1.2
			},
			["Arms"] = {
				weapons = "2h",
				Strength = 2.1, Agility = 1.2, Stamina = 0.35, Intellect = E, Spirit = E,
				Armor = 0.005, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.2, Mp5 = E,
				AttackPower = 1.0, ArmorPenetration = 1.35, Crit = 1.85, SpellCrit = E, Hit = 2.4, SpellHit = E,
				Expertise = 2.1, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 4.8, Damage = 1.6
			},
			["Fury"] = {
				weapons = "dual wield",
				Strength = 2.05, Agility = 1.25, Stamina = 0.3, Intellect = E, Spirit = E,
				Armor = 0.005, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.45, Mp5 = E,
				AttackPower = 1.0, ArmorPenetration = 1.3, Crit = 1.9, SpellCrit = E, Hit = 2.5, SpellHit = E,
				Expertise = 2.2, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 5.2, Damage = 1.0
			},
			["Protection"] = {
				weapons = "weapon and shield",
				Strength = 1.6, Agility = 1.0, Stamina = 2.2, Intellect = E, Spirit = E,
				Armor = 0.12, Dodge = 1.5, Parry = 1.5, Block = 0.7, Defense = 2.5,
				SpellPower = E, SpellPenetration = E, Haste = 0.65, Mp5 = E,
				AttackPower = 0.7, ArmorPenetration = 0.35, Crit = 0.85, SpellCrit = E, Hit = 1.85, SpellHit = E,
				Expertise = 1.7, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.25, DamageSpellProc = E, MeleeProc = 0.25, RangedProc = E,
				DPS = 2.5, Damage = 0.5
			}
		}
	}

	-- WoW Forever PvP weights: no Resilience stat and boosted Stamina scaling (15 HP/Stam above 20),
	-- so Stamina, burst (Crit/Primary/SpellPower/Weapon Damage), lower player Hit caps, and Spell Penetration lead.
	JimJimGearPvPWeights = {
		["DRUID"] = {
			["None"] = {
				Strength = 1.3, Agility = 1.6, Stamina = 2.2, Intellect = 0.75, Spirit = 0.3,
				Armor = 0.04, Dodge = 0.4, Parry = E, Block = E, Defense = E,
				SpellPower = 0.7, SpellPenetration = 0.35, Haste = 0.85, Mp5 = 0.5,
				AttackPower = 0.7, ArmorPenetration = 0.6, Crit = 1.35, SpellCrit = E, Hit = 1.0, SpellHit = E,
				Expertise = 0.4, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.2, DamageProc = 0.33, DamageSpellProc = 0.25, MeleeProc = 0.25, RangedProc = E,
				DPS = 3.2, Damage = 0.5
			},
			["Balance"] = {
				Strength = E, Agility = E, Stamina = 1.45, Intellect = 0.8, Spirit = 0.25,
				Armor = 0.02, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = 0.6, Haste = 0.9, Mp5 = 0.35,
				AttackPower = E, ArmorPenetration = E, Crit = 1.0, SpellCrit = E, Hit = 0.9, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.1, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			},
			["Feral"] = {
				Strength = 1.9, Agility = 2.1, Stamina = 2.2, Intellect = 0.25, Spirit = 0.1,
				Armor = 0.04, Dodge = 0.45, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.95, Mp5 = E,
				AttackPower = 1.0, ArmorPenetration = 0.95, Crit = 1.8, SpellCrit = E, Hit = 1.3, SpellHit = E,
				Expertise = 0.6, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.05, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 4.5, Damage = 0.6
			},
			["Feral Combat"] = {
				Strength = 1.9, Agility = 2.1, Stamina = 2.2, Intellect = 0.25, Spirit = 0.1,
				Armor = 0.04, Dodge = 0.45, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.95, Mp5 = E,
				AttackPower = 1.0, ArmorPenetration = 0.95, Crit = 1.8, SpellCrit = E, Hit = 1.3, SpellHit = E,
				Expertise = 0.6, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.05, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 4.5, Damage = 0.6
			},
			["Guardian"] = {
				Strength = 1.2, Agility = 1.7, Stamina = 3.0, Intellect = 0.2, Spirit = E,
				Armor = 0.25, Dodge = 0.9, Parry = E, Block = E, Defense = 0.6,
				SpellPower = E, SpellPenetration = E, Haste = 0.5, Mp5 = E,
				AttackPower = 0.6, ArmorPenetration = 0.4, Crit = 0.9, SpellCrit = E, Hit = 1.0, SpellHit = E,
				Expertise = 0.4, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.05, DamageProc = 0.2, DamageSpellProc = E, MeleeProc = 0.2, RangedProc = E,
				DPS = 3.0, Damage = 0.4
			},
			["Restoration"] = {
				Strength = E, Agility = E, Stamina = 1.65, Intellect = 0.9, Spirit = 0.45,
				Armor = 0.03, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = 0.2, Haste = 0.85, Mp5 = 1.15,
				AttackPower = E, ArmorPenetration = E, Crit = 0.65, SpellCrit = E, Hit = 0.35, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.33, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			}
		},
		["HUNTER"] = {
			["None"] = {
				weapons = "ranged",
				Strength = E, Agility = 2.3, Stamina = 2.2, Intellect = 0.55, Spirit = 0.1,
				Armor = 0.02, Dodge = 0.3, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.0, Mp5 = 0.2,
				AttackPower = 1.0, ArmorPenetration = 0.95, Crit = 1.9, SpellCrit = E, Hit = 1.35, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.05, RangedProc = 0.33,
				DPS = 5.5, Damage = 1.3
			},
			["Beast Mastery"] = {
				weapons = "ranged",
				Strength = E, Agility = 2.25, Stamina = 2.25, Intellect = 0.55, Spirit = 0.1,
				Armor = 0.02, Dodge = 0.3, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.15, Mp5 = 0.2,
				AttackPower = 1.05, ArmorPenetration = 0.9, Crit = 1.85, SpellCrit = E, Hit = 1.35, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.05, RangedProc = 0.33,
				DPS = 5.5, Damage = 1.2
			},
			["Marksmanship"] = {
				weapons = "ranged",
				Strength = E, Agility = 2.35, Stamina = 2.15, Intellect = 0.55, Spirit = 0.1,
				Armor = 0.02, Dodge = 0.3, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.0, Mp5 = 0.2,
				AttackPower = 1.0, ArmorPenetration = 1.05, Crit = 2.0, SpellCrit = E, Hit = 1.4, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.05, RangedProc = 0.33,
				DPS = 5.5, Damage = 1.4
			},
			["Survival"] = {
				weapons = "ranged",
				Strength = 0.1, Agility = 2.4, Stamina = 2.35, Intellect = 0.55, Spirit = 0.1,
				Armor = 0.02, Dodge = 0.35, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.95, Mp5 = 0.2,
				AttackPower = 1.0, ArmorPenetration = 0.9, Crit = 1.9, SpellCrit = E, Hit = 1.35, SpellHit = E,
				Expertise = 0.1, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.15, RangedProc = 0.33,
				DPS = 5.5, Damage = 1.2
			}
		},
		["MAGE"] = {
			["None"] = {
				Strength = E, Agility = E, Stamina = 1.45, Intellect = 0.8, Spirit = 0.15,
				Armor = 0.02, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = 0.6, Haste = 0.9, Mp5 = 0.25,
				AttackPower = E, ArmorPenetration = E, Crit = 1.05, SpellCrit = E, Hit = 0.95, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			},
			["Arcane"] = {
				Strength = E, Agility = E, Stamina = 1.4, Intellect = 0.9, Spirit = 0.2,
				Armor = 0.02, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = 0.6, Haste = 0.95, Mp5 = 0.3,
				AttackPower = E, ArmorPenetration = E, Crit = 1.05, SpellCrit = E, Hit = 0.95, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			},
			["Fire"] = {
				Strength = E, Agility = E, Stamina = 1.45, Intellect = 0.8, Spirit = 0.15,
				Armor = 0.02, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = 0.65, Haste = 0.85, Mp5 = 0.2,
				AttackPower = E, ArmorPenetration = E, Crit = 1.15, SpellCrit = E, Hit = 0.95, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			},
			["Frost"] = {
				Strength = E, Agility = E, Stamina = 1.5, Intellect = 0.8, Spirit = 0.15,
				Armor = 0.02, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = 0.65, Haste = 0.95, Mp5 = 0.25,
				AttackPower = E, ArmorPenetration = E, Crit = 1.0, SpellCrit = E, Hit = 0.95, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			}
		},
		["PALADIN"] = {
			["None"] = {
				weapons = "2h",
				Strength = 1.95, Agility = 0.9, Stamina = 2.25, Intellect = 0.55, Spirit = 0.1,
				Armor = 0.03, Dodge = 0.25, Parry = 0.25, Block = E, Defense = E,
				SpellPower = 0.55, SpellPenetration = 0.15, Haste = 0.95, Mp5 = 0.3,
				AttackPower = 0.95, ArmorPenetration = 0.75, Crit = 1.75, SpellCrit = E, Hit = 1.3, SpellHit = E,
				Expertise = 0.6, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.1, DamageProc = 0.33, DamageSpellProc = 0.2, MeleeProc = 0.33, RangedProc = E,
				DPS = 4.5, Damage = 1.6
			},
			["Holy"] = {
				Strength = E, Agility = E, Stamina = 1.65, Intellect = 1.05, Spirit = 0.1,
				Armor = 0.03, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = 0.15, Haste = 0.85, Mp5 = 1.15,
				AttackPower = E, ArmorPenetration = E, Crit = 0.95, SpellCrit = E, Hit = 0.3, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.33, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			},
			["Protection"] = {
				weapons = "weapon and shield",
				Strength = 1.3, Agility = 0.7, Stamina = 2.85, Intellect = 0.5, Spirit = 0.1,
				Armor = 0.15, Dodge = 0.65, Parry = 0.65, Block = 0.45, Defense = 0.6,
				SpellPower = 1.1, SpellPenetration = 0.2, Haste = 0.6, Mp5 = 0.35,
				AttackPower = 0.5, ArmorPenetration = 0.2, Crit = 0.8, SpellCrit = E, Hit = 1.0, SpellHit = E,
				Expertise = 0.4, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.1, DamageProc = 0.25, DamageSpellProc = 0.25, MeleeProc = 0.2, RangedProc = E,
				DPS = 2.5, Damage = 0.6
			},
			["Retribution"] = {
				weapons = "2h",
				Strength = 2.0, Agility = 0.95, Stamina = 2.25, Intellect = 0.5, Spirit = 0.1,
				Armor = 0.03, Dodge = 0.25, Parry = 0.25, Block = E, Defense = E,
				SpellPower = 0.55, SpellPenetration = 0.15, Haste = 1.0, Mp5 = 0.25,
				AttackPower = 1.0, ArmorPenetration = 0.8, Crit = 1.85, SpellCrit = E, Hit = 1.35, SpellHit = E,
				Expertise = 0.6, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.1, DamageProc = 0.33, DamageSpellProc = 0.2, MeleeProc = 0.33, RangedProc = E,
				DPS = 4.5, Damage = 1.7
			}
		},
		["PRIEST"] = {
			["None"] = {
				Strength = E, Agility = E, Stamina = 1.55, Intellect = 0.85, Spirit = 0.35,
				Armor = 0.02, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = 0.55, Haste = 0.85, Mp5 = 0.7,
				AttackPower = E, ArmorPenetration = E, Crit = 0.8, SpellCrit = E, Hit = 0.8, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.2, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			},
			["Discipline"] = {
				Strength = E, Agility = E, Stamina = 1.7, Intellect = 0.9, Spirit = 0.45,
				Armor = 0.02, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = 0.3, Haste = 0.85, Mp5 = 1.1,
				AttackPower = E, ArmorPenetration = E, Crit = 0.7, SpellCrit = E, Hit = 0.45, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.33, DamageProc = 0.1, DamageSpellProc = 0.1, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			},
			["Holy"] = {
				Strength = E, Agility = E, Stamina = 1.65, Intellect = 0.9, Spirit = 0.45,
				Armor = 0.02, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = 0.25, Haste = 0.85, Mp5 = 1.15,
				AttackPower = E, ArmorPenetration = E, Crit = 0.65, SpellCrit = E, Hit = 0.35, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.33, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			},
			["Shadow"] = {
				Strength = E, Agility = E, Stamina = 1.55, Intellect = 0.8, Spirit = 0.25,
				Armor = 0.02, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = 0.65, Haste = 0.9, Mp5 = 0.35,
				AttackPower = E, ArmorPenetration = E, Crit = 0.85, SpellCrit = E, Hit = 0.95, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.1, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			}
		},
		["ROGUE"] = {
			["None"] = {
				weapons = "dual wield",
				Strength = 0.95, Agility = 1.95, Stamina = 2.1, Intellect = E, Spirit = E,
				Armor = 0.02, Dodge = 0.35, Parry = 0.2, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.95, Mp5 = E,
				AttackPower = 1.0, ArmorPenetration = 0.95, Crit = 1.85, SpellCrit = E, Hit = 1.35, SpellHit = E,
				Expertise = 0.55, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 5.0, Damage = 1.2
			},
			["Assassination"] = {
				weapons = "dagger and any",
				Strength = 0.95, Agility = 1.95, Stamina = 2.1, Intellect = E, Spirit = E,
				Armor = 0.02, Dodge = 0.35, Parry = 0.2, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.0, Mp5 = E,
				AttackPower = 1.0, ArmorPenetration = 0.85, Crit = 1.85, SpellCrit = E, Hit = 1.4, SpellHit = E,
				Expertise = 0.55, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 5.0, Damage = 1.1
			},
			["Combat"] = {
				weapons = "dual wield",
				Strength = 0.95, Agility = 1.95, Stamina = 2.15, Intellect = E, Spirit = E,
				Armor = 0.02, Dodge = 0.35, Parry = 0.2, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.05, Mp5 = E,
				AttackPower = 1.0, ArmorPenetration = 1.0, Crit = 1.8, SpellCrit = E, Hit = 1.35, SpellHit = E,
				Expertise = 0.6, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 5.0, Damage = 1.2
			},
			["Subtlety"] = {
				weapons = "dagger and any",
				Strength = 0.95, Agility = 2.05, Stamina = 2.1, Intellect = E, Spirit = E,
				Armor = 0.02, Dodge = 0.35, Parry = 0.2, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.9, Mp5 = E,
				AttackPower = 1.0, ArmorPenetration = 0.95, Crit = 1.95, SpellCrit = E, Hit = 1.35, SpellHit = E,
				Expertise = 0.55, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 5.0, Damage = 1.35
			}
		},
		["SHAMAN"] = {
			["None"] = {
				Strength = 1.4, Agility = 1.2, Stamina = 2.15, Intellect = 0.75, Spirit = 0.15,
				Armor = 0.03, Dodge = 0.2, Parry = E, Block = E, Defense = E,
				SpellPower = 0.85, SpellPenetration = 0.35, Haste = 0.9, Mp5 = 0.45,
				AttackPower = 0.75, ArmorPenetration = 0.6, Crit = 1.5, SpellCrit = E, Hit = 1.1, SpellHit = E,
				Expertise = 0.4, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.15, DamageProc = 0.33, DamageSpellProc = 0.3, MeleeProc = 0.25, RangedProc = E,
				DPS = 3.5, Damage = 1.0
			},
			["Elemental"] = {
				Strength = E, Agility = E, Stamina = 1.5, Intellect = 0.8, Spirit = 0.15,
				Armor = 0.03, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = 0.65, Haste = 0.9, Mp5 = 0.35,
				AttackPower = E, ArmorPenetration = E, Crit = 1.15, SpellCrit = E, Hit = 0.95, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.1, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			},
			["Enhancement"] = {
				weapons = "dual wield",
				Strength = 1.9, Agility = 1.4, Stamina = 2.25, Intellect = 0.6, Spirit = 0.1,
				Armor = 0.03, Dodge = 0.25, Parry = E, Block = E, Defense = E,
				SpellPower = 0.6, SpellPenetration = 0.2, Haste = 1.0, Mp5 = 0.25,
				AttackPower = 1.0, ArmorPenetration = 0.75, Crit = 1.85, SpellCrit = E, Hit = 1.35, SpellHit = E,
				Expertise = 0.55, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.1, DamageProc = 0.33, DamageSpellProc = 0.25, MeleeProc = 0.33, RangedProc = E,
				DPS = 4.6, Damage = 1.5
			},
			["Restoration"] = {
				Strength = E, Agility = E, Stamina = 1.65, Intellect = 0.9, Spirit = 0.2,
				Armor = 0.03, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = 0.2, Haste = 0.85, Mp5 = 1.2,
				AttackPower = E, ArmorPenetration = E, Crit = 0.65, SpellCrit = E, Hit = 0.35, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.33, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			}
		},
		["WARLOCK"] = {
			["None"] = {
				Strength = E, Agility = E, Stamina = 1.6, Intellect = 0.75, Spirit = 0.1,
				Armor = 0.02, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = 0.65, Haste = 0.9, Mp5 = 0.1,
				AttackPower = E, ArmorPenetration = E, Crit = 0.95, SpellCrit = E, Hit = 0.95, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			},
			["Affliction"] = {
				Strength = E, Agility = E, Stamina = 1.6, Intellect = 0.75, Spirit = 0.1,
				Armor = 0.02, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = 0.65, Haste = 0.95, Mp5 = 0.1,
				AttackPower = E, ArmorPenetration = E, Crit = 0.85, SpellCrit = E, Hit = 0.95, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			},
			["Demonology"] = {
				Strength = E, Agility = E, Stamina = 1.7, Intellect = 0.8, Spirit = 0.1,
				Armor = 0.02, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = 0.6, Haste = 0.85, Mp5 = 0.1,
				AttackPower = E, ArmorPenetration = E, Crit = 0.95, SpellCrit = E, Hit = 0.9, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			},
			["Destruction"] = {
				Strength = E, Agility = E, Stamina = 1.55, Intellect = 0.75, Spirit = 0.1,
				Armor = 0.02, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.0, SpellPenetration = 0.65, Haste = 0.9, Mp5 = 0.1,
				AttackPower = E, ArmorPenetration = E, Crit = 1.1, SpellCrit = E, Hit = 0.95, SpellHit = E,
				Expertise = E, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = E, Damage = E
			}
		},
		["WARRIOR"] = {
			["None"] = {
				Strength = 2.0, Agility = 1.1, Stamina = 2.35, Intellect = E, Spirit = E,
				Armor = 0.03, Dodge = 0.25, Parry = 0.3, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.95, Mp5 = E,
				AttackPower = 1.0, ArmorPenetration = 1.0, Crit = 1.9, SpellCrit = E, Hit = 1.35, SpellHit = E,
				Expertise = 0.6, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 4.8, Damage = 1.6
			},
			["Arms"] = {
				weapons = "2h",
				Strength = 2.05, Agility = 1.1, Stamina = 2.35, Intellect = E, Spirit = E,
				Armor = 0.03, Dodge = 0.25, Parry = 0.3, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.9, Mp5 = E,
				AttackPower = 1.0, ArmorPenetration = 1.1, Crit = 1.95, SpellCrit = E, Hit = 1.35, SpellHit = E,
				Expertise = 0.6, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 4.8, Damage = 1.8
			},
			["Fury"] = {
				weapons = "dual wield",
				Strength = 2.0, Agility = 1.15, Stamina = 2.3, Intellect = E, Spirit = E,
				Armor = 0.03, Dodge = 0.25, Parry = 0.3, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.05, Mp5 = E,
				AttackPower = 1.0, ArmorPenetration = 1.05, Crit = 1.95, SpellCrit = E, Hit = 1.4, SpellHit = E,
				Expertise = 0.6, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 5.0, Damage = 1.2
			},
			["Protection"] = {
				weapons = "weapon and shield",
				Strength = 1.4, Agility = 0.8, Stamina = 2.9, Intellect = E, Spirit = E,
				Armor = 0.15, Dodge = 0.7, Parry = 0.7, Block = 0.5, Defense = 0.6,
				SpellPower = E, SpellPenetration = E, Haste = 0.5, Mp5 = E,
				AttackPower = 0.65, ArmorPenetration = 0.4, Crit = 0.95, SpellCrit = E, Hit = 1.1, SpellHit = E,
				Expertise = 0.4, Versatility = E, Multistrike = E, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.25, DamageSpellProc = E, MeleeProc = 0.25, RangedProc = E,
				DPS = 2.8, Damage = 0.7
			}
		}
	}
elseif TOC_VERSION_CURRENT < TOC_VERSION_CATA then
	JimJimGearDefaultWeights = {
		["DEATHKNIGHT"] = {
			["None"] = {
				Strength = 1.05, Agility = E, Stamina = 0.5, Intellect = E, Spirit = E,
				Armor = 1, Dodge = 0.5, Parry = 0.5, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.8, Mp5 = E,
				AttackPower = 1, ArmorPenetration = 0.005, Crit = 1, SpellCrit = 1, Hit = 0.15, SpellHit = E,
				Expertise = 0.3, Versatility = 0.8, Multistrike = 1, Mastery = 1, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.25, MeleeProc = 0.25, RangedProc = E,
				DPS = 1.2, Damage = 0.8
			},
			["Blood"] = {
				weapons = "2h",
				Strength = 1.05, Agility = E, Stamina = 0.5, Intellect = E, Spirit = E,
				Armor = 1, Dodge = 0.5, Parry = 0.5, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.8, Mp5 = E,
				AttackPower = 1, ArmorPenetration = 0.005, Crit = 1, SpellCrit = 1, Hit = 0.15, SpellHit = E,
				Expertise = 0.3, Versatility = 0.8, Multistrike = 1, Mastery = 1, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.2, MeleeProc = 0.25, RangedProc = E,
				DPS = 1, Damage = 1
			},
			["Frost"] = {
				weapons = "dual wield",
				Strength = 1.05, Agility = E, Stamina = 0.05, Intellect = E, Spirit = E,
				Armor = 1, Dodge = 0.5, Parry = 0.5, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.22, Mp5 = E,
				AttackPower = 1, ArmorPenetration = 0.005, Crit = 1, SpellCrit = 1, Hit = 0.15, SpellHit = E,
				Expertise = 0.3, Versatility = 0.8, Multistrike = 1, Mastery = 1, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.25, MeleeProc = 0.33, RangedProc = E,
				DPS = 1.2, Damage = 0.8
			},
			["Unholy"] = {
				weapons = "2h",
				Strength = 1.05, Agility = E, Stamina = 0.05, Intellect = E, Spirit = E,
				Armor = 1, Dodge = 0.5, Parry = 0.5, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.8, Mp5 = E,
				AttackPower = 1, ArmorPenetration = 0.005, Crit = 1, SpellCrit = 1, Hit = 0.15, SpellHit = E,
				Expertise = 0.3, Versatility = 0.8, Multistrike = 1, Mastery = 1, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = 0.2, RangedProc = E,
				DPS = 1.33333, Damage = 0.66667
			}
		},
		["DEMONHUNTER"] = {
			["None"] = {
				Strength = E, Agility = 1.1, Stamina = 0.05, Intellect = E, Spirit = E,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.05, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 1.1, SpellCrit = 1.1, Hit = 1.75, SpellHit = E,
				Expertise = 1.85, Versatility = 0.8, Multistrike = 1, Mastery = 1.5, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.1, MeleeProc = 0.33, RangedProc = E,
				DPS = 3.075
			},
			["Havoc"] = {
				weapons = "dual wield",
				Strength = E, Agility = 1.1, Stamina = 0.05, Intellect = E, Spirit = E,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.05, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 1.1, SpellCrit = 1.1, Hit = 1.75, SpellHit = E,
				Expertise = 1.85, Versatility = 0.8, Multistrike = 1, Mastery = 1.5, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.2, MeleeProc = 0.33, RangedProc = E,
				DPS = 3.075
			},
			["Vengeance"] = {
				weapons = "dual wield",
				Strength = E, Agility = 1.05, Stamina = 1, Intellect = E, Spirit = E,
				Armor = 0.8, Dodge = 0.4, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.8, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 1.1, SpellCrit = 1.1, Hit = 0.3, SpellHit = E,
				Expertise = 0.4, Versatility = 0.8, Multistrike = 1, Mastery = 1, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.1, MeleeProc = 0.25, RangedProc = E,
				DPS = 2
			},
			["Devourer"] = {
				weapons = "dual wield",
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 1.05, Spirit = E,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1, SpellPenetration = E, Haste = 1.5, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = 1.1, SpellCrit = 1.1, Hit = 1.75, SpellHit = 1.75,
				Expertise = 1.85, Versatility = 0.8, Multistrike = 1, Mastery = 1.5, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = E
			}
		},
		["DRUID"] = {
			["None"] = {
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 0.26, Spirit = 0.5,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 0.5, SpellPenetration = E, Haste = 0.5, Mp5 = 0.05,
				AttackPower = E, ArmorPenetration = E, Crit = 0.9, SpellCrit = 0.9, Hit = 0.9, SpellHit = 0.9,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 1.45, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.33, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = 0.33, RangedProc = E,
				DPS = 1
			},
			["Balance"] = {
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 0.26, Spirit = 0.1,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 0.8, SpellPenetration = 0.1, Haste = 0.8, Mp5 = 0.01,
				AttackPower = E, ArmorPenetration = E, Crit = 0.1, SpellCrit = 1, Hit = 0.1, SpellHit = 1,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 0.6, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.05, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = 0.01
			},
			["Feral"] = {
				Strength = 0.3, Agility = 1.05, Stamina = 1, Intellect = 0.1, Spirit = 0.2,
				Armor = 0.08, Dodge = 0.4, Parry = E, Block = E, Defense = 0.05,
				SpellPower = E, SpellPenetration = E, Haste = 0.8, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 1.1, SpellCrit = E, Hit = 0.3, SpellHit = E,
				Expertise = 0.4, Versatility = 0.8, Multistrike = 1, Mastery = 1, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.05, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 0.8
			},
			["Feral Combat"] = { -- Classic spec name
				Strength = 0.3, Agility = 1.05, Stamina = 1, Intellect = 0.1, Spirit = 0.2,
				Armor = 0.08, Dodge = 0.4, Parry = E, Block = E, Defense = 0.05,
				SpellPower = E, SpellPenetration = E, Haste = 0.8, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 1.1, SpellCrit = E, Hit = 0.3, SpellHit = E,
				Expertise = 0.4, Versatility = 0.8, Multistrike = 1, Mastery = 1, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.05, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 0.8
			},
			["Guardian"] = {
				Strength = E, Agility = 1.05, Stamina = 1, Intellect = E, Spirit = E,
				Armor = 0.08, Dodge = 0.4, Parry = E, Block = E, Defense = 1.33,
				SpellPower = E, SpellPenetration = E, Haste = 0.8, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 1.1, SpellCrit = E, Hit = 0.3, SpellHit = E,
				Expertise = 0.4, Versatility = 0.8, Multistrike = 1, Mastery = 1, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.05, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 0.8
			},
			["Restoration"] = {
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 0.6, Spirit = 1.0,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 0.85, SpellPenetration = E, Haste = 0.8, Mp5 = 3,
				AttackPower = E, ArmorPenetration = E, Crit = E, SpellCrit = 0.5, Hit = E, SpellHit = E,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 0.65, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.33, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 0.01
			}
		},
		["EVOKER"] = {
			["None"] = {
				Strength = E, Agility = E, Stamina = E, Intellect = 4.14, Spirit = E,
				Armor = E, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 4, SpellPenetration = E, Haste = 3.47, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = 2.65, Hit = E,
				Expertise = E, Versatility = 2.89, Multistrike = E, Mastery = 0.24, ExperienceGained = E,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 1.33, DamageProc = 1.33, DamageSpellProc = 1.33, MeleeProc = E, RangedProc = E,
				DPS = E
			},
			["Devastation"] = {
				Strength = E, Agility = E, Stamina = E, Intellect = 4.14, Spirit = E,
				Armor = E, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 4, SpellPenetration = E, Haste = 3.47, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = 2.65, Hit = E,
				Expertise = E, Versatility = 2.89, Multistrike = E, Mastery = 0.24, ExperienceGained = E,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 1.33, DamageSpellProc = 1.33, MeleeProc = E, RangedProc = E,
				DPS = E
			},
			["Preservation"] = {
				Strength = E, Agility = E, Stamina = E, Intellect = 4.14, Spirit = E,
				Armor = E, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 4, SpellPenetration = E, Haste = 3.47, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = 2.65, Hit = E,
				Expertise = E, Versatility = 2.89, Multistrike = E, Mastery = 0.24, ExperienceGained = E,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 1.33, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = E
			},
			["Augmentation"] = {
				Strength = E, Agility = E, Stamina = E, Intellect = 4.14, Spirit = E,
				Armor = E, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 4, SpellPenetration = E, Haste = 3.47, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = 2.65, Hit = E,
				Expertise = E, Versatility = 2.89, Multistrike = E, Mastery = 0.24, ExperienceGained = E,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 1.33, DamageSpellProc = 1.33, MeleeProc = E, RangedProc = E,
				DPS = E
			}
		},
		["HUNTER"] = {
			["None"] = {
				Strength = 0.3, Agility = 1.05, Stamina = 0.15, Intellect = E, Spirit = 0.2,
				Armor = 0.0001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.8, Mp5 = E,
				AttackPower = 1, ArmorPenetration = 0.8, Crit = 0.8, SpellCrit = E, Hit = 0.4, SpellHit = E,
				Expertise = 0.1, Versatility = 0.8, Multistrike = 1, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.1, RangedProc = 0.33,
				DPS = 2
			},
			["Beast Mastery"] = {
				Strength = 0.3, Agility = 1.05, Stamina = 0.15, Intellect = E, Spirit = 0.2,
				Armor = 0.0001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.9, Mp5 = E,
				AttackPower = 1, ArmorPenetration = 0.8, Crit = 2, SpellCrit = E, Hit = 1.4, SpellHit = E,
				Expertise = 0.1, Versatility = 0.8, Multistrike = 1, Mastery = 1.5, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = E, RangedProc = 0.33,
				DPS = 2
			},
			["Marksmanship"] = {
				Strength = 0.3, Agility = 1.05, Stamina = 0.15, Intellect = E, Spirit = 0.2,
				Armor = 0.0001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.61, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 1.66, SpellCrit = E, Hit = 3.49, SpellHit = E,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 1.38, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = E, RangedProc = 0.33,
				DPS = 2
			},
			["Survival"] = {
				Strength = 0.3, Agility = 1.05, Stamina = 0.15, Intellect = E, Spirit = 0.2,
				Armor = 0.0001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.33, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 1.37, SpellCrit = E, Hit = 3.19, SpellHit = E,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 1.27, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.1, MeleeProc = 0.25, RangedProc = 0.1,
				DPS = 2
			}
		},
		["MAGE"] = {
			["None"] = {
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 0.40, Spirit = 0.9,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 2.8, SpellPenetration = 0.005, Haste = 1.28, Mp5 = .005,
				AttackPower = E, ArmorPenetration = E, Crit = E, SpellCrit = 1.3, Hit = E, SpellHit = 1.25,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 1.4, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = 0.01
			},
			["Arcane"] = {
				Strength = E, Agility = E, Stamina = 0.01, Intellect = 0.40, Spirit = 0.9,
				Armor = 0.0001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.1, SpellPenetration = 0.2, Haste = 0.5, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = E, SpellCrit = 1.3, Hit = E, SpellHit = 1.25,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 0.9, ExperienceGained = 100,
				RedSockets = 10, YellowSockets = 8, BlueSockets = 7, MetaSockets = 20,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = 0.01
			},
			["Fire"] = {
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 1, Spirit = 0.9,
				Armor = 0.0001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1.1, SpellPenetration = E, Haste = 0.8, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = E, SpellCrit = 2.4, Hit = E, SpellHit = 1.75,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 0.9, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = 0.01
			},
			["Frost"] = {
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 0.40, Spirit = 0.8,
				Armor = 0.0001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1, SpellPenetration = 0.3, Haste = 0.8, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = E, SpellCrit = 1.3, Hit = E, SpellHit = 1.25,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 0.9, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = 0.01
			}
		},
		["MONK"] = {
			["None"] = {
				Strength = E, Agility = 1.1, Stamina = 0.05, Intellect = E, Spirit = E,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.05, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 1.1, SpellCrit = 1.1, Hit = 1.75, SpellHit = 1.75,
				Expertise = 1.85, Versatility = 0.8, Multistrike = 1, Mastery = 1.5, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.1, DamageProc = 0.33, DamageSpellProc = 0.1, MeleeProc = 0.33, RangedProc = E,
				DPS = 3.075
			},
			["Brewmaster"] = {
				weapons = "2h",
				Strength = E, Agility = 1.05, Stamina = 1, Intellect = E, Spirit = E,
				Armor = 0.8, Dodge = 0.4, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.8, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 1.1, SpellCrit = 1.1, Hit = 0.3, SpellHit = 0.3,
				Expertise = 0.4, Versatility = 0.8, Multistrike = 1, Mastery = 1, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 1, Damage = 1
			},
			["Windwalker"] = {
				weapons = "dual wield",
				Strength = E, Agility = 1.1, Stamina = 0.05, Intellect = E, Spirit = E,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.05, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 1.1, SpellCrit = 1.1, Hit = 1.75, SpellHit = 1.75,
				Expertise = 1.85, Versatility = 0.8, Multistrike = 1, Mastery = 1.5, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.05, DamageProc = 0.33, DamageSpellProc = 0.05, MeleeProc = 0.33, RangedProc = E,
				DPS = 3.075
			},
			["Mistweaver"] = {
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 0.26, Spirit = 0.60,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 0.85, SpellPenetration = E, Haste = 0.8, Mp5 = 0.05,
				AttackPower = E, ArmorPenetration = E, Crit = 0.6, SpellCrit = 0.6, Hit = E, SpellHit = E,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 0.65, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.33, DamageProc = 0.05, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 0.13333, Damage = 0.06667
			}
		},
		["PALADIN"] = {
			["None"] = {
				Strength = 2.33, Agility = E, Stamina = 0.05, Intellect = E, Spirit = 1,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.79, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 0.98, SpellCrit = 0.98, Hit = 1.77, SpellHit = 0.77,
				Expertise = 1.3, Versatility = 0.8, Multistrike = 1, Mastery = 1.13, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.33, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = 0.33, RangedProc = E,
				DPS = 1.33333, Damage = 0.66667
			},
			["Holy"] = {
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 0.26, Spirit = 1,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 0.7, SpellPenetration = E, Haste = 0.8, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = E, SpellCrit = 0.1, Hit = E, SpellHit = 0.1,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 0.3, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.33, DamageProc = 0.1, DamageSpellProc = 0.1, MeleeProc = 0.05, RangedProc = E,
				DPS = 0.01
			},
			["Protection"] = {
				weapons = "weapon and shield",
				Strength = 1, Agility = 0.3, Stamina = 0.65, Intellect = 0.1, Spirit = 0.3,
				Armor = 0.05, Dodge = 0.8, Parry = 0.75, Block = 0.8, Defense = 3,
				SpellPower = 0.05, SpellPenetration = E, Haste = 0.5, Mp5 = E,
				AttackPower = 0.4, ArmorPenetration = 0.1, Crit = 0.25, SpellCrit = E, Hit = E,
				Expertise = 0.2, Versatility = 0.8, Multistrike = 1, Mastery = 0.05, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.05, DamageProc = 0.33, DamageSpellProc = 0.25, SpellProc = 0.25, MeleeProc = 0.1, RangedProc = E,
				DPS = 1.33333, Damage = 0.66667
			},
			["Retribution"] = {
				weapons = "2h",
				Strength = 2.33, Agility = E, Stamina = 0.05, Intellect = 0.1, Spirit = 0.3,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.79, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 0.98, SpellCrit = 0.1, Hit = 1.77, SpellHit = 0.1,
				Expertise = 1.3, Versatility = 0.8, Multistrike = 1, Mastery = 1.13, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.05, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.25, RangedProc = E,
				DPS = 1, Damage = 1
			}
		},
		["PRIEST"] = {
			["None"] = {
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 0.26, Spirit = 1,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 2.75, SpellPenetration = E, Haste = 2, Mp5 = 4,
				AttackPower = E, ArmorPenetration = E, Crit = E, SpellCrit = 1.6, Hit = E, SpellHit = 1.95,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 1.7, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.33, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = 0.01
			},
			["Discipline"] = {
				Strength = E, Agility = E, Stamina = E, Intellect = 0.26, Spirit = 1,
				Armor = 0.0001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 0.8, SpellPenetration = E, Haste = 1, Mp5 = 4,
				AttackPower = E, ArmorPenetration = E, Crit = E, SpellCrit = 0.25, Hit = E, SpellHit = E,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 0.5, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.33, DamageProc = 0.1, DamageSpellProc = 0.1, MeleeProc = E, RangedProc = E,
				DPS = 0.01
			},
			["Holy"] = {
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 0.26, Spirit = 1.8,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 0.7, SpellPenetration = E, Haste = 0.47, Mp5 = 4,
				AttackPower = E, ArmorPenetration = E, Crit = E, SpellCrit = 0.47, Hit = E, SpellHit = E,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 0.36, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.33, DamageProc = 0.1, DamageSpellProc = 0.1, MeleeProc = E, RangedProc = E,
				DPS = 0.01
			},
			["Shadow"] = {
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 0.26, Spirit = 1,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1, SpellPenetration = E, Haste = 1, Mp5 = 3,
				AttackPower = E, ArmorPenetration = E, Crit = E, SpellCrit = 1, Hit = E, SpellHit = 1,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 1, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.1, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = 0.01
			}
		},
		["ROGUE"] = {
			["None"] = {
				weapons = "dagger and any",
				Strength = E, Agility = 1.1, Stamina = 0.05, Intellect = E, Spirit = E,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.05, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 1.1, SpellCrit = E, Hit = 1.75, SpellHit = E,
				Expertise = 1.85, Versatility = 0.8, Multistrike = 1, Mastery = 1.5, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 3.075
			},
			["Assassination"] = {
				weapons = "dagger and any",
				Strength = E, Agility = 1.1, Stamina = 0.05, Intellect = E, Spirit = E,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.05, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 1.1, SpellCrit = E, Hit = 1.75, SpellHit = E,
				Expertise = 1.1, Versatility = 0.8, Multistrike = 1, Mastery = 1.3, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 2
			},
			["Outlaw"] = {
				weapons = "dual wield",
				Strength = E, Agility = 1.1, Stamina = 0.05, Intellect = E, Spirit = E,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.05, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 1.1, SpellCrit = E, Hit = 1.75, SpellHit = E,
				Expertise = 1.85, Versatility = 0.8, Multistrike = 1, Mastery = 1.5, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 3.075
			},
			["Combat"] = {
				weapons = "dual wield",
				Strength = E, Agility = 1.1, Stamina = 0.05, Intellect = E, Spirit = E,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.05, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 1.1, SpellCrit = E, Hit = 1.75, SpellHit = E,
				Expertise = 1.85, Versatility = 0.8, Multistrike = 1, Mastery = 1.5, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 3.075
			},
			["Subtlety"] = {
				weapons = "dagger and any",
				Strength = 0.3, Agility = 1.1, Stamina = 0.2, Intellect = E, Spirit = E,
				Armor = 0.001, Dodge = 0.1, Parry = 0.1, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.5, Mp5 = E,
				AttackPower = 0.4, ArmorPenetration = E, Crit = 1.1, SpellCrit = E, Hit = 0.6, SpellHit = E,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 0.9, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 2
			}
		},
		["SHAMAN"] = {
			["None"] = {
				Strength = E, Agility = 1, Stamina = 0.05, Intellect = 0.26, Spirit = 1,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1, SpellPenetration = 1, Haste = 1, Mp5 = E,
				AttackPower = 1, ArmorPenetration = 1, Crit = 1.11, SpellCrit = 1.11, Hit = 2.7, SpellHit = 2.7,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 1.62, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = 0.33, RangedProc = E,
				DPS = 1.2, Damage = 0.8
			},
			["Elemental"] = {
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 0.26, Spirit = 1,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 0.6, SpellPenetration = 0.1, Haste = 0.9, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = 0.9, SpellCrit = 0.9, Hit = E, SpellHit = E,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 1, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = 0.13333, Damage = 0.06667
			},
			["Enhancement"] = {
				weapons = "dual wield",
				Strength = E, Agility = 1.05, Stamina = 0.1, Intellect = E, Spirit = 1,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.95, Mp5 = E,
				AttackPower = 1, ArmorPenetration = 0.4, Crit = 1, SpellCrit = 1, Hit = 0.8, SpellHit = 0.8,
				Expertise = 0.3, Versatility = 0.8, Multistrike = 0.95, Mastery = 1, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 1.2, Damage = 0.8
			},
			["Restoration"] = {
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 0.26, Spirit = 1,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 0.75, SpellPenetration = E, Haste = 0.6, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = 0.4, SpellCrit = 0.4, Hit = E, SpellHit = E,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 0.55, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 0.33, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 0.01
			}
		},
		["WARLOCK"] = {
			["None"] = {
				Strength = E, Agility = E, Stamina = 0.4, Intellect = 0.2, Spirit = 0.7,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1, SpellPenetration = 0.05, Haste = 2.32, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = E, SpellCrit = 4, Hit = E, SpellHit = 7,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 1.24, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = 0.01
			},
			["Affliction"] = {
				Strength = E, Agility = E, Stamina = 0.4, Intellect = 0.2, Spirit = 0.7,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1, SpellPenetration = 0.05, Haste = 2.32, Mp5 = 1.5,
				AttackPower = E, ArmorPenetration = E, Crit = E, SpellCrit = 4, Hit = E, SpellHit = 7,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 1.24, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = 0.01
			},
			["Demonology"] = {
				Strength = E, Agility = E, Stamina = 0.4, Intellect = 0.2, Spirit = 0.7,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1, SpellPenetration = 0.05, Haste = 2.37, Mp5 = 1.5,
				AttackPower = E, ArmorPenetration = E, Crit = E, SpellCrit = 4, Hit = E, SpellHit = 7,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 2.57, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = 0.01
			},
			["Destruction"] = {
				Strength = E, Agility = E, Stamina = 0.4, Intellect = 0.2, Spirit = 0.7,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1, SpellPenetration = 0.05, Haste = 2.08, Mp5 = 1.5,
				AttackPower = E, ArmorPenetration = E, Crit = E, SpellCrit = 6, Hit = E, SpellHit = 7,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 1.4, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = 0.33, MeleeProc = E, RangedProc = E,
				DPS = 0.01
			}
		},
		["WARRIOR"] = {
			["None"] = {
				Strength = 2.02, Agility = 0.5, Stamina = 0.05, Intellect = E, Spirit = E,
				Armor = 0.001, Dodge = E, Parry = E, Block = 0.5, Defense = 4,
				SpellPower = E, SpellPenetration = E, Haste = 0.8, Mp5 = E,
				AttackPower = 0.88, ArmorPenetration = E, Crit = 1.34, SpellCrit = E, Hit = 2, SpellHit = E,
				Expertise = 1.46, Versatility = 0.8, Multistrike = 1, Mastery = 0.9, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 1.33333, Damage = 0.66667
			},
			["Arms"] = {
				weapons = "2h",
				Strength = 2.02, Agility = 0.5, Stamina = 0.05, Intellect = E, Spirit = E,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.8, Mp5 = E,
				AttackPower = 0.88, ArmorPenetration = E, Crit = 1.34, SpellCrit = E, Hit = 2, SpellHit = E,
				Expertise = 1.46, Versatility = 0.8, Multistrike = 1, Mastery = 0.9, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 1, Damage = 1
			},
			["Fury"] = {
				weapons = ((TOC_VERSION_CURRENT >= TOC_VERSION_WOTLK) and "2hDW" or "dual wield"),
				Strength = 2.98, Agility = 0.5, Stamina = 0.05, Intellect = E, Spirit = E,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.37, Mp5 = E,
				AttackPower = 1.36, ArmorPenetration = E, Crit = 1.98, SpellCrit = E, Hit = 2.47, SpellHit = E,
				Expertise = 2.47, Versatility = 0.8, Multistrike = 1, Mastery = 1.57, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 1.2, Damage = 0.8
			},
			["Protection"] = {
				weapons = "weapon and shield",
				Strength = 1.2, Agility = 0.5, Stamina = 1.5, Intellect = E, Spirit = E,
				Armor = 0.13, Dodge = 1, Parry = 1.03, Block = 0.5, Defense = 4,
				SpellPower = E, SpellPenetration = E, Haste = E, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = 0.4, SpellCrit = E, Hit = 0.02, SpellHit = E,
				Expertise = 0.04, Versatility = 0.8, Multistrike = 1, Mastery = 1, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 0.33, DamageSpellProc = E, MeleeProc = 0.33, RangedProc = E,
				DPS = 1.33333, Damage = 0.66667
			}
		}
	}
else
	JimJimGearDefaultWeights = {
		["DEATHKNIGHT"] = {
			["None"] = {
				Strength = 1.05, Agility = E, Stamina = 0.5, Intellect = E, Spirit = E,
				Armor = 1, Dodge = 0.5, Parry = 0.5, Block = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.8, Mp5 = E,
				AttackPower = 1, ArmorPenetration = 0.005, Crit = 1, Hit = 0.15,
				Expertise = 0.3, Versatility = 0.8, Multistrike = 1, Mastery = 1, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 2
			},
			["Blood"] = {
				weapons = "2h",
				Strength = 1.05, Agility = E, Stamina = 0.5, Intellect = E, Spirit = E,
				Armor = 1, Dodge = 0.5, Parry = 0.5, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.8, Mp5 = E,
				AttackPower = 1, ArmorPenetration = 0.005, Crit = 1, Hit = 0.15,
				Expertise = 0.3, Versatility = 0.8, Multistrike = 1, Mastery = 1, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 2
			},
			["Frost"] = {
				weapons = "dual wield",
				Strength = 1.05, Agility = E, Stamina = 0.05, Intellect = E, Spirit = E,
				Armor = 1, Dodge = 0.5, Parry = 0.5, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.22, Mp5 = E,
				AttackPower = 1, ArmorPenetration = 0.005, Crit = 1, Hit = 0.15,
				Expertise = 0.3, Versatility = 0.8, Multistrike = 1, Mastery = 1, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 2
			},
			["Unholy"] = {
				weapons = "2h",
				Strength = 1.05, Agility = E, Stamina = 0.05, Intellect = E, Spirit = E,
				Armor = 1, Dodge = 0.5, Parry = 0.5, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.8, Mp5 = E,
				AttackPower = 1, ArmorPenetration = 0.005, Crit = 1, Hit = 0.15,
				Expertise = 0.3, Versatility = 0.8, Multistrike = 1, Mastery = 1, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 2
			}
		},
		["DEMONHUNTER"] = {
			["None"] = {
				Strength = E, Agility = 1.1, Stamina = 0.05, Intellect = E, Spirit = E,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.05, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 1.1, Hit = 1.75,
				Expertise = 1.85, Versatility = 0.8, Multistrike = 1, Mastery = 1.5, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 1, DamageSpellProc = E, MeleeProc = 1, RangedProc = E,
				DPS = 3.075
			},
			["Havoc"] = {
				weapons = "dual wield",
				Strength = E, Agility = 1.1, Stamina = 0.05, Intellect = E, Spirit = E,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.05, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 1.1, Hit = 1.75,
				Expertise = 1.85, Versatility = 0.8, Multistrike = 1, Mastery = 1.5, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 1, DamageSpellProc = E, MeleeProc = 1, RangedProc = E,
				DPS = 3.075
			},
			["Vengeance"] = {
				weapons = "dual wield",
				Strength = E, Agility = 1.05, Stamina = 1, Intellect = E, Spirit = E,
				Armor = 0.8, Dodge = 0.4, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.8, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 1.1, Hit = 0.3,
				Expertise = 0.4, Versatility = 0.8, Multistrike = 1, Mastery = 1, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 1, DamageSpellProc = E, MeleeProc = 1, RangedProc = E,
				DPS = 2
			},
			["Devourer"] = {
				weapons = "dual wield",
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 1.05, Spirit = E,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1, SpellPenetration = E, Haste = 1.5, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = 1.1, SpellCrit = 1.1, Hit = 1.75, SpellHit = 1.75,
				Expertise = 1.85, Versatility = 0.8, Multistrike = 1, Mastery = 1.5, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 1, DamageSpellProc = 0.9, MeleeProc = 1, RangedProc = E,
				DPS = E
			}
		},
		["DRUID"] = {
			["None"] = {
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 1, Spirit = 0.5,
				Armor = 0.001, Dodge = E, Parry = E, Block = E,
				SpellPower = 0.5, SpellPenetration = E, Haste = 0.5, Mp5 = 0.05,
				AttackPower = E, ArmorPenetration = E, Crit = 0.9, Hit = 0.9,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 1.45, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 1, DamageProc = 1, DamageSpellProc = 1, MeleeProc = E, RangedProc = E,
				DPS = 1
			},
			["Balance"] = {
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 1, Spirit = 0.1,
				Armor = 0.001, Dodge = E, Parry = E, Block = E,
				SpellPower = 0.8, SpellPenetration = 0.1, Haste = 0.8, Mp5 = 0.01,
				AttackPower = E, ArmorPenetration = E, Crit = 0.4, Hit = 0.05,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 0.6, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 1.0, DamageSpellProc = 1.0, MeleeProc = E, RangedProc = E,
				DPS = 0.01
			},
			["Feral"] = {
				Strength = E, Agility = 1.05, Stamina = 1, Intellect = E, Spirit = E,
				Armor = 0.8, Dodge = 0.4, Parry = E, Block = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.8, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 1.1, Hit = 0.3,
				Expertise = 0.4, Versatility = 0.8, Multistrike = 1, Mastery = 1, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 1, DamageSpellProc = E, MeleeProc = 1, RangedProc = E,
				DPS = 0.8
			},
			["Feral Combat"] = { -- Cataclysm Classic spec name
				Strength = E, Agility = 1.05, Stamina = 1, Intellect = E, Spirit = E,
				Armor = 0.8, Dodge = 0.4, Parry = E, Block = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.8, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 1.1, Hit = 0.3,
				Expertise = 0.4, Versatility = 0.8, Multistrike = 1, Mastery = 1, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 1, DamageSpellProc = E, MeleeProc = 1, RangedProc = E,
				DPS = 0.8
			},
			["Guardian"] = {
				Strength = E, Agility = 1.05, Stamina = 1, Intellect = E, Spirit = E,
				Armor = 0.8, Dodge = 0.4, Parry = E, Block = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.8, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 1.1, Hit = 0.3,
				Expertise = 0.4, Versatility = 0.8, Multistrike = 1, Mastery = 1, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 1, DamageSpellProc = E, MeleeProc = 1, RangedProc = E,
				DPS = 0.8
			},
			["Restoration"] = {
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 1, Spirit = 0.60,
				Armor = 0.001, Dodge = E, Parry = E, Block = E,
				SpellPower = 0.85, SpellPenetration = E, Haste = 0.8, Mp5 = 0.05,
				AttackPower = E, ArmorPenetration = E, Crit = 0.6, Hit = E,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 0.65, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 1, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 0.01
			}
		},
		["EVOKER"] = {
			["None"] = {
				Strength = E, Agility = E, Stamina = E, Intellect = 4.14, Spirit = E,
				Armor = E, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 3.47, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = 2.65, Hit = E,
				Expertise = E, Versatility = 2.89, Multistrike = E, Mastery = 0.24, ExperienceGained = E,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = E
			},
			["Devastation"] = {
				Strength = E, Agility = E, Stamina = E, Intellect = 4.14, Spirit = E,
				Armor = E, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 3.47, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = 2.65, Hit = E,
				Expertise = E, Versatility = 2.89, Multistrike = E, Mastery = 0.24, ExperienceGained = E,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = E
			},
			["Preservation"] = {
				Strength = E, Agility = E, Stamina = E, Intellect = 4.14, Spirit = E,
				Armor = E, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 3.47, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = 2.65, Hit = E,
				Expertise = E, Versatility = 2.89, Multistrike = E, Mastery = 0.24, ExperienceGained = E,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = E
			},
			["Augmentation"] = {
				Strength = E, Agility = E, Stamina = E, Intellect = 4.14, Spirit = E,
				Armor = E, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 3.47, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = 2.65, Hit = E,
				Expertise = E, Versatility = 2.89, Multistrike = E, Mastery = 0.24, ExperienceGained = E,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = E
			}
		},
		["HUNTER"] = {
			["None"] = {
				weapons = "ranged",
				Strength = 0.5, Agility = 1.05, Stamina = 0.1, Intellect = E, Spirit = E,
				Armor = 0.0001, Dodge = E, Parry = E, Block = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.8, Mp5 = E,
				AttackPower = 1, ArmorPenetration = 0.8, Crit = 0.8, Hit = 0.4,
				Expertise = 0.1, Versatility = 0.8, Multistrike = 1, Mastery = E, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 1.0, DamageSpellProc = E, MeleeProc = E, RangedProc = 1,
				DPS = 2
			},
			["Beast Mastery"] = {
				weapons = "ranged",
				Strength = 0.5, Agility = 1.05, Stamina = 0.1, Intellect = E, Spirit = E,
				Armor = 0.0001, Dodge = E, Parry = E, Block = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.9, Mp5 = E,
				AttackPower = 1, ArmorPenetration = 0.8, Crit = 1.1, Hit = 0.4,
				Expertise = 0.1, Versatility = 0.8, Multistrike = 1, Mastery = 1.5, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 1.0, DamageSpellProc = E, MeleeProc = E, RangedProc = 1,
				DPS = 2
			},
			["Marksmanship"] = {
				weapons = "ranged",
				Strength = E, Agility = 1.05, Stamina = 0.05, Intellect = E, Spirit = E,
				Armor = 0.005, Dodge = E, Parry = E, Block = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.61, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 1.66, Hit = 3.49,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 1.38, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 1, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 2
			},
			["Survival"] = {
				Strength = E, Agility = 1.05, Stamina = 0.05, Intellect = E, Spirit = E,
				Armor = 0.005, Dodge = E, Parry = E, Block = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.33, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 1.37, Hit = 3.19,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 1.27, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 2
			}
		},
		["MAGE"] = {
			["None"] = {
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 5.16, Spirit = 0.05,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 2.8, SpellPenetration = 0.005, Haste = 1.28, Mp5 = .005,
				AttackPower = E, ArmorPenetration = E, Crit = 1.34, Hit = 3.21,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 1.4, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 0.01
			},
			["Arcane"] = {
				Strength = E, Agility = E, Stamina = 0.01, Intellect = 1, Spirit = E,
				Armor = 0.0001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 0.6, SpellPenetration = 0.2, Haste = 0.5, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = 0.9, Hit = 0.7,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 0.9, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 1, DamageSpellProc = 1, MeleeProc = E, RangedProc = E,
				DPS = 0.01
			},
			["Fire"] = {
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 1, Spirit = 0.05,
				Armor = 0.0001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 0.8, SpellPenetration = E, Haste = 0.8, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = 1.2, Hit = E,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 0.9, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 1, DamageSpellProc = 1, MeleeProc = E, RangedProc = E,
				DPS = 0.01
			},
			["Frost"] = {
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 1, Spirit = 0.05,
				Armor = 0.0001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 0.9, SpellPenetration = 0.3, Haste = 0.8, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = 0.8, Hit = 0.7,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 0.9, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 1, DamageSpellProc = 1, MeleeProc = E, RangedProc = E,
				DPS = 0.01
			}
		},
		["MONK"] = {
			["None"] = {
				Strength = E, Agility = 1.1, Stamina = 0.05, Intellect = E, Spirit = E,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.05, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 1.1, Hit = 1.75,
				Expertise = 1.85, Versatility = 0.8, Multistrike = 1, Mastery = 1.5, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 1, DamageSpellProc = E, MeleeProc = 1, RangedProc = E,
				DPS = 3.075
			},
			["Brewmaster"] = {
				weapons = "2h",
				Strength = E, Agility = 1.05, Stamina = 1, Intellect = E, Spirit = E,
				Armor = 0.8, Dodge = 0.4, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.8, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 1.1, Hit = 0.3,
				Expertise = 0.4, Versatility = 0.8, Multistrike = 1, Mastery = 1, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 1, DamageSpellProc = E, MeleeProc = 1, RangedProc = E,
				DPS = 2
			},
			["Windwalker"] = {
				weapons = "dual wield",
				Strength = E, Agility = 1.1, Stamina = 0.05, Intellect = E, Spirit = E,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.05, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 1.1, Hit = 1.75,
				Expertise = 1.85, Versatility = 0.8, Multistrike = 1, Mastery = 1.5, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 1, DamageSpellProc = E, MeleeProc = 1, RangedProc = E,
				DPS = 3.075
			},
			["Mistweaver"] = {
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 1, Spirit = 0.60,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 0.85, SpellPenetration = E, Haste = 0.8, Mp5 = 0.05,
				AttackPower = E, ArmorPenetration = E, Crit = 0.6, Hit = E,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 0.65, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 1, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 1
			}
		},
		["PALADIN"] = {
			["None"] = {
				Strength = 2.33, Agility = E, Stamina = 0.05, Intellect = E, Spirit = E,
				Armor = 0.001, Dodge = E, Parry = E, Block = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.79, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 0.98, Hit = 1.77,
				Expertise = 1.3, Versatility = 0.8, Multistrike = 1, Mastery = 1.13, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 2
			},
			["Holy"] = {
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 0.8, Spirit = 0.9,
				Armor = 0.001, Dodge = E, Parry = E, Block = E,
				SpellPower = 0.7, SpellPenetration = E, Haste = 0.8, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = 1, Hit = E,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 0.3, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 1, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 0.01
			},
			["Protection"] = {
				weapons = "weapon and shield",
				Strength = 1, Agility = 0.3, Stamina = 0.65, Intellect = 0.05, Spirit = E,
				Armor = 0.05, Dodge = 0.8, Parry = 0.75, Block = 0.8, SpellPower = 0.05,
				AttackPower = 0.4, Haste = 0.5, ArmorPenetration = 0.1,
				Crit = 0.25, Hit = E, Expertise = 0.2, Versatility = 0.8, Multistrike = 1, Mastery = 0.05, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				MeleeProc = 1.0, SpellProc = 0.5, DamageProc = 1.0,
				DPS = 2
			},
			["Retribution"] = {
				weapons = "2h",
				Strength = 2.33, Agility = E, Stamina = 0.05, Intellect = E, Spirit = E,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.79, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 0.98, Hit = 1.77,
				Expertise = 1.3, Versatility = 0.8, Multistrike = 1, Mastery = 1.13, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 2
			}
		},
		["PRIEST"] = {
			["None"] = {
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 1, Spirit = 1,
				Armor = 0.001, Dodge = E, Parry = E, Block = E,
				SpellPower = 2.75, SpellPenetration = E, Haste = 2, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = 1.6, Hit = 1.95,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 1.7, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 0.01
			},
			["Discipline"] = {
				Strength = E, Agility = E, Stamina = E, Intellect = 1, Spirit = 1,
				Armor = 0.0001, Dodge = E, Parry = E, Block = E,
				SpellPower = 0.8, SpellPenetration = E, Haste = 1, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = 0.25, Hit = E,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 0.5, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 1.0, DamageProc = 0.5, DamageSpellProc = 0.5, MeleeProc = E, RangedProc = E,
				DPS = 0.01
			},
			["Holy"] = {
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 1, Spirit = 1,
				Armor = 0.001, Dodge = E, Parry = E, Block = E,
				SpellPower = 1, SpellPenetration = E, Haste = 0.47, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = 0.47, Hit = E,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 0.36, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = 1, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 0.01
			},
			["Shadow"] = {
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 1, Spirit = 0.1,
				Armor = 0.001, Dodge = E, Parry = E, Block = E,
				SpellPower = 1, SpellPenetration = E, Haste = 1, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = 1, Hit = E,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 1, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 0.01
			}
		},
		["ROGUE"] = {
			["None"] = {
				weapons = "dual wield",
				Strength = E, Agility = 1.1, Stamina = 0.05, Intellect = E, Spirit = E,
				Armor = 0.001, Dodge = E, Parry = E, Block = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.05, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 1.1, Hit = 1.75,
				Expertise = 1.85, Versatility = 0.8, Multistrike = 1, Mastery = 1.5, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 3.075
			},
			["Assassination"] = {
				weapons = "dagger",
				Strength = E, Agility = 1.1, Stamina = 0.05, Intellect = E, Spirit = E,
				Armor = 0.001, Dodge = E, Parry = E, Block = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.05, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 1.1, Hit = 1.75,
				Expertise = 1.1, Versatility = 0.8, Multistrike = 1, Mastery = 1.3, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 2
			},
			["Outlaw"] = {
				weapons = "dual wield",
				Strength = E, Agility = 1.1, Stamina = 0.05, Intellect = E, Spirit = E,
				Armor = 0.001, Dodge = E, Parry = E, Block = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.05, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 1.1, Hit = 1.75,
				Expertise = 1.85, Versatility = 0.8, Multistrike = 1, Mastery = 1.5, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 3.075
			},
			["Combat"] = {
				weapons = "dual wield",
				Strength = E, Agility = 1.1, Stamina = 0.05, Intellect = E, Spirit = E,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.05, Mp5 = E,
				AttackPower = 1, ArmorPenetration = E, Crit = 1.1, Hit = 1.75,
				Expertise = 1.85, Versatility = 0.8, Multistrike = 1, Mastery = 1.5, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 3.075
			},
			["Subtlety"] = {
				weapons = "dagger and any",
				Strength = 0.3, Agility = 1.1, Stamina = 0.2, Intellect = E, Spirit = E,
				Armor = 0.001, Dodge = 0.1, Parry = 0.1, Block = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.5, Mp5 = E,
				AttackPower = 0.4, ArmorPenetration = E, Crit = 1.1, Hit = 0.6,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 0.9, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 1, DamageSpellProc = E, MeleeProc = 1, RangedProc = E,
				DPS = 2
			}
		},
		["SHAMAN"] = {
			["None"] = {
				Strength = E, Agility = 1, Stamina = 0.05, Intellect = 1, Spirit = E,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 1, SpellPenetration = 1, Haste = 1, Mp5 = E,
				AttackPower = 1, ArmorPenetration = 1, Crit = 1.11, Hit = 2.7,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 1.62, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 2
			},
			["Elemental"] = {
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 1, Spirit = 1,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 0.6, SpellPenetration = 0.1, Haste = 0.9, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = 0.9, Hit = E,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 1, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 1, DamageSpellProc = 1, MeleeProc = E, RangedProc = E,
				DPS = 2
			},
			["Enhancement"] = {
				weapons = "dual wield",
				Strength = E, Agility = 1.05, Stamina = 0.1, Intellect = E, Spirit = E,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.95, Mp5 = E,
				AttackPower = 1, ArmorPenetration = 0.4, Crit = 1, Hit = 0.8,
				Expertise = 0.3, Versatility = 0.8, Multistrike = 0.95, Mastery = 1, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = 1, DamageSpellProc = E, MeleeProc = 1, RangedProc = E,
				DPS = 2
			},
			["Restoration"] = {
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 1, Spirit = 0.65,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 0.75, SpellPenetration = E, Haste = 0.6, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = 0.4, Hit = E,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 0.55, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 0.01
			}
		},
		["WARLOCK"] = {
			["None"] = {
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 3.68, Spirit = 0.005,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 2.81, SpellPenetration = 0.05, Haste = 2.32, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = 1.79, Hit = 2.78,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 1.24, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 0.01
			},
			["Affliction"] = {
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 3.68, Spirit = 0.005,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 2.81, SpellPenetration = 0.05, Haste = 2.32, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = 1.79, Hit = 2.78,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 1.24, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 0.01
			},
			["Demonology"] = {
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 3.79, Spirit = 0.005,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 2.91, SpellPenetration = 0.05, Haste = 2.37, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = 1.95, Hit = 3.74,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 2.57, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 0.01
			},
			["Destruction"] = {
				Strength = E, Agility = E, Stamina = 0.05, Intellect = 3.3, Spirit = 0.005,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = 2.62, SpellPenetration = 0.05, Haste = 2.08, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = 1.4, Hit = 2.83,
				Expertise = E, Versatility = 0.8, Multistrike = 1, Mastery = 1.4, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 0.01
			}
		},
		["WARRIOR"] = {
			["None"] = {
				Strength = 2.02, Agility = E, Stamina = 0.05, Intellect = E, Spirit = E,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.8, Mp5 = E,
				AttackPower = 0.88, ArmorPenetration = E, Crit = 1.34, Hit = 2,
				Expertise = 1.46, Versatility = 0.8, Multistrike = 1, Mastery = 0.9, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 2
			},
			["Arms"] = {
				weapons = "2h",
				Strength = 2.02, Agility = E, Stamina = 0.05, Intellect = E, Spirit = E,
				Armor = 0.001, Dodge = E, Parry = E, Block = E, Defense = E,
				SpellPower = E, SpellPenetration = E, Haste = 0.8, Mp5 = E,
				AttackPower = 0.88, ArmorPenetration = E, Crit = 1.34, Hit = 2,
				Expertise = 1.46, Versatility = 0.8, Multistrike = 1, Mastery = 0.9, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 2
			},
			["Fury"] = {
				weapons = "2hDW",
				Strength = 2.98, Agility = E, Stamina = 0.05, Intellect = E, Spirit = E,
				Armor = 0.001, Dodge = E, Parry = E, Block = E,
				SpellPower = E, SpellPenetration = E, Haste = 1.37, Mp5 = E,
				AttackPower = 1.36, ArmorPenetration = E, Crit = 1.98, Hit = 2.47,
				Expertise = 2.47, Versatility = 0.8, Multistrike = 1, Mastery = 1.57, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 2
			},
			["Protection"] = {
				weapons = "weapon and shield",
				Strength = 1.2, Agility = E, Stamina = 1.5, Intellect = E, Spirit = E,
				Armor = 0.16, Dodge = 1, Parry = 1.03, Block = E,
				SpellPower = E, SpellPenetration = E, Haste = E, Mp5 = E,
				AttackPower = E, ArmorPenetration = E, Crit = 0.4, Hit = 0.02,
				Expertise = 0.04, Versatility = 0.8, Multistrike = 1, Mastery = 1, ExperienceGained = 100,
				RedSockets = E, YellowSockets = E, BlueSockets = E, MetaSockets = E,
				HealingProc = E, DamageProc = E, DamageSpellProc = E, MeleeProc = E, RangedProc = E,
				DPS = 2
			}
		}
	}
end

JimJimGearOverrideSpecs = {
	{
		["label"] = JimJimGearClassList["DEATHKNIGHT"],
		["subLabels"] = {"None", "Blood", "Frost", "Unholy"}
	},
	{
		["label"] = JimJimGearClassList["DEMONHUNTER"],
		["subLabels"] = {"None", "Havoc", "Vengeance", "Devourer"}
	},
	{
		["label"] = JimJimGearClassList["DRUID"],
		["subLabels"] = {"None", "Balance", "Feral", "Guardian", "Restoration"}
	},
	{
		["label"] = JimJimGearClassList["EVOKER"],
		["subLabels"] = {"None", "Devastation", "Preservation", "Augmentation"}
	},
	{
		["label"] = JimJimGearClassList["HUNTER"],
		["subLabels"] = {"None", "Beast Mastery", "Marksmanship", "Survival"}
	},
	{
		["label"] = JimJimGearClassList["MAGE"],
		["subLabels"] = {"None", "Arcane", "Fire", "Frost"}
	},
	{
		["label"] = JimJimGearClassList["MONK"],
		["subLabels"] = {"None", "Brewmaster", "Mistweaver", "Windwalker"}
	},
	{
		["label"] = JimJimGearClassList["PALADIN"],
		["subLabels"] = {"None", "Holy", "Protection", "Retribution"}
	},
	{
		["label"] = JimJimGearClassList["PRIEST"],
		["subLabels"] = {"None", "Discipline", "Holy", "Shadow"}
	},
	{
		["label"] = JimJimGearClassList["ROGUE"],
		["subLabels"] = {"None", "Assassination", "Combat", "Outlaw", "Subtlety"}
	},
	{
		["label"] = JimJimGearClassList["SHAMAN"],
		["subLabels"] = {"None", "Enhancement", "Elemental", "Restoration"}
	},
	{
		["label"] = JimJimGearClassList["WARLOCK"],
		["subLabels"] = {"None", "Affliction", "Demonology", "Destruction"}
	},
	{
		["label"] = JimJimGearClassList["WARRIOR"],
		["subLabels"] = {"None", "Arms", "Fury", "Protection"}
	}
}

function JimJimGearGetOverrideSpecs()
	local overrideSpecs = {}
	local classOrder = {}
	for k in pairs(JimJimGearDefaultWeights) do
		table.insert(classOrder, k)
	end
	table.sort(classOrder)

	for _, className in ipairs(classOrder) do
		local localizedClassName = JimJimGearClassList[className]
		if localizedClassName ~= nil then
			local specOrder = {}
			for l in pairs(JimJimGearDefaultWeights[className]) do
				table.insert(specOrder, l)
			end
			table.sort(specOrder, function(a, b)
				if a == 'None' then
					return true
				elseif b == 'None' then
					return false
				else
					return a < b
				end
			end)
			table.insert(overrideSpecs, {
				["label"] = localizedClassName,
				["subLabels"] = specOrder
			})
		end
	end
	JimJimGearOverrideSpecs = overrideSpecs
	return JimJimGearOverrideSpecs
end

function JimJimGearGetClassAndSpec()
	local localizedClass, class, spec, classID

	-- Override가 켜져 있고 저장된 OverrideSpec 이 있으면 거기서 먼저 시도
	if JimJimGearDB.Override and JimJimGearDB.OverrideSpec then
		-- "죽음의 기사: Blood" / "악마사냥꾼: Havoc" 같은 형식 가정
		local overrideLocalizedClass, overrideSpec = string.match(JimJimGearDB.OverrideSpec, "(.+): ?(.+)")
		if overrideLocalizedClass and overrideSpec then
			-- 로컬 직업명 -> 영문 직업 토큰 (예: "악마사냥꾼" -> "DEMONHUNTER")
			local overrideClassToken = JimJimGearReverseClassList[overrideLocalizedClass]
			if overrideClassToken and JimJimGearReverseClassIDList[overrideClassToken] then
				localizedClass = overrideLocalizedClass
				class        = overrideClassToken
				spec         = overrideSpec
				classID      = JimJimGearReverseClassIDList[overrideClassToken].id
			end
		end
	end

	-- 위에서 제대로 못 구했으면 실제 캐릭 정보로 fallback
	if (localizedClass == nil) or (class == nil) or (spec == nil) or (classID == nil) then
		localizedClass, class, spec, classID = JimJimGearDetectClassAndSpec()
	end

	return localizedClass, class, spec, classID
end


function JimJimGearDetectClassAndSpec()
	local localizedClass, class, spec, classID
	class, classID = UnitClassBase("player")
	localizedClass = JimJimGearClassIDList[classID].localizedName
	spec = JimJimGearDetectSpec()
	return localizedClass, class, spec, classID
end

function JimJimGearSetStatWeights()
	local localizedClass, class, spec = JimJimGearGetClassAndSpec()
	local weightTable = (JimJimGearDB and JimJimGearDB.PvPMode and JimJimGearPvPWeights) or JimJimGearDefaultWeights
	JimJimGearCurrentWeighting = (weightTable[class] and weightTable[class][spec]) or (JimJimGearDefaultWeights[class] and JimJimGearDefaultWeights[class][spec]) or nil
	weapons = JimJimGearCurrentWeighting and (JimJimGearCurrentWeighting.weapons or "any") or "any"
	if (not JimJimGearCurrentWeighting) then
		if (not (JimJimGearDB.UsePawn and PawnIsReady and PawnIsReady())) then
			JimJimGearPrint("JimJimGear: No weighting set for "..RAID_CLASS_COLORS[class]:WrapTextInColorCode(spec.." "..localizedClass)..".", 0)
		end
		return
	end
	if (IS_WOW_FOREVER or TOC_VERSION_CURRENT >= TOC_VERSION_WOTLK) and (not (JimJimGearDB.UsePawn and PawnIsReady and PawnIsReady())) then
		JimJimGearCurrentWeighting.Crit = math.max(JimJimGearCurrentWeighting.Crit or 0, JimJimGearCurrentWeighting.SpellCrit or 0)
		if IS_WOW_FOREVER then
			-- WoW Forever combines melee, ranged and spell hit on gear
			JimJimGearCurrentWeighting.Hit = math.max(JimJimGearCurrentWeighting.Hit or 0, JimJimGearCurrentWeighting.SpellHit or 0)
		end
	end
end

local function newCheckbox(dbname, label, description, onClick, optionsMenu)
	local check = CreateFrame("CheckButton", "JimJimGear"..dbname.."CheckButton", optionsMenu, "InterfaceOptionsCheckButtonTemplate")
	check:SetScript("OnClick", function(self)
		local tick = self:GetChecked()
		onClick(self, tick and true or false)
		if tick then
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		else
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
		end
	end)
	check.label = _G[check:GetName().."Text"]
	check.label:SetText(label)
	check.tooltipText = label
	check:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_NONE")
		GameTooltip:SetPoint("BOTTOMLEFT", self, "TOPLEFT")
		GameTooltip:AddLine(label,NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b,true)
		GameTooltip:AddLine(description,HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b,true)
		GameTooltip:Show()
	end)
	check:SetScript("OnLeave", function() GameTooltip:Hide() end)
	check.tooltipRequirement = description
	return check
end

--all modern clients have the modern menu system (Blizzard_Menu); older clients only have UIDropDownMenu, which taints the default UI in Classic without TaintLess
local useModernDropdowns = (MenuUtil ~= nil) and (WowStyle1DropdownMixin ~= nil)

local function setDropdownText(dropdown, text)
	if useModernDropdowns then
		--OverrideText ignores nil, and it stops the menu from replacing the text with its own selection text
		dropdown:OverrideText(text or "")
	else
		UIDropDownMenu_SetText(dropdown, text)
	end
end

local function closeDropdownMenu(dropdown)
	if useModernDropdowns then
		dropdown:CloseMenu()
	else
		CloseDropDownMenus()
	end
end

--options window layout in pixels
local OPTIONS_TABS_TOP_OFFSET = -40 --below the "JimJimGear" title
local OPTIONS_TAB_HEIGHT = 32 --height of PanelTopTabButtonTemplate
local OPTIONS_CONTAINER_LEFT_OFFSET = 8
local OPTIONS_CONTAINER_RIGHT_MARGIN = 30 --room for the scroll bar
local OPTIONS_CONTAINER_BOTTOM_MARGIN = 16
local OPTIONS_PAGE_PADDING = 12
local OPTIONS_ROW_SPACING = 2
local OPTIONS_SECTION_SPACING = 12
local OPTIONS_SECTION_HEADER_HEIGHT = 20
local OPTIONS_BUTTON_SPACING = 10

---Creates the tabbed container of the options menu.  Each tab owns a page; rows are stacked
---vertically on their page and only the selected page is shown.
---@param optionsMenu table the scroll child of the options scroll frame
---@return table optionsTabs with GetPage(label), AddSectionHeader(page, label), AddRow(page, row, spacing, offsetX) and Finish()
local function newOptionsTabs(optionsMenu)
	local optionsTabs = { pages = {}, pagesByLabel = {} }
	local scrollFrame = optionsMenu:GetParent()

	--bordered container below the tab buttons; it is named because PanelTemplates finds the tabs of
	--clients without the "Tabs" parentArray (e.g. Classic Era) by the name "<container>Tab<index>"
	local container = CreateFrame("Frame", "JimJimGearOptionsTabContainer", optionsMenu, "BackdropTemplate")
	container:SetBackdrop({
		bgFile = "Interface/ChatFrame/ChatFrameBackground",
		edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
		tile = true, tileSize = 16, edgeSize = 14,
		insets = { left = 4, right = 4, top = 4, bottom = 4 },
	})
	container:SetBackdropColor(0.1, 0.1, 0.1, 0.3)
	container:SetBackdropBorderColor(0.5, 0.5, 0.5)
	container:SetPoint("TOPLEFT", optionsMenu, "TOPLEFT", OPTIONS_CONTAINER_LEFT_OFFSET, OPTIONS_TABS_TOP_OFFSET - OPTIONS_TAB_HEIGHT)

	--shows the page of the given tab index and resizes the container and scroll child to fit it
	local function selectTab(tabIndex)
		PanelTemplates_SetTab(container, tabIndex)
		for pageIndex, page in ipairs(optionsTabs.pages) do
			page:SetShown(pageIndex == tabIndex)
		end
		local pageHeight = optionsTabs.pages[tabIndex].height + OPTIONS_PAGE_PADDING
		container:SetHeight(pageHeight)
		optionsMenu:SetHeight(-OPTIONS_TABS_TOP_OFFSET + OPTIONS_TAB_HEIGHT + pageHeight + OPTIONS_CONTAINER_BOTTOM_MARGIN)
		scrollFrame:SetVerticalScroll(0)
	end

	---Returns the page for a tab label, creating the page and its tab button on first use.
	function optionsTabs:GetPage(label)
		if self.pagesByLabel[label] then return self.pagesByLabel[label] end
		local tabIndex = #self.pages + 1
		local page = CreateFrame("Frame", nil, container)
		page:SetAllPoints(container)
		page:Hide()
		page.height = OPTIONS_PAGE_PADDING
		local tab = CreateFrame("Button", container:GetName().."Tab"..tabIndex, container, "PanelTopTabButtonTemplate")
		tab:SetID(tabIndex)
		tab:SetText(label)
		tab:SetScript("OnClick", function(clickedTab)
			PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
			selectTab(clickedTab:GetID())
		end)
		if tabIndex == 1 then
			tab:SetPoint("BOTTOMLEFT", container, "TOPLEFT", 6, -2)
		end
		self.pages[tabIndex] = page
		self.pagesByLabel[label] = page
		return page
	end

	---Adds a row (checkbox, button, header) below the previous row of the page.
	function optionsTabs:AddRow(page, row, spacing, offsetX)
		spacing = page.lastRow and (spacing or OPTIONS_ROW_SPACING) or 0
		offsetX = offsetX or 0
		row:SetParent(page)
		row:ClearAllPoints()
		if page.lastRow then
			row:SetPoint("TOPLEFT", page.lastRow, "BOTTOMLEFT", offsetX, -spacing)
		else
			row:SetPoint("TOPLEFT", page, "TOPLEFT", OPTIONS_PAGE_PADDING + offsetX, -OPTIONS_PAGE_PADDING)
		end
		page.height = page.height + spacing + row:GetHeight()
		page.lastRow = row
	end

	---Adds a section header row to the page and remembers it as the page's current section.
	function optionsTabs:AddSectionHeader(page, label)
		local header = CreateFrame("Frame", nil, page)
		header:SetSize(300, OPTIONS_SECTION_HEADER_HEIGHT)
		local headerText = header:CreateFontString(nil, "ARTWORK", "GameFontNormal")
		headerText:SetPoint("BOTTOMLEFT", 4, 2)
		headerText:SetText(label)
		self:AddRow(page, header, OPTIONS_SECTION_SPACING)
		page.section = label
	end

	---Anchors the tab buttons, sizes the container to the scroll frame and shows the first tab.
	function optionsTabs:Finish()
		PanelTemplates_SetNumTabs(container, #self.pages)
		local function updateWidth()
			local width = math.max(scrollFrame:GetWidth() - OPTIONS_CONTAINER_RIGHT_MARGIN, 1)
			container:SetWidth(width)
			optionsMenu:SetWidth(width + OPTIONS_CONTAINER_LEFT_OFFSET)
		end
		scrollFrame:HookScript("OnSizeChanged", updateWidth)
		updateWidth()
		selectTab(1)
	end

	return optionsTabs
end

local function optionsSetup(optionsMenu)
	local i = 0
	local frame = {}
	frame[i] = optionsMenu:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	frame[i]:SetPoint("TOPLEFT", 8, -8)
	frame[i]:SetText("JimJimGear")
	local optionsTabs = newOptionsTabs(optionsMenu)

	--loop through options table to build our options menu programmatically
	for _, v in ipairs(JimJimGearOptions) do (function()
		if (not v["option"]) or ((v["shouldUse"] ~= nil) and (v["shouldUse"] == false)) then return end
		--manual iterator to be able to start from 0 and add another one outside the loop
		i = i + 1

		--function to run when toggling this option by clicking the checkbox
		_G["JimJimGearSimpleToggle"..v["option"]] = function(self, value)
			if v["cvar"] then
				SetCVar(v["cvar"], value and 1 or 0)
			end
			JimJimGearDB[v["option"]] = value
			JimJimGearPrint("JimJimGear: "..(JimJimGearDB[v["option"]] and v["toggleDescriptionTrue"] or v["toggleDescriptionFalse"]), 3)
			JimJimGearPrint("JimJimGear: JimJimGearDB."..v["option"].." is "..(JimJimGearDB[v["option"]] and "true" or "false")..".",3)
		end

		--function to run when toggling this option via command-line interface
		_G["JimJimGearToggle"..v["option"]] = function(force)
			if JimJimGearDB[v["option"]] == nil then return end
			if force ~= nil then
				JimJimGearDB[v["option"]] = force
			else
				JimJimGearDB[v["option"]] = (not JimJimGearDB[v["option"]])
			end
			if v["cvar"] then SetCVar(v["cvar"], force or (GetCVarBool(v["cvar"]) and 0 or 1)) end
			JimJimGearPrint("JimJimGear: "..(JimJimGearDB[v["option"]] and v["toggleDescriptionTrue"] or v["toggleDescriptionFalse"]), 0)
			if _G["JimJimGear"..v["option"].."CheckButton"] == nil then return end
			_G["JimJimGear"..v["option"].."CheckButton"]:SetChecked(v["cvar"] and GetCVarBool(v["cvar"]) or JimJimGearDB[v["option"]])
		end

		if v["togglePostHook"] then
			hooksecurefunc("JimJimGearSimpleToggle"..v["option"], v["togglePostHook"])
			hooksecurefunc("JimJimGearToggle"..v["option"], v["togglePostHook"])
		end

		--set description, and if this option is a cvar shortcut, add explanation of cvars to description
		local description = v["description"]..(v["cvar"] and "\n\n"..L["This is a shortcut for the \"%s\" CVar provided by Blizzard.  Toggling this will toggle that CVar."]:format(v["cvar"]) or "")

		--make a checkbox for this option
		--put it on the page of its tab (options without a tab go to "Other"), starting a new section if needed
		local page = optionsTabs:GetPage(v["tab"] or L["Other"])
		if v["section"] and (v["section"] ~= page.section) then
			optionsTabs:AddSectionHeader(page, v["section"])
		end
		frame[i] = newCheckbox(v["option"], v["label"], description, _G["JimJimGearSimpleToggle"..v["option"]], page)
		optionsTabs:AddRow(page, frame[i])
		frame[i]:SetHitRectInsets(0, -280, 0, 0) --change click region to not be super wide
		frame[i]:SetChecked(JimJimGearDB[v["option"]]) --set initial checked state based on db

		--if this has a child defined and it should be used, build its child
		if v["child"] and ((v["child"]["shouldUse"] == nil) or (v["child"]["shouldUse"] and (v["child"]["shouldUse"] ~= false))) then

			--if the child is a dropdown, build it that way
			if v["child"]["options"] then

				local width = 250
				if useModernDropdowns then
					frame[i].dropDown = CreateFrame("DropdownButton", "JimJimGear"..v["child"]["option"].."Dropdown", page, "WowStyle1DropdownTemplate")
					--this template draws its box at its frame edges, while UIDropDownMenuTemplate pads it by about 16 pixels on the left
					frame[i].dropDown:SetPoint("LEFT", frame[i], "RIGHT", width + 16, 0) --attach to parent
					frame[i].dropDown:SetWidth(width)
				else
					frame[i].dropDown = CreateFrame("FRAME", "JimJimGear"..v["child"]["option"].."Dropdown", page, "UIDropDownMenuTemplate")
					frame[i].dropDown:SetPoint("TOPLEFT", frame[i], "TOPRIGHT", width, 0) --attach to parent
					UIDropDownMenu_SetWidth(frame[i].dropDown, width)
				end
				--newDropdown(v["child"]["option"], v["child"]["label"], v["child"]["description"], _G["JimJimGearSelectFrom"..v["child"]["option"].."Dropdown"], v["child"]["options"], optionsMenu)
				--frame[i].dropDown:SetHitRectInsets(0, -280, 0, 0) --change click region to not be super wide
				if type(JimJimGearDB[v["child"]["option"]]) == 'string' then
					setDropdownText(frame[i].dropDown, JimJimGearDB[v["child"]["option"]])
				elseif type(JimJimGearDB[v["child"]["option"]]) == 'table' then
					local label
					for _, l in pairs(v["child"]["options"]) do
						if l["enabled"] then
							if label then
								label = label..", "..l["label"]
							else
								label = l["label"]
							end
						end
					end
					setDropdownText(_G["JimJimGear"..v["child"]["option"].."Dropdown"], label)
				end

				--function to run when using this dropdown
				_G["JimJimGear"..v["child"]["option"].."Dropdown"].SetValue = function(self, value)
					if type(JimJimGearDB[v["child"]["option"]]) == 'string' then
						JimJimGearDB[v["child"]["option"]] = value
						setDropdownText(_G["JimJimGear"..v["child"]["option"].."Dropdown"], JimJimGearDB[v["child"]["option"]])
						closeDropdownMenu(_G["JimJimGear"..v["child"]["option"].."Dropdown"])
					end
				end

				if v["child"]["dropdownPostHook"] then
					hooksecurefunc(_G["JimJimGear"..v["child"]["option"].."Dropdown"], "SetValue", v["child"]["dropdownPostHook"])
				end

				if useModernDropdowns then
					--same menu as the UIDropDownMenu version below, built with the modern menu system
					frame[i].dropDown:SetupMenu(function(dropdown, rootDescription)
						if type(JimJimGearDB[v["child"]["option"]]) == 'string' then
							for _, j in ipairs(v["child"]["options"]) do
								--the label is selected when the stored value is one of its subLabels; it only opens its submenu, so its responder does nothing
								local labelDescription = rootDescription:CreateRadio(j["label"], function()
									return (JimJimGearDB[v["child"]["option"]] and string.match(JimJimGearDB[v["child"]["option"]], "^"..j["label"]..":")) and true or false
								end, function() end)
								for _, z in ipairs(j["subLabels"] or {}) do
									local value = j["label"]..": "..z
									labelDescription:CreateRadio(z, function()
										return (JimJimGearDB[v["child"]["option"]] == value) or (JimJimGearDB[v["child"]["option"]] == z)
									end, function()
										dropdown:SetValue(value)
									end)
								end
							end
						elseif type(JimJimGearDB[v["child"]["option"]]) == 'table' then
							for _, j in pairs(v["child"]["options"]) do
								--checkboxes keep the menu open, like keepShownOnClick
								rootDescription:CreateCheckbox(j["label"], function()
									return j["enabled"] and true or false
								end, function()
									j["enabled"] = not j["enabled"]
									local label
									for _, l in pairs(v["child"]["options"]) do
										if l["enabled"] then
											if label then
												label = label..", "..l["label"]
											else
												label = l["label"]
											end
										end
									end
									setDropdownText(dropdown, label)
								end)
							end
						end
					end)
				else
					UIDropDownMenu_Initialize(_G["JimJimGear"..v["child"]["option"].."Dropdown"], function(self, level, menuList)
						local info = UIDropDownMenu_CreateInfo()
						if (level or 1) == 1 then
							--display the labels
							if type(JimJimGearDB[v["child"]["option"]]) == 'string' then
								for _, j in ipairs(v["child"]["options"]) do
									info.text = j["label"]
									info.checked = (JimJimGearDB[v["child"]["option"]] and (string.match(JimJimGearDB[v["child"]["option"]], "^"..j["label"]..":") and true or false) or false)
									info.menuList = j
									info.hasArrow = (j["subLabels"] and true or false)
									UIDropDownMenu_AddButton(info)
								end
							elseif type(JimJimGearDB[v["child"]["option"]]) == 'table' then
								for _, j in pairs(v["child"]["options"]) do
									info.text = j["label"]
									info.keepShownOnClick = true
									info.isNotRadio = true
									info.checked = j["enabled"]
									info.func = function(self) j["enabled"] = self.checked
										local label
										for _, l in pairs(v["child"]["options"]) do
											if l["enabled"] then
												if label then
													label = label..", "..l["label"]
												else
													label = l["label"]
												end
											end
										end
										UIDropDownMenu_SetText(_G["JimJimGear"..v["child"]["option"].."Dropdown"], label)
									end
									info.menuList = j
									info.hasArrow = (j["subLabels"] and true or false)
									UIDropDownMenu_AddButton(info)
								end
							end
						else
							--display the subLabels
							info.func = self.SetValue
							if menuList["subLabels"] then
								for _, z in ipairs(menuList["subLabels"]) do
									info.text = z
									info.arg1 = menuList["label"]..": "..z
									info.checked = ((JimJimGearDB[v["child"]["option"]] == info.arg1) or (JimJimGearDB[v["child"]["option"]] == z))
									UIDropDownMenu_AddButton(info, level)
								end
							end
						end
					end)
				end

			--if the child is a text box for a list of item IDs, build it that way
			elseif v["child"]["editBox"] then
				local width = 250
				local editBox = CreateFrame("EditBox", "JimJimGear"..v["child"]["option"].."EditBox", page, "InputBoxTemplate")
				frame[i].editBox = editBox
				--the checkbox's click region reaches 280 pixels to its right, so start past it
				editBox:SetPoint("LEFT", frame[i], "RIGHT", width + 32, 0)
				editBox:SetSize(width, 20)
				editBox:SetAutoFocus(false)
				local function showSavedText()
					editBox:SetText(JimJimGearDB[v["child"]["option"]])
					editBox:SetCursorPosition(0)
				end
				showSavedText()
				editBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
				editBox:SetScript("OnEscapePressed", function(self)
					showSavedText()
					self:ClearFocus()
				end)
				editBox:SetScript("OnEditFocusLost", function(self)
					JimJimGearDB[v["child"]["option"]] = table.concat(JimJimGearParseItemIDList(self:GetText()), ", ")
					showSavedText()
				end)
				editBox:SetScript("OnEnter", function(self)
					GameTooltip:SetOwner(self, "ANCHOR_NONE")
					GameTooltip:SetPoint("BOTTOMLEFT", self, "TOPLEFT")
					GameTooltip:AddLine(v["child"]["label"], NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b, true)
					GameTooltip:AddLine(v["child"]["description"], HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b, true)
					local itemIDs = JimJimGearParseItemIDList(JimJimGearDB[v["child"]["option"]])
					if #itemIDs > 0 then
						GameTooltip:AddLine(" ")
						for _, itemID in ipairs(itemIDs) do
							--the item's link is nil until the client has cached the item
							GameTooltip:AddDoubleLine((select(2, GetItemInfo(itemID))) or ("item "..itemID), itemID)
						end
					end
					GameTooltip:Show()
				end)
				editBox:SetScript("OnLeave", function() GameTooltip:Hide() end)
				--shift-clicking an item inserts its link into the chat edit box, so do the same for this box while it has focus
				local function insertItemLink(text)
					if editBox:HasFocus() and text and string.find(text, "item:%d+") then
						editBox:Insert(text)
					end
				end
				if ChatFrameUtil and ChatFrameUtil.InsertLink then
					hooksecurefunc(ChatFrameUtil, "InsertLink", insertItemLink)
				elseif ChatEdit_InsertLink then
					hooksecurefunc("ChatEdit_InsertLink", insertItemLink)
				end
			end
		end

		--if this is a cvar, hook Blizzard's SetCVar function to update our checkbox
		if v["cvar"] then
			hooksecurefunc("SetCVar",function(CVar, ...)
				if ((_G["JimJimGear"..v["option"].."CheckButton"] ~= nil) and (CVar == v["cvar"])) then
					_G["JimJimGear"..v["option"].."CheckButton"]:SetChecked(GetCVarBool(v["cvar"]))
				end
			end)
		end

		--if command-line interface commands are defined, add handling of those to the end of our cli command handling function
		if v["cliCommands"] then
			hooksecurefunc(SlashCmdList, "JimJimGear", function(msg, ...)
				local command = nil
				local force = nil
				for _, w in ipairs(v["cliCommands"]) do
					if param1 == w then
						command = v["option"]
						shouldPrintHelp = false
						if not v["cliTrue"] then break end
						for _, x in ipairs(v["cliTrue"]) do
							if param2 == x then
								force = true
								break
							end
						end
						if force or (not v["cliFalse"]) then break end
						for _, x in ipairs(v["cliFalse"]) do
							if param2 == x then
								force = false
								break
							end
						end
						break
					end
				end
				if command then _G["JimJimGearToggle"..command](force) end
			end)
		end
	end)() end
	hooksecurefunc(SlashCmdList, "JimJimGear", function(msg, ...)
		if shouldPrintHelp then
			JimJimGearPrintHelp()
			shouldPrintHelp = false
		end
	end)
	--the scan button goes at the bottom of the first tab
	i = i + 1
	frame[i] = CreateFrame("Button", nil, optionsTabs.pages[1], "UIPanelButtonTemplate")
	frame[i]:SetWidth(100)
	frame[i]:SetHeight(30)
	frame[i]:SetScript("OnClick", function() JimJimGearScan() end)
	frame[i]:SetText(L["Scan"])
	optionsTabs:AddRow(optionsTabs.pages[1], frame[i], OPTIONS_BUTTON_SPACING, 4)
	frame[i]:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_NONE")
		GameTooltip:SetPoint("BOTTOMLEFT", self, "TOPLEFT")
		GameTooltip:AddLine(L["Click this button to force a scan, the same way that JimJimGear scans for gear upgrades in your bags whenever new gear is looted.\n\nTip: By equipping your old item, you can use this to help determine how JimJimGear decided an item was an upgrade."],nil,nil,nil,true)
		GameTooltip:Show()
	end)
	frame[i]:SetScript("OnLeave", function() GameTooltip:Hide() end)
	optionsTabs:Finish()
end

local optionsMenu = CreateFrame("Frame", "JimJimGearOptionsMenu")
optionsMenu:SetWidth(1) -- must be set to at least 1 or the menu is invisible in the scroll frame, but will expand to show everything
optionsMenu:SetHeight(1) -- must be set to at least 1 or the menu is invisible in the scroll frame, but will expand to show everything
local optionsMenuParent = CreateFrame("ScrollFrame", "JimJimGearOptionsMenuScrollFrame", nil, "UIPanelScrollFrameTemplate")
optionsMenuParent.name = "JimJimGear"
optionsMenuParent:SetScrollChild(optionsMenu)
--the Settings shim above returns the registered category; native InterfaceOptions_AddCategory returns nothing
local optionsCategory = InterfaceOptions_AddCategory(optionsMenuParent)
if InterfaceAddOnsList_Update then InterfaceAddOnsList_Update() end

--handle PLAYER_ENTERING_WORLD events for initialization
pcall(optionsMenu.RegisterEvent,optionsMenu,"PLAYER_ENTERING_WORLD")
optionsMenu:SetScript("OnEvent", function (self, event, arg1, arg2, ...)
	if event == "PLAYER_ENTERING_WORLD" then

		--default values for variables saved between sessions
		--everything outside gear comparison, tooltips, and upgrade suggestions is OFF by default
		JimJimGearDBDefaults = {
			DefaultsVersion = 2,
			Enabled = false,
			AutoLootRoll = false,
			AutoRollOnBoEBlues = false,
			AutoRollOnEpics = false,
			RollOnNonGearLoot = false,
			NeverAutoNeed = false,
			AutoConfirmBinding = false,
			AutoConfirmBindingBlues = false,
			AutoConfirmBindingEpics = false,
			AutoAcceptQuests = false,
			AutoCompleteNonItemQuests = false,
			AutoCompleteItemQuests = false,
			AutoAcceptPartyInvitations = false,
			ScoreInTooltips = true,
			ReasonsInTooltips = true,
			AlwaysCompareGear = GetCVarBool("alwaysCompareItems"),
			AlwaysShowScoreComparisons = true,
			BiSInTooltips = true,
			BiSOnlyMyClass = true,
			BiSOnlyMySpec = false,
			BiSShowTop10 = false,
			AutoSellGreys = false,
			SellGreysExclusions = "",
			KeepKeeperTahultPetItems = false,
			KeepUnboundGreyGear = false,
			AutoRepair = false,
			Override = false,
			OverrideSpec = JimJimGearGetDefaultOverrideSpec(),
			PvPMode = false,
			UsePawn = false,
			OverridePawnScale = false,
			PawnScale = "",
			DebugInfoInTooltips = false,
			AllowedVerbosity = 1,
			LockGearSlots = false,
			LockedGearSlots = JimJimGearGetDefaultLockedGearSlots()
		}

		local needsDefaultsMigration = (JimJimGearDB ~= nil) and (next(JimJimGearDB) ~= nil) and (JimJimGearDB.DefaultsVersion == nil)
		JimJimGearInitializeDB(JimJimGearDBDefaults)
		if needsDefaultsMigration then
			-- One-time migration from v1.0.0: switch non-comparison automation off by default and enable full tooltip comparisons
			JimJimGearDB.Enabled = false
			JimJimGearDB.AutoLootRoll = false
			JimJimGearDB.AutoRollOnBoEBlues = false
			JimJimGearDB.AutoRollOnEpics = false
			JimJimGearDB.RollOnNonGearLoot = false
			JimJimGearDB.AutoConfirmBinding = false
			JimJimGearDB.AutoConfirmBindingBlues = false
			JimJimGearDB.AutoConfirmBindingEpics = false
			JimJimGearDB.AutoAcceptQuests = false
			JimJimGearDB.AutoCompleteNonItemQuests = false
			JimJimGearDB.AutoCompleteItemQuests = false
			JimJimGearDB.AutoAcceptPartyInvitations = false
			JimJimGearDB.AutoSellGreys = false
			JimJimGearDB.KeepKeeperTahultPetItems = false
			JimJimGearDB.AutoRepair = false
			JimJimGearDB.LockGearSlots = false
			JimJimGearDB.ScoreInTooltips = true
			JimJimGearDB.ReasonsInTooltips = true
			JimJimGearDB.AlwaysShowScoreComparisons = true
			JimJimGearDB.AllowedVerbosity = JimJimGearDB.AllowedVerbosity or 1
			JimJimGearDB.DefaultsVersion = 2
		end
		JimJimGearFixLockedGearSlots()

		--initialize options menu variables
		JimJimGearOptions = {
			{
				["option"] = "Enabled",
				["tab"] = L["Evaluation"],
				["cliCommands"] = { "toggle", "gear", "equip" },
				["cliTrue"] = { "enable", "on", "start" },
				["cliFalse"] = { "disable", "off", "stop" },
				["label"] = L["Automatically equip gear"],
				["description"] = L["Automatically equip gear upgrades, depending on internal stat weights.  These stat weights are currently only configurable by editing the values in the JimJimGearDefaultWeights table in JimJimGear.lua.  If this is disabled, JimJimGear will still scan for gear when receiving new items and viewing loot rolls, but will never equip an item automatically."],
				["toggleDescriptionTrue"] = L["Automatic gearing is now enabled."],
				["toggleDescriptionFalse"] = L["Automatic gearing is now disabled.  You can still manually scan bags for upgrades with the options menu button or \"/jjg scan\"."],
				["togglePostHook"] = function() JimJimGearUpdateBestItems() end
			},
			{
				["option"] = "PvPMode",
				["tab"] = L["Evaluation"],
				["cliCommands"] = { "pvp", "pvpmode" },
				["cliTrue"] = { "enable", "on", "start" },
				["cliFalse"] = { "disable", "off", "stop" },
				["label"] = L["Use PvP stat weights"],
				["description"] = L["Use PvP stat weights instead of PvE stat weights when evaluating gear upgrades.  In PvP mode, survivability (especially Stamina), burst, and Spell Penetration are prioritized over PvE raid caps like high Hit and Expertise."],
				["toggleDescriptionTrue"] = L["PvP stat weights are now enabled."],
				["toggleDescriptionFalse"] = L["PvE stat weights are now enabled."],
				["togglePostHook"] = function() JimJimGearUpdateBestItems() end
			},
			{
				["option"] = "AutoLootRoll",
				["tab"] = L["Loot"],
				["section"] = L["Rolling"],
				["cliCommands"] = { "roll", "loot", "rolling" },
				["cliTrue"] = { "enable", "on", "start" },
				["cliFalse"] = { "disable", "off", "stop" },
				["label"] = L["Automatically roll on greens and BoP blues"],
				["description"] = L["Automatically roll on group loot of green rarity and blues which bind when picked up, depending on internal stat weights.  If this is disabled, JimJimGear will still evaluate these loot rolls and print its evaluation if verbosity is set to 1 (%s) or higher."]:format(JimJimGearGetAllowedVerbosityName(1)),
				["toggleDescriptionTrue"] = L["Automatically rolling on loot of green rarity and blues which bind when picked up is now enabled."],
				["toggleDescriptionFalse"] = L["Automatically rolling on loot of green rarity and blues which bind when picked up is now disabled.  JimJimGear will still try to equip gear received through other means, but you will have to roll on this loot manually."]
			},
			{
				["option"] = "AutoRollOnBoEBlues",
				["tab"] = L["Loot"],
				["section"] = L["Rolling"],
				["cliCommands"] = { "rollboeblues", "rollonboeblues", "lootboeblues" },
				["cliTrue"] = { "enable", "on", "start" },
				["cliFalse"] = { "disable", "off", "stop" },
				["label"] = L["Automatically roll on BoE blues"],
				["description"] = L["Automatically roll on group loot of blue rarity which binds when equipped, depending on internal stat weights.  If this is disabled, JimJimGear will still evaluate these loot rolls and print its evaluation if verbosity is set to 1 (%s) or higher."]:format(JimJimGearGetAllowedVerbosityName(1)),
				["toggleDescriptionTrue"] = L["Automatically rolling on group loot of blue rarity which binds when equipped is now enabled."],
				["toggleDescriptionFalse"] = L["Automatically rolling on group loot of blue rarity which binds when equipped is now disabled.  JimJimGear will still try to equip gear received through other means, but you will have to roll on this loot manually."]
			},
			{
				["option"] = "AutoRollOnEpics",
				["tab"] = L["Loot"],
				["section"] = L["Rolling"],
				["cliCommands"] = { "rollepics", "rollonepics", "lootepics" },
				["cliTrue"] = { "enable", "on", "start" },
				["cliFalse"] = { "disable", "off", "stop" },
				["label"] = L["Automatically roll on epics"],
				["description"] = L["Automatically roll on group loot of epic rarity, depending on internal stat weights.  If this is disabled, JimJimGear will still evaluate these loot rolls and print its evaluation if verbosity is set to 1 (%s) or higher."]:format(JimJimGearGetAllowedVerbosityName(1)),
				["toggleDescriptionTrue"] = L["Automatically rolling on group loot of epic rarity is now enabled."],
				["toggleDescriptionFalse"] = L["Automatically rolling on group loot of epic rarity is now disabled.  JimJimGear will still try to equip gear received through other means, but you will have to roll on this loot manually."]
			},
			{
				["option"] = "RollOnNonGearLoot",
				["tab"] = L["Loot"],
				["section"] = L["Rolling"],
				["cliCommands"] = { "nongear", "nongearloot", "allloot" },
				["cliTrue"] = { "enable", "on", "start" },
				["cliFalse"] = { "disable", "off", "stop" },
				["label"] = L["Roll on non-gear loot"],
				["description"] = L["Roll on all group loot, including loot that is not gear.  If this is enabled, JimJimGear will roll GREED on non-gear, non-mount loot and NEED on mounts."],
				["toggleDescriptionTrue"] = L["Rolling on non-gear loot is now enabled.  JimJimGear will roll GREED on non-gear, non-mount loot and NEED on mounts."],
				["toggleDescriptionFalse"] = L["Rolling on non-gear loot is now disabled."]
			},
			{
				["option"] = "NeverAutoNeed",
				["tab"] = L["Loot"],
				["section"] = L["Rolling"],
				["cliCommands"] = { "neverautoneed", "neverneed", "noneed", "onlyautogreed", "onlygreed", "greedonly", "justgreed" },
				["cliTrue"] = { "enable", "on", "start" },
				["cliFalse"] = { "disable", "off", "stop" },
				["label"] = L["Never auto-need; only greed"],
				["description"] = L["Never automatically roll NEED.  If this is enabled, JimJimGear will be prevented from automatically rolling NEED when it detects an upgrade, leaving the loot roll interactive to allow manual control of that roll.  It will still be allowed to roll GREED when an upgrade is not detected and automatic rolling is enabled for the detected rarity."],
				["toggleDescriptionTrue"] = L["Rolling only GREED automatically is now enabled.  JimJimGear will be unable to roll NEED automatically."],
				["toggleDescriptionFalse"] = L["Rolling only GREED automatically is now disabled.  JimJimGear will be able to roll NEED on detected upgrades automatically."]
			},
			{
				["option"] = "AutoConfirmBinding",
				["tab"] = L["Loot"],
				["section"] = L["Soul-binding"],
				["cliCommands"] = { "bind", "boe", "soulbinding" },
				["cliTrue"] = { "enable", "on", "start" },
				["cliFalse"] = { "disable", "off", "stop" },
				["label"] = L["Automatically confirm soul-binding for non-blues/non-epics"],
				["description"] = L["Automatically confirm soul-binding when equipping an upgrade that does not have blue or epic rarity, causing it to become soulbound.  If this is disabled, JimJimGear will still try to equip non-blue/non-epic binding gear, but you will have to confirm soul-binding manually."],
				["toggleDescriptionTrue"] = L["Automatically confirming soul-binding for non-blues/non-epics is now enabled."],
				["toggleDescriptionFalse"] = L["Automatically confirming soul-binding for non-blues/non-epics is now disabled.  JimJimGear will still try to equip non-blue/non-epic binding gear, but you will have to confirm soul-binding manually."]
			},
			{
				["option"] = "AutoConfirmBindingBlues",
				["tab"] = L["Loot"],
				["section"] = L["Soul-binding"],
				["cliCommands"] = { "blue", "blues", "bindblues", "autobindblues" },
				["cliTrue"] = { "enable", "on", "start" },
				["cliFalse"] = { "disable", "off", "stop" },
				["label"] = L["Automatically confirm soul-binding for blues"],
				["description"] = L["Automatically confirm soul-binding when equipping an upgrade that has blue rarity, causing it to become soulbound.  If this is disabled, JimJimGear will still try to equip blue binding gear, but you will have to confirm soul-binding manually."],
				["toggleDescriptionTrue"] = L["Automatically confirming soul-binding for blues is now enabled."],
				["toggleDescriptionFalse"] = L["Automatically confirming soul-binding for blues is now disabled.  JimJimGear will still try to equip blue binding gear, but you will have to confirm soul-binding manually."]
			},
			{
				["option"] = "AutoConfirmBindingEpics",
				["tab"] = L["Loot"],
				["section"] = L["Soul-binding"],
				["cliCommands"] = { "epic", "epics", "bindepics", "autobindepics" },
				["cliTrue"] = { "enable", "on", "start" },
				["cliFalse"] = { "disable", "off", "stop" },
				["label"] = L["Automatically confirm soul-binding for epics"],
				["description"] = L["Automatically confirm soul-binding when equipping an upgrade that has epic rarity, causing it to become soulbound.  If this is disabled, JimJimGear will still try to equip epic binding gear, but you will have to confirm soul-binding manually."],
				["toggleDescriptionTrue"] = L["Automatically confirming soul-binding for epics is now enabled."],
				["toggleDescriptionFalse"] = L["Automatically confirming soul-binding for epics is now disabled.  JimJimGear will still try to equip epic binding gear, but you will have to confirm soul-binding manually."]
			},
			{
				["option"] = "AutoAcceptQuests",
				["tab"] = L["Quests & Party"],
				["cliCommands"] = { "quest", "quests" },
				["cliTrue"] = { "enable", "on", "start" },
				["cliFalse"] = { "disable", "off", "stop" },
				["label"] = L["Automatically accept all quests"],
				["description"] = L["Automatically accept all quests offered by NPCs and group members.  If this is disabled, JimJimGear will not accept any quests."],
				["toggleDescriptionTrue"] = L["Automatically accepting all quests is now enabled."],
				["toggleDescriptionFalse"] = L["Automatically accepting all quests is now disabled."]
			},
			{
				["option"] = "AutoCompleteNonItemQuests",
				["tab"] = L["Quests & Party"],
				["cliCommands"] = { "completequests", "completenonitemquests", "turnin", "turnins" },
				["cliTrue"] = { "enable", "on", "start" },
				["cliFalse"] = { "disable", "off", "stop" },
				["label"] = L["Automatically complete quests which do not award items"],
				["description"] = L["Automatically turn in completed quests which do not offer a choice of item rewards.  If this is disabled, JimJimGear will not turn in these quests, but it can still complete quests which award items if \"Automatically complete quests which award items\" is enabled."],
				["toggleDescriptionTrue"] = L["Automatically completing quests which do not award items is now enabled."],
				["toggleDescriptionFalse"] = L["Automatically completing quests which do not award items is now disabled."]
			},
			{
				["option"] = "AutoCompleteItemQuests",
				["tab"] = L["Quests & Party"],
				["cliCommands"] = { "completeitemquests", "questitems", "questloot", "questgear" },
				["cliTrue"] = { "enable", "on", "start" },
				["cliFalse"] = { "disable", "off", "stop" },
				["label"] = L["Automatically complete quests which award items"],
				["description"] = L["Automatically evaluate quest item rewards and choose the best upgrade for your current spec, turning in the quest.  If no upgrade is found, JimJimGear will choose the most valuable reward in vendor gold.  If this is disabled, JimJimGear can still interact with quests, but will not complete quests which present item rewards to choose, and you can still view the total JimJimGear score in item tooltips."],
				["toggleDescriptionTrue"] = L["Automatically completing quests which award items is now enabled."],
				["toggleDescriptionFalse"] = L["Automatically completing quests which award items is now disabled."]
			},
			{
				["option"] = "AutoAcceptPartyInvitations",
				["tab"] = L["Quests & Party"],
				["cliCommands"] = { "party" },
				["cliTrue"] = { "enable", "on", "start" },
				["cliFalse"] = { "disable", "off", "stop" },
				["label"] = L["Automatically accept party invitations"],
				["description"] = L["Automatically accept party invitations from any player."],
				["toggleDescriptionTrue"] = L["Automatic acceptance of party invitations is now enabled."],
				["toggleDescriptionFalse"] = L["Automatic acceptance of party invitations is now disabled."]
			},
			{
				["option"] = "ScoreInTooltips",
				["tab"] = L["Tooltips"],
				["section"] = L["Scores & comparisons"],
				["cliCommands"] = { "score", "tooltip", "tooltips" },
				["cliTrue"] = { "show", "enable", "on", "start" },
				["cliFalse"] = { "hide", "disable", "off", "stop" },
				["label"] = L["Show JimJimGear score in item tooltips"],
				["description"] = L["Show total JimJimGear item score from internal JimJimGear stat weights in item tooltips."],
				["toggleDescriptionTrue"] = L["Showing score in item tooltips is now enabled."],
				["toggleDescriptionFalse"] = L["Showing score in item tooltips is now disabled."]
			},
			{
				["option"] = "ReasonsInTooltips",
				["tab"] = L["Tooltips"],
				["section"] = L["Scores & comparisons"],
				["cliCommands"] = { "reason", "reasons" },
				["cliTrue"] = { "show", "enable", "on", "start" },
				["cliFalse"] = { "hide", "disable", "off", "stop" },
				["label"] = L["Show won't-equip reasons in item tooltips"],
				["description"] = L["Show reasons JimJimGear won't automatically equip items in item tooltips, except when the score is lower than the equipped item's score."],
				["toggleDescriptionTrue"] = L["Showing won't-auto-equip reasons in item tooltips is now enabled."],
				["toggleDescriptionFalse"] = L["Showing won't-auto-equip reasons in item tooltips is now disabled."]
			},
			{
				["option"] = "AlwaysCompareGear",
				["tab"] = L["Tooltips"],
				["section"] = L["Scores & comparisons"],
				["cliCommands"] = { "compare", "alwayscompare", "alwayscomparegear" },
				["cliTrue"] = { "enable", "on", "start" },
				["cliFalse"] = { "disable", "off", "stop" },
				["cvar"] = "alwaysCompareItems",
				["label"] = L["Always show equipped gear comparison tooltips"],
				["description"] = L["Always show equipped gear comparison tooltips when viewing tooltips for gear that's not equipped.  If this is disabled, you can still show gear comparison tooltips while holding the Shift key."],
				["toggleDescriptionTrue"] = L["Always showing gear comparison tooltips when viewing gear tooltips is now enabled."],
				["toggleDescriptionFalse"] = L["Always showing gear comparison tooltips when viewing gear tooltips is now disabled.  You can still show gear comparison tooltips while holding the Shift key."]
			},
			{
				["option"] = "AlwaysShowScoreComparisons",
				["tab"] = L["Tooltips"],
				["section"] = L["Scores & comparisons"],
				["cliCommands"] = { "scorecomparisons", "scorecomparisonsalways", "alwaysshowscorecomparisons" },
				["cliTrue"] = { "enable", "on", "start" },
				["cliFalse"] = { "disable", "off", "stop" },
				["label"] = L["Always show score comparisons in tooltips"],
				["description"] = L["Always show score comparisons in the item tooltip, even when also showing the comparison tooltip.  If this is disabled, only the score for the current item will be shown in the tooltip."],
				["toggleDescriptionTrue"] = L["Always show score comparisons in gear tooltips is now enabled."],
				["toggleDescriptionFalse"] = L["Always show score comparisons in gear tooltips is now disabled."]
			},
			{
				["option"] = "BiSInTooltips",
				["tab"] = L["Tooltips"],
				["section"] = L["BiS lists"],
				["cliCommands"] = { "bis", "bislist", "bislists" },
				["cliTrue"] = { "show", "enable", "on", "start" },
				["cliFalse"] = { "hide", "disable", "off", "stop" },
				["label"] = L["Show BiS ranks (Pre-Raid & Tier 1) in item tooltips"],
				["description"] = L["Show WoW Forever Pre-Raid and Tier 1 Best-in-Slot rankings (from wowtbc.gg) in item tooltips."],
				["toggleDescriptionTrue"] = L["Showing BiS ranks in item tooltips is now enabled."],
				["toggleDescriptionFalse"] = L["Showing BiS ranks in item tooltips is now disabled."]
			},
			{
				["option"] = "BiSOnlyMyClass",
				["tab"] = L["Tooltips"],
				["section"] = L["BiS lists"],
				["cliCommands"] = { "bisclass" },
				["cliTrue"] = { "enable", "on", "start" },
				["cliFalse"] = { "disable", "off", "stop" },
				["label"] = L["Only show BiS for my class"],
				["description"] = L["Filter BiS tooltip lines to only show specs for your class.  Uncheck both class and spec filters to see BiS ranks for all classes."],
				["toggleDescriptionTrue"] = L["BiS tooltips will now show only your class."],
				["toggleDescriptionFalse"] = L["BiS class filter is now disabled."],
				["togglePostHook"] = function()
					if JimJimGearDB.BiSOnlyMyClass and JimJimGearDB.BiSOnlyMySpec then
						JimJimGearDB.BiSOnlyMySpec = false
						if _G["JimJimGearBiSOnlyMySpecCheckButton"] then
							_G["JimJimGearBiSOnlyMySpecCheckButton"]:SetChecked(false)
						end
					end
				end
			},
			{
				["option"] = "BiSOnlyMySpec",
				["tab"] = L["Tooltips"],
				["section"] = L["BiS lists"],
				["cliCommands"] = { "bisspec" },
				["cliTrue"] = { "enable", "on", "start" },
				["cliFalse"] = { "disable", "off", "stop" },
				["label"] = L["Only show BiS for my spec"],
				["description"] = L["Filter BiS tooltip lines to only show your detected (or overridden) specialization.  If no talent points are spent yet, all specs for your class are shown."],
				["toggleDescriptionTrue"] = L["BiS tooltips will now show only your active spec."],
				["toggleDescriptionFalse"] = L["BiS spec filter is now disabled."],
				["togglePostHook"] = function()
					if JimJimGearDB.BiSOnlyMySpec and JimJimGearDB.BiSOnlyMyClass then
						JimJimGearDB.BiSOnlyMyClass = false
						if _G["JimJimGearBiSOnlyMyClassCheckButton"] then
							_G["JimJimGearBiSOnlyMyClassCheckButton"]:SetChecked(false)
						end
					end
				end
			},
			{
				["option"] = "BiSShowTop10",
				["tab"] = L["Tooltips"],
				["section"] = L["BiS lists"],
				["cliCommands"] = { "bistop10" },
				["cliTrue"] = { "enable", "on", "start" },
				["cliFalse"] = { "disable", "off", "stop" },
				["label"] = L["Show up to 10th BiS (instead of Top 5)"],
				["description"] = L["Expand BiS tooltip tags from the Top 5 items per slot (BiS through 5th BiS) to the Top 10 items per slot (up to 10th BiS)."],
				["toggleDescriptionTrue"] = L["BiS tooltips will now show up to 10th BiS per slot."],
				["toggleDescriptionFalse"] = L["BiS tooltips will now show Top 5 BiS per slot."],
				["togglePostHook"] = function() JimJimGearResetBiSCache() end
			},
			{
				["option"] = "AutoSellGreys",
				["tab"] = L["Vendor"],
				["section"] = L["Selling greys"],
				["cliCommands"] = { "sell", "sellgreys", "greys" },
				["cliTrue"] = { "enable", "on", "start" },
				["cliFalse"] = { "disable", "off", "stop" },
				["label"] = L["Automatically sell greys"],
				["description"] = L["Automatically sell all grey items when interacting with a vendor.  Hold Shift while opening the vendor to skip selling that time.\n\nJimJimGear keeps greys it would equip as upgrades, quest items, greys the current vendor accepts as payment, and greys vendors refuse to buy.  It stops selling when the vendor doesn't buy items or you can't hold more gold."],
				["toggleDescriptionTrue"] = L["Automatic selling of grey items is now enabled."],
				["toggleDescriptionFalse"] = L["Automatic selling of grey items is now disabled."],
				["child"] = {
					["option"] = "SellGreysExclusions",
					["editBox"] = true,
					["label"] = L["Exclusions"],
					["description"] = L["Item IDs separated by commas.  Greys listed here are kept, and whites listed here are sold along with the greys.\n\nShift-click an item while this box has focus to add it, or look up item IDs in item tooltips while the JimJimGear options are open."]
				}
			},
			{
				["option"] = "KeepKeeperTahultPetItems",
				["tab"] = L["Vendor"],
				["section"] = L["Selling greys"],
				["label"] = L["Keep greys needed for Keeper Ta'hult's pets"],
				["description"] = L["Don't sell the grey items that Keeper Ta'hult in Oribos takes as payment for the Baubleworm pets."],
				["toggleDescriptionTrue"] = L["Keeping greys needed for Keeper Ta'hult's pets is now enabled."],
				["toggleDescriptionFalse"] = L["Keeping greys needed for Keeper Ta'hult's pets is now disabled."]
			},
			{
				["option"] = "KeepUnboundGreyGear",
				["tab"] = L["Vendor"],
				["section"] = L["Selling greys"],
				["label"] = L["Keep unbound grey gear"],
				["description"] = L["Don't sell grey weapons and armor which aren't soulbound, for example to sell them on the auction house instead."],
				["toggleDescriptionTrue"] = L["Keeping unbound grey gear is now enabled."],
				["toggleDescriptionFalse"] = L["Keeping unbound grey gear is now disabled."]
			},
			{
				["option"] = "AutoRepair",
				["tab"] = L["Vendor"],
				["section"] = L["Repairing"],
				["cliCommands"] = { "repair" },
				["cliTrue"] = { "enable", "on", "start" },
				["cliFalse"] = { "disable", "off", "stop" },
				["label"] = L["Automatically repair"],
				["description"] = L["Automatically repair all gear when interacting with a repair-enabled vendor.  If you have a guild bank and guild bank repair funds, this will use guild bank repair funds first."],
				["toggleDescriptionTrue"] = L["Automatic repairing is now enabled."],
				["toggleDescriptionFalse"] = L["Automatic repairing is now disabled."]
			},
			{
				["option"] = "Override",
				["tab"] = L["Evaluation"],
				["cliCommands"] = { "override" },
				["cliTrue"] = { "enable", "on", "start" },
				["cliFalse"] = { "disable", "off", "stop" },
				["label"] = L["Override specialization"],
				["description"] = L["Override specialization with the specialization chosen in this dropdown.  If this is enabled, JimJimGear will evaluate gear by multiplying stats by the stat weights for the chosen specialization instead of the spec detected automatically."],
				["toggleDescriptionTrue"] = L["Specialization overriding is now enabled.  JimJimGear will use the specialization selected in the dropdown for evaluating gear."],
				["toggleDescriptionFalse"] = L["Specialization overriding is now disabled.  JimJimGear will use your class and its detected specialization for evaluating gear.  Type \"/jjg spec\" to check what specialization JimJimGear detects for your character."],
				["togglePostHook"] = function() JimJimGearUpdateBestItems() end,
				["child"] = {
					["option"] = "OverrideSpec",
					["options"] = JimJimGearGetOverrideSpecs(),
					["label"] = "Override specialization",
					["description"] = "Override specialization with the spec chosen in this dropdown.  If this is enabled, JimJimGear will evaluate gear by multiplying stats by the stat weights for the chosen specialization instead of the specialization detected automatically.",
					["dropdownPostHook"] = function() JimJimGearSetStatWeights() end
				}
			},
			{
				["option"] = "UsePawn",
				["tab"] = L["Evaluation"],
				["cliCommands"] = { "pawn", "usepawn" },
				["cliTrue"] = { "enable", "on", "start" },
				["cliFalse"] = { "disable", "off", "stop" },
				["label"] = L["Use Pawn to evaluate upgrades"],
				["description"] = L["If Pawn (gear evaluation addon) is installed and configured, use a Pawn scale instead of JimJimGear's internal stat weights for evaluating gear upgrades.  JimJimGear will use the Pawn scale with a name matching the \"[class]: [spec]\" format; example \"Paladin: Retribution\". If \"Override specialization\" is also enabled, that class and spec will be used for detecting which Pawn scale name to use instead. Visible scales (not hidden in Pawn's settings) will be prioritized when detecting which scale to use."]..(((PawnIsReady ~= nil) and PawnIsReady()) and "" or "\n\n"..RED_FONT_COLOR_CODE..L["Pawn is not running, so this option will do nothing."]..FONT_COLOR_CODE_CLOSE),
				["toggleDescriptionTrue"] = L["Using Pawn for evaluating gear upgrades is now enabled."],
				["toggleDescriptionFalse"] = L["Using Pawn for evaluating gear upgrades is now disabled."],
				["togglePostHook"] = function() JimJimGearUpdateBestItems() end
			},
			{
				["option"] = "OverridePawnScale",
				["tab"] = L["Evaluation"],
				["shouldUse"] = ((PawnIsReady ~= nil) and PawnIsReady()),
				["cliCommands"] = { "scale", "overridepawn", "overridepawnscale" },
				["cliTrue"] = { "enable", "on", "start" },
				["cliFalse"] = { "disable", "off", "stop" },
				["label"] = L["Override Pawn scale"],
				["description"] = L["Override the Pawn scale that would normally be automatically detected in \"[class]: [spec]\" format with the Pawn scale chosen in this dropdown.\n\nThis override does nothing unless \"Use Pawn to evaluate upgrades\" is enabled."],
				["toggleDescriptionTrue"] = L["Overriding Pawn scale with the selected scale is now enabled."],
				["toggleDescriptionFalse"] = L["Overriding Pawn scale with the selected scale is now disabled."],
				["togglePostHook"] = function() JimJimGearUpdateBestItems() end,
				["child"] = {
					["option"] = "PawnScale",
					["options"] = (function() if PawnIsReady and PawnIsReady() then return JimJimGearGetPawnScales() end end)(),
					["label"] = "Pawn scale to use",
					["description"] = "Override the Pawn scale that would normally be automatically detected in \"[class]: [spec]\" format with the Pawn scale chosen in this dropdown.",
					["shouldUse"] = (PawnIsReady and PawnIsReady()),
					["dropdownPostHook"] = function(self, value)
						if JimJimGearDB.PawnScale and string.len(JimJimGearDB.PawnScale)>0 then
							local numMatches
							JimJimGearDB.PawnScale, numMatches = string.gsub(JimJimGearDB.PawnScale, "^Visible: ?", "", 1)
							if numMatches and numMatches == 0 then JimJimGearDB.PawnScale = string.gsub(JimJimGearDB.PawnScale, "^Hidden: ?", "", 1) end
							setDropdownText(JimJimGearPawnScaleDropdown, JimJimGearDB.PawnScale)
						end
						JimJimGearSetStatWeights()
					end
				}
			},
			{
				["option"] = "LockGearSlots",
				["tab"] = L["Evaluation"],
				["cliCommands"] = { "lock", "lockslots", "lockgearslots" },
				["cliTrue"] = { "enable", "on", "start" },
				["cliFalse"] = { "disable", "off", "stop" },
				["label"] = L["Lock specified gear slots"],
				["description"] = L["Lock the specified gear slots, so JimJimGear will not remove or equip items in those slots.  If this is enabled and any slots are locked, JimJimGear will still evaluate scores for items in all slots, but will not remove or equip items in the locked slots."],
				["toggleDescriptionTrue"] = L["Locking specified gear slots is now enabled."],
				["toggleDescriptionFalse"] = L["Locking specified gear slots is now disabled."],
				["togglePostHook"] = function() JimJimGearUpdateBestItems() end,
				["child"] = {
					["option"] = "LockedGearSlots",
					["options"] = JimJimGearGetLockedGearSlots(),
					["label"] = "Gear slots to lock",
					["description"] = "Choose which gear slots to lock in this dropdown."
				}
			},
			{
				["option"] = "DebugInfoInTooltips",
				["tab"] = L["Tooltips"],
				["section"] = L["Debug"],
				["cliCommands"] = { "debuginfo", "debuginfointooltips", "test", "testmode", "rolltestmode" },
				["cliTrue"] = { "enable", "on", "start" },
				["cliFalse"] = { "disable", "off", "stop" },
				["label"] = L["Show debug info in item tooltips (%swarning%s: laggy!)"]:format(RED_FONT_COLOR_CODE, FONT_COLOR_CODE_CLOSE),
				["description"] = L["This is a test mode to show debug info in tooltips, such as the real roll outcome if the item viewed dropped as a loot roll.  This is to help the developers find and fix bugs in JimJimGear.  You can use it to help too and report issues.\n\n%sWarning%s: laggy!"]:format(RED_FONT_COLOR_CODE, FONT_COLOR_CODE_CLOSE),
				["toggleDescriptionTrue"] = L["Debug info in tooltips is now enabled. Info such as whether JimJimGear would \"%sNEED%s\" or \"%sGREED%s\" on an item will be shown in item tooltips.  (%swarning%s: laggy!)"]:format(GREEN_FONT_COLOR_CODE, FONT_COLOR_CODE_CLOSE, RED_FONT_COLOR_CODE, FONT_COLOR_CODE_CLOSE, RED_FONT_COLOR_CODE, FONT_COLOR_CODE_CLOSE),
				["toggleDescriptionFalse"] = L["Debug info in tooltips is now disabled."]
			}
		}

		if JimJimGearDB.OverrideSpec == nil then
			JimJimGearDB.OverrideSpec = JimJimGearGetDefaultOverrideSpec()
		end
		if (not JimJimGearDB.LockedGearSlots) or (#JimJimGearDB.LockedGearSlots == 0) then
			JimJimGearDB.LockedGearSlots = JimJimGearGetDefaultLockedGearSlots()
		end
		optionsSetup(optionsMenu)

		hooksecurefunc("GetQuestReward", function() JimJimGearQueueLocalUpdate() end)

		JimJimGearQueueLocalUpdate()

		optionsMenu:UnregisterAllEvents()
		optionsMenu:SetScript("OnEvent", nil)

		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"PARTY_INVITE_REQUEST")
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"START_LOOT_ROLL")
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"CONFIRM_LOOT_ROLL")
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"CHAT_MSG_LOOT")
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"EQUIP_BIND_CONFIRM")
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"EQUIP_BIND_TRADEABLE_CONFIRM") --Fires when the player tries to equip a soulbound item that can still be traded to eligible players
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"MERCHANT_SHOW")
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"MERCHANT_CLOSED")              --Purchases produce no CHAT_MSG_LOOT, so scan once the merchant closes
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"PLAYER_LEVEL_UP")              --Items with a level requirement become usable without any loot event
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"PLAYER_EQUIPMENT_CHANGED")     --Fires when equipment is equipped or unequipped from the player, excluding bags
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"BAG_CONTAINER_UPDATE")         --Fires when bags are equipped or unequipped from the player
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"QUEST_ACCEPTED")               --Fires when a new quest is added to the player's quest log (which is what happens after a player accepts a quest).
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"QUEST_ACCEPT_CONFIRM")         --Fires when certain kinds of quests (e.g. NPC escort quests) are started by another member of the player's group
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"QUEST_AUTOCOMPLETE")           --Fires when a quest is automatically completed (remote handin available)
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"QUEST_COMPLETE")               --Fires when the player is looking at the "Complete" page for a quest, at a questgiver.
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"QUEST_DETAIL")                 --Fires when details of an available quest are presented by a questgiver
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"QUEST_FINISHED")               --Fires when the player ends interaction with a questgiver or ends a stage of the questgiver dialog
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"QUEST_GREETING")               --Fires when a questgiver presents a greeting along with a list of active or available quests
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"QUEST_ITEM_UPDATE")            --Fires when information about items in a questgiver dialog is updated
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"QUEST_LOG_UPDATE")             --Fires when the game client receives updates relating to the player's quest log (this event is not just related to the quests inside it)
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"QUEST_PROGRESS")               --Fires when interacting with a questgiver about an active quest
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"QUEST_QUERY_COMPLETE")       --Fires when quest completion information is available from the server; deprecated and registering returns an error as of 8.x
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"QUEST_WATCH_UPDATE")           --Fires when the player's status regarding a quest's objectives changes, for instance picking up a required object or killing a mob for that quest. All forms of (quest objective) progress changes will trigger this event.
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"GOSSIP_CLOSED")                --Fires when an NPC gossip interaction ends
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"GOSSIP_CONFIRM")               --Fires when the player is requested to confirm a gossip choice
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"GOSSIP_CONFIRM_CANCEL")        --Fires when an attempt to confirm a gossip choice is canceled
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"GOSSIP_ENTER_CODE")            --Fires when the player attempts a gossip choice which requires entering a code
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"GOSSIP_SHOW")                  --Fires when an NPC gossip interaction begins
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"UNIT_QUEST_LOG_CHANGED")       --Fires when a unit's quests change (accepted/objective progress/abandoned/completed)
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"PLAYER_SPECIALIZATION_CHANGED")
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"TRAIT_CONFIG_UPDATED")
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"PLAYER_TALENT_UPDATE")
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"CONFIRM_DISENCHANT_ROLL")
		pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"QUEST_POI_UPDATE")

		JimJimGearFrame:SetScript("OnUpdate", JimJimGearMain)
	end
end)

_G["SLASH_JimJimGear1"] = "/JimJimGear"
_G["SLASH_JimJimGear2"] = "/jimjimgear"
_G["SLASH_JimJimGear3"] = "/jjg"
_G["SLASH_JimJimGear4"] = "/jjgear"
SlashCmdList["JimJimGear"] = function(msg)
	param1, param2, param3, param4, param5 = msg:match("([^%s,]*)[%s,]*([^%s,]*)[%s,]*([^%s,]*)[%s,]*([^%s,]*)[%s,]*([^%s,]*)[%s,]*")
	if (not param1) then param1 = "" end
	if (not param2) then param2 = "" end
	if (not param3) then param3 = "" end
	if (not param4) then param4 = "" end
	if (not param5) then param5 = "" end
	if (param1 == "enable" or param1 == "on" or param1 == "start") then
		JimJimGearToggleEnabled(true)
	elseif (param1 == "disable" or param1 == "off" or param1 == "stop") then
		JimJimGearToggleEnabled(false)
	elseif (param1 == "scan") then
		JimJimGearScan()
	elseif (param1 == "pve") then
		JimJimGearTogglePvPMode(false)
	elseif (param1 == "mode") then
		if (param2 == "pvp") then
			JimJimGearTogglePvPMode(true)
		elseif (param2 == "pve") then
			JimJimGearTogglePvPMode(false)
		else
			JimJimGearPrint("JimJimGear: Current stat weight mode is "..(JimJimGearDB.PvPMode and "PvP" or "PvE")..".  Use \"/jjg mode pve\" or \"/jjg mode pvp\" (or \"/jjg pvp\" / \"/jjg pve\") to switch.", 0)
		end
	elseif (param1 == "spec") then
		local localizedRealClass, realClass, realSpec, realClassID = JimJimGearDetectClassAndSpec()
		local localizedOverrideClass, overrideClass, overrideSpec, overrideClassID = JimJimGearGetClassAndSpec()
		local usingPawn = JimJimGearDB.UsePawn and PawnIsReady and PawnIsReady()
		local pawnScaleName = ""
		local pawnScaleLocalizedName = ""
		if usingPawn then
			pawnScaleName, pawnScaleLocalizedName = JimJimGearGetPawnScaleName()
		end
		JimJimGearPrint("JimJimGear: Looks like you are a"..(realSpec:find("^[AEIOUaeiou]") and "n " or " ")..RAID_CLASS_COLORS[realClass]:WrapTextInColorCode(realSpec.." "..localizedRealClass).."."..((usingPawn or (JimJimGearDB.Override and ((realClassID ~= overrideClassID) or (realSpec ~= overrideSpec)))) and ("  However, JimJimGear is using "..(usingPawn and ("Pawn scale \""..PawnGetScaleColor(pawnScaleName)..(pawnScaleLocalizedName or pawnScaleName)..FONT_COLOR_CODE_CLOSE.."\"") or (RAID_CLASS_COLORS[overrideClass]:WrapTextInColorCode(overrideSpec.." "..localizedOverrideClass).." weights")).." for gear evaluation due to the \""..(usingPawn and "Use Pawn to evaluate upgrades" or "Override specialization").."\" option.") or "").."  Weight mode: "..(JimJimGearDB.PvPMode and "PvP" or "PvE")..".  JimJimGear is using weapons value \""..weapons.."\" from \""..((JimJimGearDB.Override and ((realClassID ~= overrideClassID) or (realSpec ~= overrideSpec))) and (RAID_CLASS_COLORS[overrideClass]:WrapTextInColorCode(overrideSpec.." "..localizedOverrideClass)) or (RAID_CLASS_COLORS[realClass]:WrapTextInColorCode(realSpec.." "..localizedRealClass))).."\" to determine which weapons are valid.  CanDualWield() returns \""..(CanDualWield() and "true" or "false").."\".", 0) 
		if IS_WOW_FOREVER then
			local pts, specs = JimJimGearGetForeverTalentTreePoints()
			if pts and specs then
				JimJimGearPrint("JimJimGear: WoW Forever talent points detected: "..specs[1].." "..tostring(pts[1] or 0).." / "..specs[2].." "..tostring(pts[2] or 0).." / "..specs[3].." "..tostring(pts[3] or 0)..".", 0)
			elseif not JimJimGearDB.Override then
				JimJimGearPrint("JimJimGear: No WoW Forever talent points detected yet, so using the general class profile.  Spend talent points or enable \"Override specialization\" in \"/jjg\" to choose a specific spec.", 0)
			end
			if realClass == "DRUID" and realSpec == "Feral Combat" and not JimJimGearDB.Override then
				JimJimGearPrint("JimJimGear: Feral Combat defaults to melee DPS weights.  If you are tanking as Bear, enable \"Override specialization\" in \"/jjg\" and select \"Druid: Guardian\".", 0)
			end
		end
	elseif (param1 == "verbosity") or (param1 == "allowedverbosity") then
		JimJimGearSetAllowedVerbosity(param2)
	elseif ((param1 == "setspec") or
	(param1 == "overridespec") or
	(param1 == "overridespecialization") or
	(param1 == "specoverride")) then
		local params = param2..(string.len(param3)>0 and " "..param3 or "")..(string.len(param4)>0 and " "..param4 or "")..(string.len(param5)>0 and " "..param5 or "")
		local localizedClassName, spec = string.match(params, "^\"?([^:\"]-): ([^:\"]+)\"?$")
		local class = JimJimGearReverseClassList[localizedClassName]
		if class and JimJimGearDefaultWeights[class][spec] then
			local overridespec = localizedClassName..": "..spec
			JimJimGearDB.OverrideSpec = overridespec
			if JimJimGearOverrideSpecDropdown then
				JimJimGearOverrideSpecDropdown:SetValue(overridespec)
			end
			JimJimGearPrint("JimJimGear: "..(JimJimGearDB.Override and "" or "While \"Override specialization\" is enabled, ").."JimJimGear will now use "..RAID_CLASS_COLORS[class]:WrapTextInColorCode(overridespec).." weights to evaluate gear.",0)
		else
			JimJimGearPrint("JimJimGear: Unrecognized command. Usage: \"/jjg overridespec [class]: [spec]\" (example: \"/jjg overridespec Hunter: Beast Mastery\")",0)
		end
	elseif ((param1 == "pawnscale") or
	(param1 == "setpawnscale") or
	(param1 == "setscale") or
	(param1 == "scaleoverride")) then
		-- JimJimGearItemInfoCache = {}
		if PawnIsReady then
			if PawnIsReady() then
				local userPawnScaleName = param2..(string.len(param3)>0 and " "..param3 or "")..(string.len(param4)>0 and " "..param4 or "")..(string.len(param5)>0 and " "..param5 or "")
				if string.len(userPawnScaleName) == 0 then
					JimJimGearPrint("JimJimGear: Usage: \"/jjg pawnscale [Pawn scale name]\" (example: \"/jjg pawnscale Hunter: Beast Mastery\")",0)
					return
				end
				local truePawnScaleName, pawnScaleLocalizedName = JimJimGearGetPawnScaleName(userPawnScaleName)
				if PawnDoesScaleExist(truePawnScaleName) then
					JimJimGearDB.PawnScale = userPawnScaleName
					if JimJimGearPawnScaleDropdown then
						setDropdownText(JimJimGearPawnScaleDropdown, JimJimGearDB.PawnScale)
					end

					JimJimGearPrint("JimJimGear: "..(JimJimGearDB.UsePawn and "" or "While using Pawn is enabled, ").."JimJimGear will now use the \""..PawnGetScaleColor(truePawnScaleName)..(pawnScaleLocalizedName or truePawnScaleName)..FONT_COLOR_CODE_CLOSE.."\" Pawn scale to evaluate gear.",0)
				else
					JimJimGearPrint("JimJimGear: According to Pawn, a Pawn scale named \""..userPawnScaleName.."\" does not exist.",0)
				end
			else
				JimJimGearPrint("JimJimGear: Pawn is not ready yet.",0)
			end
		else
			JimJimGearPrint("JimJimGear: Pawn is not installed.",0)
		end
	elseif (param1 == "") then
		if InCombatLockdown() then
			--opening the settings panel is a restricted action in combat on modern clients
			JimJimGearPrint("JimJimGear: The options menu can't be opened in combat.  Type \"/jjg\" again after combat.", 0)
		elseif Settings and Settings.OpenToCategory then
			local categoryID = optionsCategory and optionsCategory.GetID and optionsCategory:GetID()
			if not categoryID then
				--category registered natively: find it by the name it was registered with
				for _, category in next, SettingsPanel:GetAllCategories() do
					if category.name == optionsMenuParent.name then
						assert(not categoryID, 'found multiple instances of the same category')
						categoryID = category:GetID()
					end
				end
			end
			Settings.OpenToCategory(categoryID)
		else
			if not InterfaceAddOnsList_Update then
				InterfaceOptionsFrame_OpenToCategory(optionsMenu)
			end
			InterfaceOptionsFrame_OpenToCategory(optionsMenu)
		end
	else
		shouldPrintHelp = true
	end
end

function JimJimGearPrintHelp()
	JimJimGearPrint("JimJimGear: "..((param1 == "help") and "" or "Unrecognized command.  ").."Recognized commands:", 0)
	JimJimGearPrint("JimJimGear:    '/jjg': options menu", 0)
	JimJimGearPrint("JimJimGear:    '/jjg help': command line help", 0)
	JimJimGearPrint("JimJimGear:    '/jjg scan': scan all bags for gear upgrades", 0)
	JimJimGearPrint("JimJimGear:    '/jjg spec': get name of current talent specialization", 0)
	JimJimGearPrint("JimJimGear:    '/jjg [gear/toggle]/[enable/on/start]/[disable/off/stop]': toggle automatic gearing", 0)
	JimJimGearPrint("JimJimGear:    '/jjg roll [enable/on/start]/[disable/off/stop]': toggle automatic loot rolling", 0)
	JimJimGearPrint("JimJimGear:    '/jjg bind [enable/on/start]/[disable/off/stop]': toggle automatic soul-binding confirmation", 0)
	JimJimGearPrint("JimJimGear:    '/jjg neverneed [enable/on/start]/[disable/off/stop]': toggle preventing automatically rolling NEED", 0)
	JimJimGearPrint("JimJimGear:    '/jjg quest [enable/on/start]/[disable/off/stop]': toggle automatically accepting quests", 0)
	JimJimGearPrint("JimJimGear:    '/jjg turnin [enable/on/start]/[disable/off/stop]': toggle automatically completing quests which do not award items", 0)
	JimJimGearPrint("JimJimGear:    '/jjg party [enable/on/start]/[disable/off/stop]': toggle automatic acceptance of party invitations", 0)
	JimJimGearPrint("JimJimGear:    '/jjg tooltip [toggle/show/hide]': toggle showing score in item tooltips", 0)
	JimJimGearPrint("JimJimGear:    '/jjg reasons [toggle/show/hide]': toggle showing won't-auto-equip reasons in item tooltips", 0)
	JimJimGearPrint("JimJimGear:    '/jjg bis [toggle/show/hide]': toggle showing Pre-Raid & Tier 1 BiS ranks in item tooltips", 0)
	JimJimGearPrint("JimJimGear:    '/jjg bisclass [on/off]' or '/jjg bisspec [on/off]' or '/jjg bistop10 [on/off]': filter BiS tooltip rows", 0)
	JimJimGearPrint("JimJimGear:    '/jjg compare [enable/on/start]/[disable/off/stop]': toggle always comparing gear", 0)
	JimJimGearPrint("JimJimGear:    '/jjg override [enable/on/start]/[disable/off/stop]': toggle specialization override", 0)
	JimJimGearPrint("JimJimGear:    '/jjg overridespec [class]: [spec]': set override spec to \"[class]: [spec]\"",0)
	JimJimGearPrint("JimJimGear:    '/jjg pvp [enable/on/start]/[disable/off/stop]' or '/jjg pve' or '/jjg mode [pve/pvp]': switch between PvE and PvP stat weights", 0)
	JimJimGearPrint("JimJimGear:    '/jjg pawn [enable/on/start]/[disable/off/stop]': toggle using Pawn scales", 0)
	JimJimGearPrint("JimJimGear:    '/jjg pawnscale [Pawn scale name]': set Pawn scale override to the specifed Pawn scale", 0)
	JimJimGearPrint("JimJimGear:    '/jjg sell [enable/on/start]/[disable/off/stop]': toggle automatic selling of grey items", 0)
	JimJimGearPrint("JimJimGear:    '/jjg repair [enable/on/start]/[disable/off/stop]': toggle automatic repairing", 0)
	JimJimGearPrint("JimJimGear:    '/jjg verbosity [0/1/2/3]': set allowed verbosity level; valid levels are: 0 ("..JimJimGearGetAllowedVerbosityName(0).."), 1 ("..JimJimGearGetAllowedVerbosityName(1).."), 2 ("..JimJimGearGetAllowedVerbosityName(2).."), 3 ("..JimJimGearGetAllowedVerbosityName(3)..")", 0)
end

function JimJimGearSetAllowedVerbosity(allowedverbosity)
	allowedverbosity = tonumber(allowedverbosity)
	if type(allowedverbosity) ~= "number" then
		JimJimGearPrint("JimJimGear: The current allowed verbosity level is "..tostring(JimJimGearDB.AllowedVerbosity).." ("..JimJimGearGetAllowedVerbosityName(JimJimGearDB.AllowedVerbosity).."). Valid levels are: 0 ("..JimJimGearGetAllowedVerbosityName(0).."), 1 ("..JimJimGearGetAllowedVerbosityName(1).."), 2 ("..JimJimGearGetAllowedVerbosityName(2).."), 3 ("..JimJimGearGetAllowedVerbosityName(3)..").", 0)
		return
	end

	if allowedverbosity < 0 or allowedverbosity > 3 then
		JimJimGearPrint("JimJimGear: That is an invalid allowed verbosity level. Valid levels are: 0 ("..JimJimGearGetAllowedVerbosityName(0).."), 1 ("..JimJimGearGetAllowedVerbosityName(1).."), 2 ("..JimJimGearGetAllowedVerbosityName(2).."), 3 ("..JimJimGearGetAllowedVerbosityName(3)..").", 0)
		return
	else
		JimJimGearDB.AllowedVerbosity = allowedverbosity
		JimJimGearPrint("JimJimGear: Allowed verbosity level is now: "..tostring(JimJimGearDB.AllowedVerbosity).." ("..JimJimGearGetAllowedVerbosityName(JimJimGearDB.AllowedVerbosity)..").", 0)
	end
end

function JimJimGearGetContainerItemInfo(bagIndex, bagSlot)
	if GetContainerItemInfo then
		local _, count, locked, quality, _, _, link = GetContainerItemInfo(bagIndex, bagSlot)
		if (link) then
			return count, locked, link
		end
	elseif C_Container and C_Container.GetContainerItemInfo then
		local itemInfo = C_Container.GetContainerItemInfo(bagIndex, bagSlot)
		if itemInfo then
			return itemInfo.stackCount, itemInfo.isLocked, itemInfo.hyperlink
		end
	end
end

local function JimJimGearFormatToPattern(fmt)
	if not fmt then return nil end
	local pattern = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
	pattern = pattern:gsub("%%%d*%%%$s", "(.+)")
	pattern = pattern:gsub("%%s", "(.+)")
	pattern = pattern:gsub("%%%d*%%%$d", "%%d+")
	pattern = pattern:gsub("%%d", "%%d+")
	return "^"..pattern.."$"
end

local function JimJimGearBuildLootPatterns(globalNames)
	local patterns = {}
	for _, name in ipairs(globalNames) do
		local pattern = JimJimGearFormatToPattern(_G[name])
		if pattern then
			table.insert(patterns, pattern)
		end
	end
	return patterns
end

local JimJimGearSelfLootPatterns = JimJimGearBuildLootPatterns({
	"LOOT_ITEM_SELF_MULTIPLE",
	"LOOT_ITEM_PUSHED_SELF_MULTIPLE",
	"LOOT_ITEM_CREATED_SELF_MULTIPLE",
	"LOOT_ITEM_BONUS_ROLL_SELF_MULTIPLE",
	"LOOT_ITEM_SELF",
	"LOOT_ITEM_PUSHED_SELF",
	"LOOT_ITEM_CREATED_SELF",
	"LOOT_ITEM_BONUS_ROLL_SELF",
	"LOOT_ITEM_REFUND",
})

local JimJimGearIgnoreLootPatterns = JimJimGearBuildLootPatterns({
	"LOOT_ITEM_MULTIPLE",
	"LOOT_ITEM",
	"LOOT_ITEM_PUSHED_MULTIPLE",
	"LOOT_ITEM_PUSHED",
	"LOOT_ITEM_CREATED_MULTIPLE",
	"LOOT_ITEM_CREATED",
	"LOOT_ITEM_BONUS_ROLL_MULTIPLE",
	"LOOT_ITEM_BONUS_ROLL",
	"LOOT_ROLL_ALL_PASSED",
	"LOOT_ROLL_PASSED",
	"LOOT_ROLL_PASSED_AUTO",
	"LOOT_ROLL_PASSED_AUTO_FEMALE",
	"LOOT_ROLL_PASSED_SELF",
	"LOOT_ROLL_PASSED_SELF_AUTO",
	"LOOT_ROLL_GREED",
	"LOOT_ROLL_GREED_SELF",
	"LOOT_ROLL_NEED",
	"LOOT_ROLL_NEED_SELF",
	"LOOT_ROLL_DISENCHANT",
	"LOOT_ROLL_DISENCHANT_SELF",
	"LOOT_ROLL_ROLLED_GREED",
	"LOOT_ROLL_ROLLED_NEED",
	"LOOT_ROLL_ROLLED_DE",
	"LOOT_ROLL_WON",
	"LOOT_ROLL_YOU_WON",
	"LOOT_ROLL_WON_NO_SPAM_GREED",
	"LOOT_ROLL_WON_NO_SPAM_NEED",
	"LOOT_ROLL_WON_NO_SPAM_DE",
	"LOOT_ROLL_YOU_WON_NO_SPAM_GREED",
	"LOOT_ROLL_YOU_WON_NO_SPAM_NEED",
	"LOOT_ROLL_YOU_WON_NO_SPAM_DE",
})

JimJimGearFrame:SetScript("OnEvent", function (this, event, arg1, arg2, arg3, arg4, arg5, arg6, arg7, arg8, arg9, arg10, arg11, arg12, ...)

	--turning in a quest takes the same steps up to the reward screen whether or not it awards items, so either completion option opens completed quests and continues past the progress screen
	local shouldAdvanceQuestTurnIns = JimJimGearDB.AutoCompleteNonItemQuests or JimJimGearDB.AutoCompleteItemQuests
	if (event == "QUEST_ACCEPT_CONFIRM") then --another group member starts a quest (like an escort)
		if (JimJimGearDB.AutoAcceptQuests) then
			ConfirmAcceptQuest()
		end
	elseif (event == "QUEST_DETAIL") then
		if (JimJimGearDB.AutoAcceptQuests) then
			QuestDetailAcceptButton_OnClick()
		end
	elseif (event == "GOSSIP_SHOW") then
		--active quests
		if (shouldAdvanceQuestTurnIns) then
			for i = 1, C_GossipInfo.GetNumActiveQuests() do
				local quest = C_GossipInfo.GetActiveQuests()[i]
				if (quest["isComplete"]==true) then
					C_GossipInfo.SelectActiveQuest(quest.questID)
				end
			end
		end
		--available quests
		if (JimJimGearDB.AutoAcceptQuests) then
			for i = 1, C_GossipInfo.GetNumAvailableQuests() do
				local quest = C_GossipInfo.GetAvailableQuests()[i]
				if (quest["isTrivial"]==false) then
					C_GossipInfo.SelectAvailableQuest(quest.questID)
				end
			end
		end
	elseif (event == "QUEST_GREETING") then
		--active quests
		if (shouldAdvanceQuestTurnIns) then
			for i = 1, GetNumActiveQuests() do
				local title, isComplete = GetActiveTitle(i)
				if (isComplete) then
					SelectActiveQuest(i)
				end
			end
		end
		--available quests
		if (JimJimGearDB.AutoAcceptQuests) then
			for i = 1, C_GossipInfo.GetNumAvailableQuests() do
				local quest = C_GossipInfo.GetAvailableQuests()[i]
				if (not quest.isTrivial) then
					C_GossipInfo.SelectAvailableQuest(quest.questID)
				end
			end
		end
	elseif (event == "QUEST_PROGRESS") then
		if (shouldAdvanceQuestTurnIns and IsQuestCompletable()) then
			CompleteQuest()
		end
	end
	if (event == "QUEST_COMPLETE") then
		local rewards = GetNumQuestChoices()
		if (not rewards or rewards == 0) then
			if (JimJimGearDB.AutoCompleteNonItemQuests) then
				GetQuestReward()
			end
		elseif (JimJimGearDB.AutoCompleteItemQuests) then
			--choose a quest reward
			local questRewardIDs = {}
			local itemLinkMissing
			for i = 1, rewards do
				local itemLink = GetQuestItemLink("choice", i)
				if (not itemLink) then
					itemLinkMissing = 1
					JimJimGearPrint("JimJimGear: No item link received from the server. To automatically choose a reward, you can try reopening quest rewards menu.", 0)
				else
					local _, _, Color, Ltype, id, Enchant, Gem1, Gem2, Gem3, Gem4, Suffix, Unique, LinkLvl, Name = string.find(itemLink, "|?c?f?f?(%x*)|?H?([^:]*):?(%d+):?(%d*):?(%d*):?(%d*):?(%d*):?(%d*):?(%-?%d*):?(%-?%d*):?(%d*)|?h?%[?([^%[%]]*)%]?|?h?|?r?")
					questRewardIDs[i] = id
				end
			end
			if not itemLinkMissing then
				--only turn in once a reward was actually chosen; GetQuestReward(nil) on a quest with choices is undefined
				local chosenReward = JimJimGearConsiderAllItems(nil, questRewardIDs)
				if chosenReward then
					GetQuestReward(chosenReward)
				else
					JimJimGearPrint("JimJimGear: Could not choose a quest reward automatically; please choose one manually.", 0)
				end
			end
		end
	end

	if (JimJimGearDB.AutoAcceptPartyInvitations) then
		if (event == "PARTY_INVITE_REQUEST") then
			JimJimGearPrint("JimJimGear: Automatically accepting party invite.", 1)
			AcceptGroup()
			pcall(JimJimGearFrame.RegisterEvent,JimJimGearFrame,"GROUP_ROSTER_UPDATE")
		elseif (event == "GROUP_ROSTER_UPDATE") then --for closing the invite window once I have joined the group
			StaticPopup_Hide("PARTY_INVITE")
			pcall(JimJimGearFrame.UnregisterEvent,JimJimGearFrame,"GROUP_ROSTER_UPDATE")
		end
	end

	if (event == "PLAYER_SPECIALIZATION_CHANGED" and arg1 == "player") or (IS_WOW_FOREVER and (event == "TRAIT_CONFIG_UPDATED" or event == "PLAYER_TALENT_UPDATE")) then
		local prevWeighting = JimJimGearCurrentWeighting
		JimJimGearSetStatWeights()
		if (event == "PLAYER_SPECIALIZATION_CHANGED") or (JimJimGearCurrentWeighting ~= prevWeighting) then
			local localizedClass, class, spec = JimJimGearGetClassAndSpec()
			JimJimGearPrint("JimJimGear: Talent specialization changed.  Considering all items for gear that's better suited for "..RAID_CLASS_COLORS[class]:WrapTextInColorCode(spec.." "..localizedClass)..".", 2)
			JimJimGearConsiderAllItems()
		end
	elseif event == "PLAYER_EQUIPMENT_CHANGED" or event == "BAG_CONTAINER_UPDATE" then
		JimJimGearQueueLocalUpdate()
	elseif event == "MERCHANT_CLOSED" or event == "PLAYER_LEVEL_UP" then
		if event == "MERCHANT_CLOSED" then
			JimJimGearStopSellingGreys()
		end
		-- Scan after the merchant closes (not during selling, so bag slots stay stable) and after leveling up.
		JimJimGearQueueScan()
	elseif event == "UI_ERROR_MESSAGE" then
		--in client versions before the original 7.0.3, the message is the only arg; in later mainline clients, and in classic clients since 1.13.2, a message type is the first arg
		JimJimGearHandleSellingError((type(arg1) == "string") and arg1 or arg2)
	elseif event == "START_LOOT_ROLL" then
		local link = GetLootRollItemLink(arg1)
		JimJimGearHandleLootRoll(link, arg1)
	elseif event == "CONFIRM_LOOT_ROLL" or event == "CONFIRM_DISENCHANT_ROLL" then
		if JimJimGearDB.AutoLootRoll or JimJimGearDB.AutoRollOnBoEBlues or JimJimGearDB.AutoRollOnEpics then
			ConfirmLootRoll(arg1, arg2)
		end
	elseif event == "CHAT_MSG_LOOT" then --when receiving a new item
		--ignore loot events sent for other players (arg12 is the sender's GUID when present)
		if arg12 and arg12 ~= "" and (not (issecretvalue and issecretvalue(arg12))) and arg12 ~= UnitGUID("player") then
			return
		end
		local message = arg1
		--loot messages are secret values in dungeons, raids and encounters under the Midnight addon restrictions
		--(Retail 12, WoW Forever); they can't be matched then, so just scan the bags for the new item
		if issecretvalue and issecretvalue(message) then
			JimJimGearQueueScan()
			return
		end

		local link
		for _, pattern in ipairs(JimJimGearSelfLootPatterns) do
			link = message:match(pattern)
			if link then break end
		end

		local linkInvType
		if link then
			linkInvType = C_Item.GetItemInventoryTypeByID(link)
			if linkInvType then
				-- if it's not gear, return early to avoid scanning for upgrades
				if (linkInvType == Enum.InventoryType.IndexNonEquipType) then
					JimJimGearPrint("JimJimGear: Skipping scan because looted item "..link.." is not equippable gear.", 3)
					return
				--make sure a fishing pole isn't replaced while fishing
				elseif (JimJimGearIsInvTypeWeapon(linkInvType) and JimJimGearIsMainHandAFishingPole()) then
					JimJimGearPrint("JimJimGear: Skipping scan because "..link.." is a weapon and a fishing pole is equipped. This is intentional to prevent replacing fishing poles while fishing.", 3)
					return
				end
			else
				JimJimGearPrint("JimJimGear: No inventory type was found for looted item "..link.." from CHAT_MSG_LOOT event message \""..message.."\". Scanning anyway in case it was gear.", 3)
			end
		else
			for _, pattern in ipairs(JimJimGearIgnoreLootPatterns) do
				if message:match(pattern) then
					JimJimGearPrint("JimJimGear: Skipping scan for non-self or loot-roll message \""..message.."\".", 3)
					return
				end
			end
			JimJimGearPrint("JimJimGear: No item link was found in CHAT_MSG_LOOT event message \""..message.."\". Scanning anyway in case the looted item was gear.", 3)
		end

		JimJimGearQueueScan()
	elseif (event == "EQUIP_BIND_CONFIRM") or
	(event == "EQUIP_BIND_REFUNDABLE_CONFIRM") or
	(event == "EQUIP_BIND_TRADEABLE_CONFIRM") then
		local rarity = Item:CreateFromItemLocation(C_Cursor.GetCursorItem()):GetItemQuality()
		if rarity == nil then return end
		if ((rarity ~= 3) and (rarity ~= 4) and (JimJimGearDB.AutoConfirmBinding == true)) or
		((rarity == 3) and (JimJimGearDB.AutoConfirmBindingBlues == true)) or
		((rarity == 4) and (JimJimGearDB.AutoConfirmBindingEpics == true)) then
			EquipPendingItem(arg1)
		end
	elseif event == "MERCHANT_SHOW" then
		if (JimJimGearDB.AutoSellGreys == true) then
			JimJimGearStartSellingGreys()
		end
		if (JimJimGearDB.AutoRepair == true) then
			-- repair all gear
			local cashString = JimJimGearCashToString(GetRepairAllCost())
			if IS_WOW_FOREVER or TOC_VERSION_CURRENT >= TOC_VERSION_TBC then --WoW Forever has guild banks despite its 1.x interface number
				if (GetRepairAllCost() > 0) then
					if (CanGuildBankRepair()) then
						RepairAllItems(1) --guild repair
						--fix this.  it doesn't see 0 yet, even if it repaired
						if (GetRepairAllCost() == 0) then
							JimJimGearPrint("JimJimGear: Repaired all items for "..cashString.." using guild funds.", 1)
						end
					end
				end
			end
			if (GetRepairAllCost() > 0) then
				if (GetRepairAllCost() <= GetMoney()) then
					JimJimGearPrint("JimJimGear: Repaired all items for "..cashString..".", 1)
					RepairAllItems()
				elseif (GetRepairAllCost() > GetMoney()) then
					JimJimGearPrint("JimJimGear: Not enough money to repair all items ("..cashString..").", 0)
				end
			end
		end
	elseif event ~= "ADDON_LOADED" then
		JimJimGearPrint("JimJimGear: event fired: "..event, 3)
	end
end)

function JimJimGearDecideRoll(link, lootRollID)
	if not JimJimGearCurrentWeighting then JimJimGearSetStatWeights() end
	if JimJimGearCurrentWeighting then
		local rollDecision = nil
		local canNeed = lootRollID and select(6,GetLootRollItemInfo(lootRollID)) or 1
		local lootRollItemID = GetItemInfoInstant(link)
		local rollItemInfo = JimJimGearReadItemInfo(nil, nil, nil, nil, nil, link)
		local reason = rollItemInfo.reason or "(no reason set)"
		local wouldNeed = JimJimGearConsiderAllItems(lootRollItemID, nil, rollItemInfo, true)
		if (JimJimGearDB.RollOnNonGearLoot == false)
		and (not rollItemInfo.isGear)
		and (not rollItemInfo.isMount) then
			JimJimGearPrint("JimJimGear: "..rollItemInfo.link.." is not gear and \"Roll on non-gear loot\" is disabled, so not rolling.", 3)
			--local rollDecision is nil, so no roll
		elseif wouldNeed and canNeed then
			if rollItemInfo.Within5levels or (rollItemInfo.isMount and (not rollItemInfo.alreadyKnown)) or (not rollItemInfo.unusable) then
				local maxNumberOfCopiesAllowedToNeed = (rollItemInfo.unique or (rollItemInfo.isMount and (not rollItemInfo.alreadyKnown))) and 1
					or rollItemInfo.numEquippable
					or #rollItemInfo.validGearSlots
				local numberOfCopiesOwned = GetItemCount(rollItemInfo.id, true)
				if numberOfCopiesOwned >= maxNumberOfCopiesAllowedToNeed then
					JimJimGearPrint("JimJimGear: "..rollItemInfo.link.." is "..(rollItemInfo.isMount and "a mount" or "an upgrade usable within 5 levels")..", but you already have "..tostring(numberOfCopiesOwned).." cop"..(numberOfCopiesOwned == 1 and "y" or "ies")..", so rolling "..RED_FONT_COLOR_CODE.."GREED"..FONT_COLOR_CODE_CLOSE..".",3)
					rollDecision = 2 --greed
				else
					rollDecision = 1 --need
				end
			else
				rollDecision = 1 --need
			end
		else
			rollDecision = 2 --greed
			if (wouldNeed and not canNeed) then
				JimJimGearPrint("JimJimGear: Would roll NEED, but NEED is not an option for "..rollItemInfo.link..".", 1)
			end
		end
		return rollDecision, rollItemInfo, reason
	else
		local localizedClass, class, spec = JimJimGearGetClassAndSpec()
		JimJimGearPrint("JimJimGear: No weighting set for "..RAID_CLASS_COLORS[class]:WrapTextInColorCode(spec.." "..localizedClass)..".", 0)
	end
end

function JimJimGearHandleLootRoll(link, lootRollID)
	local item = Item:CreateFromItemLink(link)
	item:ContinueOnItemLoad(function()
		JimJimGearHandleLootRollCallback(link, lootRollID)
	end)
end

function JimJimGearHandleLootRollCallback(link, lootRollID)
		local rollDecision, rollItemInfo, reason = JimJimGearDecideRoll(link, lootRollID)
		if not rollItemInfo then
			JimJimGearPrint("JimJimGear: Error: Could not read item info for "..(link and link or "the rollable loot")..".", 0)
		elseif rollItemInfo.unusable then
			JimJimGearPrint("JimJimGear: "..link.." will not be equipped.  "..reason, 1)
		end
		if rollDecision then
			local newAction = {}
			newAction.action = "roll"
			newAction.t = GetTime() --roll right away
			newAction.rollID = lootRollID
			newAction.rollType = rollDecision
			newAction.info = rollItemInfo
			table.insert(JimJimGearActionQueue, newAction)
		end
end

-- from Attrition addon
function JimJimGearCashToString(cash)
	if not cash then return "" end

	local gold   = floor(cash / (100 * 100))
	local silver = math.fmod(floor(cash / 100), 100)
	local copper = math.fmod(floor(cash), 100)
	gold         = gold   > 0 and "|cffeeeeee"..gold  .."|r|cffffd700g|r" or ""
	silver       = silver > 0 and "|cffeeeeee"..silver.."|r|cffc7c7cfs|r" or ""
	copper       = copper > 0 and "|cffeeeeee"..copper.."|r|cffeda55fc|r" or ""
	copper       = (silver ~= "" and copper ~= "") and " "..copper or copper
	silver       = (gold   ~= "" and silver ~= "") and " "..silver or silver

	return gold..silver..copper
end

--reads item IDs from text containing item IDs and item links, in order and without duplicates
function JimJimGearParseItemIDList(text)
	--item links hold other numbers too (enchants, bonus IDs, digits in item names), so reduce each link to its item ID first
	text = string.gsub(text, "|c[^|]*|Hitem:(%d+)[^|]*|h.-|h|r", " %1 ")
	text = string.gsub(text, "|Hitem:(%d+)[^|]*|h.-|h", " %1 ")
	local itemIDs, isListed = {}, {}
	for itemIDText in string.gmatch(text, "%d+") do
		local itemID = tonumber(itemIDText)
		if (itemID > 0) and (not isListed[itemID]) then
			isListed[itemID] = true
			table.insert(itemIDs, itemID)
		end
	end
	return itemIDs
end

--greys which have a sell price but which vendors refuse to buy
JimJimGearUnsellableGreyItemIDs = {
	[200590] = true, --Carefully Rolled Message
	[200592] = true, --Dirty Old Satchel
	[200593] = true, --Sealed Expedition Note
	[200594] = true, --Thaelin's Second Favorite Comb
	[200595] = true, --Odorous Parchment
	[200596] = true, --Letter from Thaelin Darkanvil
	[200606] = true, --Previously Owned Map
	[228431] = true, --Rock Buddy
}

--greys which Keeper Ta'hult in Oribos takes as payment for the Baubleworm pets
JimJimGearKeeperTahultPetGreyItemIDs = {
	[3300] = true, --Rabbit's Foot
	[3670] = true, --Large Slimy Bone
	[6150] = true, --A Frayed Knot
	[11406] = true, --Rotting Bear Carcass
	[11944] = true, --Dark Iron Baby Booties
	[25402] = true, --The Stoppable Force
	[36812] = true, --Ground Gear
	[62072] = true, --Robble's Wobbly Staff
	[67410] = true, --Very Unlucky Rock
}

--state of selling greys at the open vendor; nil while not selling
local greySelling

--returns the sale value and link of the item in a bag slot if it should be sold to a vendor, or nil to keep it
function JimJimGearGetItemSaleValue(bag, slot)
	local count, locked, link = JimJimGearGetContainerItemInfo(bag, slot)
	if (not link) or locked then return end
	--battle pets have battlepet: links and can't be sold
	local itemID = tonumber(string.match(link, "item:(%d+)"))
	if not itemID then return end
	local _, _, quality, _, _, _, _, _, _, _, sellPrice, classID = GetItemInfo(link)
	if (not quality) or (not sellPrice) or (sellPrice <= 0) then return end

	local isListed = greySelling.listedItemIDs[itemID]
	if quality == 0 then
		if isListed
		or JimJimGearUnsellableGreyItemIDs[itemID]
		or (JimJimGearDB.KeepKeeperTahultPetItems and JimJimGearKeeperTahultPetGreyItemIDs[itemID])
		or greySelling.merchantCostItemIDs[itemID] then
			return
		end
		if JimJimGearDB.KeepUnboundGreyGear and ((classID == Enum.ItemClass.Weapon) or (classID == Enum.ItemClass.Armor)) then
			local isBound
			if C_Item and C_Item.IsBound and ItemLocation then
				isBound = C_Item.IsBound(ItemLocation:CreateFromBagAndSlot(bag, slot))
			else
				isBound = JimJimGearItemContainsText(bag, slot, ITEM_SOULBOUND)
			end
			if not isBound then return end
		end
	elseif not ((quality == 1) and isListed) then
		return
	end

	if greySelling.upgradeBagSlots[bag..":"..slot] then return end
	--an item whose tooltip can't be read can't be ruled out as a quest item
	local isQuestItem, isTooltipUnreadable = JimJimGearIsQuestItem(bag, slot)
	if isQuestItem or isTooltipUnreadable then return end

	return sellPrice * count, link
end

--counts sales which went through, judging by the item having left its bag slot; returns whether any sale is still pending
function JimJimGearSettleGreySales()
	local isAnySalePending = false
	for _, sale in pairs(greySelling.sales) do
		if not sale.isSold then
			local _, locked, link = JimJimGearGetContainerItemInfo(sale.bag, sale.slot)
			if link ~= sale.link then
				sale.isSold = true
				greySelling.soldValue = greySelling.soldValue + sale.value
				greySelling.soldCount = greySelling.soldCount + 1
			elseif locked then
				isAnySalePending = true
			end
		end
	end
	return isAnySalePending
end

--sells everything that should be sold and returns whether selling needs another pass
function JimJimGearSellGreysPass()
	local needsAnotherPass = JimJimGearSettleGreySales()
	for bag = 0, (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS) do
		for slot = 1, GetContainerNumSlots(bag) do
			local value, link = JimJimGearGetItemSaleValue(bag, slot)
			if value then
				local saleKey = bag..":"..slot..":"..link
				local sale = greySelling.sales[saleKey]
				if not sale then
					sale = { bag = bag, slot = slot, link = link, value = value, attempts = 0 }
					greySelling.sales[saleKey] = sale
				end
				if sale.attempts < 10 then
					sale.attempts = sale.attempts + 1
					UseContainerItem(bag, slot)
					needsAnotherPass = true
				end
			end
		end
	end
	return needsAnotherPass
end

function JimJimGearStartSellingGreys()
	if greySelling then JimJimGearStopSellingGreys() end
	if IsShiftKeyDown() then
		JimJimGearPrint("JimJimGear: Not selling greys this time because Shift was held while opening the vendor.", 2)
		return
	end

	greySelling = {
		sales = {},
		soldValue = 0,
		soldCount = 0,
		listedItemIDs = {},
		merchantCostItemIDs = {},
		upgradeBagSlots = {},
	}
	for _, itemID in ipairs(JimJimGearParseItemIDList(JimJimGearDB.SellGreysExclusions)) do
		greySelling.listedItemIDs[itemID] = true
	end
	--keep items this vendor takes as payment for its goods
	for merchantIndex = 1, GetMerchantNumItems() do
		for costIndex = 1, (GetMerchantItemCostInfo(merchantIndex) or 0) do
			local _, _, costLink = GetMerchantItemCostItem(merchantIndex, costIndex)
			local costItemID = costLink and tonumber(string.match(costLink, "item:(%d+)"))
			if costItemID then
				greySelling.merchantCostItemIDs[costItemID] = true
			end
		end
	end
	--keep greys which JimJimGear would equip as upgrades
	JimJimGearUpdateBestItems()
	for _, bestItem in pairs(JimJimGearBestItems) do
		if bestItem.bag and bestItem.slot then
			greySelling.upgradeBagSlots[bestItem.bag..":"..bestItem.slot] = true
		end
	end

	JimJimGearFrame:RegisterEvent("UI_ERROR_MESSAGE")
	table.insert(JimJimGearActionQueue, { action = "sellgreys", t = 0.0 })
end

function JimJimGearStopSellingGreys(reason)
	if not greySelling then return end
	JimJimGearSettleGreySales()
	JimJimGearFrame:UnregisterEvent("UI_ERROR_MESSAGE")
	if greySelling.soldCount > 0 then
		JimJimGearPrint("JimJimGear: Sold "..greySelling.soldCount.." grey item"..((greySelling.soldCount == 1) and "" or "s").." for "..JimJimGearCashToString(greySelling.soldValue)..".", 1)
	end
	if reason then
		JimJimGearPrint("JimJimGear: Stopped selling greys because "..reason..".", 1)
	end
	greySelling = nil
end

function JimJimGearSellGreysTick()
	--using a bag item with no vendor open would use or equip it instead of selling it
	if not (MerchantFrame and MerchantFrame:IsShown()) then
		JimJimGearStopSellingGreys()
		return
	end
	if not JimJimGearSellGreysPass() then
		JimJimGearStopSellingGreys()
	else
		table.insert(JimJimGearActionQueue, { action = "sellgreys", t = 0.0 })
	end
end

function JimJimGearHandleSellingError(message)
	if (not greySelling) or (not message) or (issecretvalue and issecretvalue(message)) then return end
	if message == ERR_VENDOR_DOESNT_BUY then
		JimJimGearStopSellingGreys("this vendor doesn't buy items")
	elseif message == ERR_TOO_MUCH_GOLD then
		JimJimGearStopSellingGreys("you have max gold on this character")
	end
end

function JimJimGearIsQuestItem(container, slot)
	return JimJimGearItemContainsText(container, slot, ITEM_BIND_QUEST or "Quest Item")
end

--returns whether a left-side line of the bag item's tooltip is exactly the search text; the second return value is true when the tooltip couldn't be read
function JimJimGearItemContainsText(container, slot, search)
	JimJimGearTooltip:SetOwner(UIParent, "ANCHOR_NONE")
	JimJimGearTooltip:ClearLines()
	JimJimGearTooltip:SetBagItem(container, slot)
	for i=1, JimJimGearTooltip:NumLines() do
		local mytext = _G["JimJimGearTooltipTextLeft" .. i]
		if (mytext) then
			local text = mytext:GetText()
			--tooltip text can be a secret value under the Midnight addon restrictions; it can't be compared then
			if issecretvalue and issecretvalue(text) then
				return nil, true
			end
			if (text == search) then
				return 1
			end
		end
	end
	return nil
end

function JimJimGearUpdateEquippedItem(invSlot)
	local info, score
	info = JimJimGearReadItemInfo(invSlot)
	score = JimJimGearDetermineItemScore(info)
	JimJimGearEquippedItems[invSlot] = {}
	JimJimGearEquippedItems[invSlot].info = info
	JimJimGearEquippedItems[invSlot].score = score
	JimJimGearEquippedItems[invSlot].equipped = 1
end

function JimJimGearUpdateEquippedItems()
	JimJimGearSetStatWeights()
	-- JimJimGearItemInfoCache = {}
	JimJimGearEquippedItems = {}
	local info, score
	for invSlot = INVSLOT_FIRST_EQUIPPED, JimJimGearLastEquippableBagSlot do
		if invSlot <= INVSLOT_LAST_EQUIPPED or invSlot >= JimJimGearFirstEquippableBagSlot then
			JimJimGearUpdateEquippedItem(invSlot)
		end
	end

	--pretend the tabard slot is a separate slot for 2-handers
	if (JimJimGearEquippedItems[INVSLOT_MAINHAND] and
	JimJimGearEquippedItems[INVSLOT_MAINHAND].info and
	JimJimGearEquippedItems[INVSLOT_MAINHAND].info.is2hWeapon and
	(not ((weapons == "2hDW") and CanDualWield() and IsPlayerSpell(46917)))) then
		JimJimGearEquippedItems[INVSLOT_TABARD] = JimJimGearDeepCopy(JimJimGearEquippedItems[INVSLOT_MAINHAND])
		JimJimGearEquippedItems[INVSLOT_MAINHAND].info = { name = "nothing", empty = 1 }
		JimJimGearEquippedItems[INVSLOT_MAINHAND].score = 0
		JimJimGearEquippedItems[INVSLOT_MAINHAND].equipped = nil
	else
		JimJimGearEquippedItems[INVSLOT_TABARD] = {}
		JimJimGearEquippedItems[INVSLOT_TABARD].info = { name = "nothing", empty = 1 }
		JimJimGearEquippedItems[INVSLOT_TABARD].score = 0
		JimJimGearEquippedItems[INVSLOT_TABARD].equipped = nil
	end
end

function JimJimGearDeepCopy(object)
	local object_type = type(object)
	local newObject
	if object_type == 'table' then
		newObject = {}
		for orig_key, orig_value in next, object, nil do
			newObject[JimJimGearDeepCopy(orig_key)] = JimJimGearDeepCopy(orig_value)
		end
		setmetatable(newObject, JimJimGearDeepCopy(getmetatable(object)))
	else -- number, string, boolean, etc
		newObject = object
	end
	return newObject
end

function JimJimGearUpdateBestItems()
	JimJimGearUpdateEquippedItems()

	--set starting best scores from all equipped items
	JimJimGearBestItems = JimJimGearDeepCopy(JimJimGearEquippedItems)

	local info

	-- table to track whether an item's been added
	JimJimGearBestItemsAlreadyAdded = {}

	--consider all items in bags
	for bag = 0, NUM_BAG_SLOTS do
		local slotMax = GetContainerNumSlots(bag)
		for slot = 1, slotMax do
			info = JimJimGearReadItemInfo(nil, nil, bag, slot)
			-- JimJimGearPrint((info.link or info.name or "nil").." bag and slot: "..tostring(bag or "nil").." "..tostring(slot or "nil"),0)
			JimJimGearConsiderItem(info, bag, slot, nil)
		end
	end
end

function JimJimGearConsiderAllItems(lootRollItemID, questRewardIDs, arbitraryItemInfo, noActions)
	if (arbitraryItemInfo and arbitraryItemInfo.isMount and (not arbitraryItemInfo.alreadyKnown)) then
		return 1
	end

	local anythingBetter = nil

	JimJimGearUpdateBestItems()

	--consider item being rolled on (if any)
	if lootRollItemID and arbitraryItemInfo then
		JimJimGearConsiderItem(arbitraryItemInfo, nil, nil, 1)
	end

	--consider quest rewards (if any)
	if questRewardIDs and not noActions then
		for i = 1, GetNumQuestChoices() do
			local info = JimJimGearReadItemInfo(nil, nil, nil, nil, i)
			JimJimGearConsiderItem(info, nil, nil, nil, i)
		end
	end

	--create all future equip actions required (only if not rolling currently)
	if (not lootRollItemID and not questRewardIDs and not noActions) then
		for invSlot = INVSLOT_FIRST_EQUIPPED, JimJimGearLastEquippableBagSlot do
			if invSlot <= INVSLOT_LAST_EQUIPPED or invSlot >= JimJimGearFirstEquippableBagSlot then
				if invSlot == INVSLOT_MAINHAND or invSlot == INVSLOT_OFFHAND or invSlot == INVSLOT_TABARD then
					--skip weapons for now
				else
					local isSlotLocked = JimJimGearDB.LockGearSlots and JimJimGearDB.LockedGearSlots[invSlot].enabled
					local equippedInfo = JimJimGearEquippedItems[invSlot].info
					local equippedScore = JimJimGearEquippedItems[invSlot].score
					if (not JimJimGearBestItems[invSlot].equipped) then
						anythingBetter = 1
						JimJimGearPrint("JimJimGear: "..(JimJimGearBestItems[invSlot].info.link or JimJimGearBestItems[invSlot].info.name).." ("..string.format("%.2f", JimJimGearBestItems[invSlot].score)..") was determined to be better than "..(equippedInfo.link or equippedInfo.name).." ("..string.format("%.2f", equippedScore)..").  "..((JimJimGearDB.Enabled == true) and (isSlotLocked and "Would equip, but slot "..tostring(invSlot or "nil").." is locked." or "Equipping.") or "Would equip if automatic gear equipping was enabled."), isSlotLocked and 2 or 1)
						JimJimGearPrintItem(JimJimGearBestItems[invSlot].info)
						JimJimGearPrintItem(equippedInfo)
						if not isSlotLocked then
							local newAction = {}
							newAction.action = "equip"
							newAction.t = GetTime()
							newAction.container = JimJimGearBestItems[invSlot].bag
							newAction.slot = JimJimGearBestItems[invSlot].slot
							newAction.replaceSlot = invSlot
							newAction.info = JimJimGearBestItems[invSlot].info
							newAction.score = JimJimGearBestItems[invSlot].score
							table.insert(JimJimGearActionQueue, newAction)
						end
					end
				end
			end
		end
		--handle weapons (skip while a fishing pole is equipped so JimJimGear doesn't replace it or spam weapon upgrade messages while fishing)
		if not JimJimGearIsMainHandAFishingPole() then
			local isMainHandSlotLocked = JimJimGearDB.LockGearSlots and JimJimGearDB.LockedGearSlots[INVSLOT_MAINHAND].enabled
			local isOffHandSlotLocked = JimJimGearDB.LockGearSlots and JimJimGearDB.LockedGearSlots[INVSLOT_OFFHAND].enabled
			local isTwoHandEquipped = JimJimGearIsTwoHandEquipped()
			--equipping an off-hand while wearing a two-hander would unequip the main-hand weapon
			local isOffHandBlocked = isOffHandSlotLocked or (isTwoHandEquipped and isMainHandSlotLocked)
			if (JimJimGearBestItems[INVSLOT_MAINHAND].score + JimJimGearBestItems[INVSLOT_OFFHAND].score > JimJimGearBestItems[INVSLOT_TABARD].score)
			or (JimJimGearEquippedItems[INVSLOT_TABARD].info.unusable)
			or (((not JimJimGearBestItems[INVSLOT_MAINHAND].info.empty)
			or (not JimJimGearBestItems[INVSLOT_OFFHAND].info.empty))
			and JimJimGearBestItems[INVSLOT_TABARD].info.empty) then
				local extraDelay = 0
				local mainSwap, offSwap
				--main hand
				if (not JimJimGearBestItems[INVSLOT_MAINHAND].equipped) and (not JimJimGearBestItems[INVSLOT_MAINHAND].info.empty) then
					mainSwap = 1
					if not isMainHandSlotLocked then
						local newAction = {}
						newAction.action = "equip"
						newAction.t = GetTime()
						newAction.container = JimJimGearBestItems[INVSLOT_MAINHAND].bag
						newAction.slot = JimJimGearBestItems[INVSLOT_MAINHAND].slot
						newAction.replaceSlot = INVSLOT_MAINHAND
						newAction.info = JimJimGearBestItems[INVSLOT_MAINHAND].info
						newAction.score = JimJimGearBestItems[INVSLOT_MAINHAND].score
						table.insert(JimJimGearActionQueue, newAction)
						extraDelay = 0.5
					end
				end
				--off-hand
				if (not JimJimGearBestItems[INVSLOT_OFFHAND].equipped) and (not JimJimGearBestItems[INVSLOT_OFFHAND].info.empty) then
					offSwap = 1
					if not isOffHandBlocked then
						local newAction = {}
						newAction.action = "equip"
						newAction.t = GetTime() + extraDelay --do it after a longer delay
						newAction.container = JimJimGearBestItems[INVSLOT_OFFHAND].bag
						newAction.slot = JimJimGearBestItems[INVSLOT_OFFHAND].slot
						newAction.replaceSlot = INVSLOT_OFFHAND
						newAction.info = JimJimGearBestItems[INVSLOT_OFFHAND].info
						newAction.score = JimJimGearBestItems[INVSLOT_OFFHAND].score
						table.insert(JimJimGearActionQueue, newAction)
					end
				end
				if (mainSwap or offSwap) then
					anythingBetter = 1
					if (mainSwap and offSwap) then
						local isWeaponSwapLocked = isMainHandSlotLocked or isOffHandBlocked
						local lockedSlot = isMainHandSlotLocked and INVSLOT_MAINHAND or INVSLOT_OFFHAND
						if isTwoHandEquipped then
							local equippedMain = JimJimGearEquippedItems[INVSLOT_TABARD].info
							local mainScore = JimJimGearEquippedItems[INVSLOT_TABARD].score
							JimJimGearPrint("JimJimGear: "..(JimJimGearBestItems[INVSLOT_MAINHAND].info.link or JimJimGearBestItems[INVSLOT_MAINHAND].info.name).." ("..string.format("%.2f", JimJimGearBestItems[INVSLOT_MAINHAND].score)..") combined with "..(JimJimGearBestItems[INVSLOT_OFFHAND].info.link or JimJimGearBestItems[INVSLOT_OFFHAND].info.name).." ("..string.format("%.2f", JimJimGearBestItems[INVSLOT_OFFHAND].score)..") was determined to be better than "..(equippedMain.link or equippedMain.name).." ("..string.format("%.2f", mainScore)..").  "..((JimJimGearDB.Enabled == true) and (isWeaponSwapLocked and "Would equip, but slot "..tostring(lockedSlot or "nil").." is locked." or "Equipping.") or "Would equip if automatic gear equipping was enabled."), isWeaponSwapLocked and 2 or 1)
							JimJimGearPrintItem(JimJimGearBestItems[INVSLOT_MAINHAND].info)
							JimJimGearPrintItem(JimJimGearBestItems[INVSLOT_OFFHAND].info)
							JimJimGearPrintItem(equippedMain)
						else
							local equippedMain = JimJimGearEquippedItems[INVSLOT_MAINHAND].info
							local mainScore = JimJimGearEquippedItems[INVSLOT_MAINHAND].score
							local equippedOff = JimJimGearEquippedItems[INVSLOT_OFFHAND].info
							local offScore = JimJimGearEquippedItems[INVSLOT_OFFHAND].score
							JimJimGearPrint("JimJimGear: "..(JimJimGearBestItems[INVSLOT_MAINHAND].info.link or JimJimGearBestItems[INVSLOT_MAINHAND].info.name).." ("..string.format("%.2f", JimJimGearBestItems[INVSLOT_MAINHAND].score)..") combined with "..(JimJimGearBestItems[INVSLOT_OFFHAND].info.link or JimJimGearBestItems[INVSLOT_OFFHAND].info.name).." ("..string.format("%.2f", JimJimGearBestItems[INVSLOT_OFFHAND].score)..") was determined to be better than "..(equippedMain.link or equippedMain.name).." ("..string.format("%.2f", mainScore)..") combined with "..(equippedOff.link or equippedOff.name).." ("..string.format("%.2f", offScore)..").  "..((JimJimGearDB.Enabled == true) and (isWeaponSwapLocked and "Would equip, but slot "..tostring(lockedSlot or "nil").." is locked." or "Equipping.") or "Would equip if automatic gear equipping was enabled."), isWeaponSwapLocked and 2 or 1)
							JimJimGearPrintItem(JimJimGearBestItems[INVSLOT_MAINHAND].info)
							JimJimGearPrintItem(JimJimGearBestItems[INVSLOT_OFFHAND].info)
							JimJimGearPrintItem(equippedMain)
							JimJimGearPrintItem(equippedOff)
						end
					else
						local invSlot = offSwap and INVSLOT_OFFHAND or INVSLOT_MAINHAND
						local equippedInfo = JimJimGearEquippedItems[invSlot].info
						local equippedScore = JimJimGearEquippedItems[invSlot].score
						local isThisSwapLocked = (invSlot == INVSLOT_MAINHAND and isMainHandSlotLocked) or (invSlot == INVSLOT_OFFHAND and isOffHandBlocked)
						local lockedSlot = (invSlot == INVSLOT_OFFHAND and isOffHandSlotLocked) and INVSLOT_OFFHAND or INVSLOT_MAINHAND
						JimJimGearPrint("JimJimGear: "..(JimJimGearBestItems[invSlot].info.link or JimJimGearBestItems[invSlot].info.name).." ("..string.format("%.2f", JimJimGearBestItems[invSlot].score)..") was determined to be better than "..(equippedInfo.link or equippedInfo.name).." ("..string.format("%.2f", equippedScore)..").  "..((JimJimGearDB.Enabled == true) and (isThisSwapLocked and "Would equip, but slot "..tostring(lockedSlot or "nil").." is locked." or "Equipping.") or "Would equip if automatic gear equipping was enabled."), isThisSwapLocked and 2 or 1)
						JimJimGearPrintItem(JimJimGearBestItems[invSlot].info)
						JimJimGearPrintItem(equippedInfo)
					end
				end
			elseif (JimJimGearBestItems[INVSLOT_TABARD].score > (JimJimGearBestItems[INVSLOT_MAINHAND].score + JimJimGearBestItems[INVSLOT_OFFHAND].score))
			or ((not JimJimGearBestItems[INVSLOT_TABARD].info.empty)
			and ((JimJimGearBestItems[INVSLOT_MAINHAND].info.empty)
			and (JimJimGearBestItems[INVSLOT_OFFHAND].info.empty))) then
				if (not JimJimGearBestItems[INVSLOT_TABARD].equipped) and (not JimJimGearBestItems[INVSLOT_TABARD].info.empty) then
					anythingBetter = 1
					local mainSlot = isTwoHandEquipped and INVSLOT_TABARD or INVSLOT_MAINHAND
					local equippedMain = JimJimGearEquippedItems[mainSlot].info
					local mainScore = JimJimGearEquippedItems[mainSlot].score
					local equippedOff = JimJimGearEquippedItems[INVSLOT_OFFHAND].info
					local offScore = JimJimGearEquippedItems[INVSLOT_OFFHAND].score
					local showBothSlots = (not isTwoHandEquipped) and equippedOff and (not equippedOff.empty)
					local is2hSwapLocked = isMainHandSlotLocked or isOffHandSlotLocked
					JimJimGearPrint("JimJimGear: "..(JimJimGearBestItems[INVSLOT_TABARD].info.link or JimJimGearBestItems[INVSLOT_TABARD].info.name).." ("..string.format("%.2f", JimJimGearBestItems[INVSLOT_TABARD].score)..") was determined to be better than "..(equippedMain.link or equippedMain.name).." ("..string.format("%.2f", mainScore)..")"..(showBothSlots and ((" combined with "..(equippedOff.link or equippedOff.name).." ("..string.format("%.2f", offScore))..")") or "")..".  "..((JimJimGearDB.Enabled == true) and (is2hSwapLocked and "Would equip, but slot "..tostring((isMainHandSlotLocked and INVSLOT_MAINHAND or INVSLOT_OFFHAND) or "nil").." is locked." or "Equipping.") or "Would equip if automatic gear equipping was enabled."), is2hSwapLocked and 2 or 1)
					JimJimGearPrintItem(JimJimGearBestItems[INVSLOT_TABARD].info)
					JimJimGearPrintItem(equippedMain)
					if showBothSlots then JimJimGearPrintItem(equippedOff) end
					if not is2hSwapLocked then
						local newAction = {}
						newAction.action = "equip"
						newAction.t = GetTime() + 0.5 --do it after a short delay
						newAction.container = JimJimGearBestItems[INVSLOT_TABARD].bag
						newAction.slot = JimJimGearBestItems[INVSLOT_TABARD].slot
						newAction.replaceSlot = INVSLOT_MAINHAND
						newAction.info = JimJimGearBestItems[INVSLOT_TABARD].info
						newAction.score = JimJimGearBestItems[INVSLOT_TABARD].score
						table.insert(JimJimGearActionQueue, newAction)
					end
				end
			end
		end
	elseif (lootRollItemID) then
		--decide whether to roll on the item or not
		for invSlot = INVSLOT_FIRST_EQUIPPED, JimJimGearLastEquippableBagSlot do
			if invSlot <= INVSLOT_LAST_EQUIPPED or invSlot >= JimJimGearFirstEquippableBagSlot then
				if (JimJimGearBestItems[invSlot].rollOn and
				((invSlot ~= INVSLOT_MAINHAND and invSlot ~= INVSLOT_OFFHAND) or JimJimGearIs1hWorthwhile(invSlot)) and
				(invSlot ~= INVSLOT_TABARD or JimJimGearIsBest2hBetterThanBestMainAndOff())) then
					return 1
				end
			end
		end
		return nil
	elseif (questRewardIDs and not noActions) then
		--choose a quest reward
		--pick the reward with the biggest score improvement
		local bestRewardIndex
		local bestRewardScoreDelta
		for invSlot = INVSLOT_FIRST_EQUIPPED, JimJimGearLastEquippableBagSlot do
			if invSlot <= INVSLOT_LAST_EQUIPPED or invSlot >= JimJimGearFirstEquippableBagSlot then
				if (JimJimGearBestItems[invSlot].chooseReward and (invSlot ~= INVSLOT_TABARD or JimJimGearIsBest2hBetterThanBestMainAndOff())) then
					local delta = JimJimGearBestItems[invSlot].score - JimJimGearEquippedItems[invSlot].score
					if (not bestRewardScoreDelta or delta > bestRewardScoreDelta) then
						bestRewardScoreDelta = delta
						bestRewardIndex = JimJimGearBestItems[invSlot].chooseReward
					end
				end
			end
		end
		if (not bestRewardIndex) then
			--no gear upgrades, so choose the one with the highest sell value
			local bestRewardVendorPrice
			for i = 1, GetNumQuestChoices() do
				local vendorPrice = select(11,GetItemInfo(questRewardIDs[i]))
				if (not bestRewardVendorPrice) or (vendorPrice > bestRewardVendorPrice) then
					bestRewardIndex = i
					bestRewardVendorPrice = vendorPrice
				end
			end
		end
		return bestRewardIndex
	end
	return anythingBetter
end

function JimJimGearIsBest2hBetterThanBestMainAndOff()
	return JimJimGearBestItems[INVSLOT_TABARD].score > JimJimGearBestItems[INVSLOT_MAINHAND].score + JimJimGearBestItems[INVSLOT_OFFHAND].score
end

function JimJimGearIs1hWorthwhile(i)
	-- 3x the highest weight among the 5 main stats
	local minScore = 3 * math.max(
		JimJimGearCurrentWeighting.Strength or 0,
		JimJimGearCurrentWeighting.Agility or 0,
		JimJimGearCurrentWeighting.Stamina or 0,
		JimJimGearCurrentWeighting.Intellect or 0,
		JimJimGearCurrentWeighting.Spirit or 0)
	return JimJimGearBestItems[i].score > minScore and JimJimGearBestItems[i].score > JimJimGearBestItems[INVSLOT_TABARD].score * (i == INVSLOT_MAINHAND and 0.15 or 0.05)
end

--companion function to JimJimGearConsiderAllItems
function JimJimGearConsiderItem(info, bag, slot, rollOn, chooseReward)
	if info.empty
	or (info.guid and JimJimGearBestItemsAlreadyAdded[info.guid])
	or (info.isAmmoBag
	and	JimJimGearBestItems[INVSLOT_RANGED].info.isRangedWeapon)
	and (not JimJimGearIsAmmoBagValidForRangedWeapon(info, JimJimGearBestItems[INVSLOT_RANGED].info)) then
		return
	end
	if (info.isMount and (not info.alreadyKnown)) then return true end
	if (info.usable or (rollOn and info.Within5levels)) then
		local score = JimJimGearDetermineItemScore(info)
		if info.isGear and info.validGearSlots then
			local firstValidGearSlot = info.validGearSlots[1]
			local lowestScoringValidGearSlot = firstValidGearSlot
			local lowestScoringValidGearSlotScore = JimJimGearBestItems[firstValidGearSlot].score or 0
			for _, gearSlot in pairs(info.validGearSlots) do
				local skipThisSlot = false
				for _, otherGearSlot in pairs(info.validGearSlots) do
					if gearSlot ~= otherGearSlot then
						if not JimJimGearIsGearPairEquippableTogether(info, JimJimGearBestItems[otherGearSlot].info) then
							skipThisSlot = true
						end
					end
				end
				if not skipThisSlot and
				((not JimJimGearBestItems[gearSlot]) or
				(JimJimGearBestItems[gearSlot].info.empty or
				(not JimJimGearBestItems[gearSlot].score) or
				(JimJimGearBestItems[gearSlot].score < lowestScoringValidGearSlotScore))) then
					lowestScoringValidGearSlot = gearSlot
					lowestScoringValidGearSlotScore = JimJimGearBestItems[gearSlot] and JimJimGearBestItems[gearSlot].score or 0
				end
			end

			if (
				((score > lowestScoringValidGearSlotScore) and (not info.isAmmoBag))
				or JimJimGearBestItems[lowestScoringValidGearSlot].info.empty
				or JimJimGearBestItems[lowestScoringValidGearSlot].info.unusable
				or (info.isAmmoBag
					and JimJimGearIsAmmoBagValidForBestKnownRangedWeapon(info)
					and ((score > lowestScoringValidGearSlotScore)
					or (not JimJimGearIsAmmoBagValidForBestKnownRangedWeapon(JimJimGearBestItems[lowestScoringValidGearSlot].info)))
				)
			) then
				-- JimJimGearPrint(info.link.." bag and slot: "..tostring(bag or "nil").." "..tostring(slot or "nil"),0)
				if info.guid then JimJimGearBestItemsAlreadyAdded[info.guid] = 1 end
				JimJimGearBestItems[lowestScoringValidGearSlot].info = info
				JimJimGearBestItems[lowestScoringValidGearSlot].score = score
				JimJimGearBestItems[lowestScoringValidGearSlot].equipped = nil
				JimJimGearBestItems[lowestScoringValidGearSlot].bag = bag
				JimJimGearBestItems[lowestScoringValidGearSlot].slot = slot
				JimJimGearBestItems[lowestScoringValidGearSlot].rollOn = rollOn
				JimJimGearBestItems[lowestScoringValidGearSlot].chooseReward = chooseReward
				return true
			end
		end
	end
end

function JimJimGearIsAmmoBagValidForBestKnownRangedWeapon(info)
	return JimJimGearIsAmmoBagValidForRangedWeapon (
		info,
		(JimJimGearBestItems and JimJimGearBestItems[INVSLOT_RANGED])
		and JimJimGearBestItems[INVSLOT_RANGED].info
		or JimJimGearReadItemInfo(INVSLOT_RANGED)
	)
end

function JimJimGearGetValidGearSlots(info)
	local gearSlotTable = {
		[Enum.InventoryType.IndexNonEquipType]       = nil,
		[Enum.InventoryType.IndexAmmoType]           = nil, -- ignore ammo because it's hard to match with weapon type
		[Enum.InventoryType.IndexHeadType]           = { INVSLOT_HEAD },
		[Enum.InventoryType.IndexNeckType]           = { INVSLOT_NECK },
		[Enum.InventoryType.IndexShoulderType]       = { INVSLOT_SHOULDER },
		[Enum.InventoryType.IndexBodyType]           = { INVSLOT_BODY },
		[Enum.InventoryType.IndexChestType]          = { INVSLOT_CHEST },
		[Enum.InventoryType.IndexRobeType]           = { INVSLOT_CHEST },
		[Enum.InventoryType.IndexWaistType]          = { INVSLOT_WAIST },
		[Enum.InventoryType.IndexLegsType]           = { INVSLOT_LEGS },
		[Enum.InventoryType.IndexFeetType]           = { INVSLOT_FEET },
		[Enum.InventoryType.IndexWristType]          = { INVSLOT_WRIST },
		[Enum.InventoryType.IndexHandType]           = { INVSLOT_HAND },
		[Enum.InventoryType.IndexFingerType]         = { INVSLOT_FINGER1, INVSLOT_FINGER2 },
		[Enum.InventoryType.IndexTrinketType]        = { INVSLOT_TRINKET1, INVSLOT_TRINKET2 },
		[Enum.InventoryType.IndexCloakType]          = { INVSLOT_BACK },
		[Enum.InventoryType.IndexWeaponType]         = ((weapons == "any")
		                                               or (weapons == "dagger and any")
		                                               or (weapons == "dagger")
		                                               or ((weapons == "dual wield") and (not IsPlayerSpell(46917)))
		                                               or ((TOC_VERSION_CURRENT < TOC_VERSION_MOP)
		                                               and (weapons == "ranged")))
		                                               and (CanDualWield()
		                                               and { INVSLOT_MAINHAND, INVSLOT_OFFHAND }
		                                               or { INVSLOT_MAINHAND })
		                                               or ((weapons == "weapon and shield")
		                                               and { INVSLOT_MAINHAND }
		                                               or nil),
		[Enum.InventoryType.IndexShieldType]         = ((weapons == "any")
		                                               or (weapons == "weapon and shield"))
		                                               and { INVSLOT_OFFHAND }
		                                               or nil,
		[Enum.InventoryType.Index2HweaponType]       = ((weapons == "2hDW")
		                                               and CanDualWield() and IsPlayerSpell(46917)
		                                               and (info.subclassID ~= Enum.ItemWeaponSubclass.Staff)
		                                               and ((TOC_VERSION_CURRENT >= TOC_VERSION_MOP)
		                                               or (info.subclassID ~= Enum.ItemWeaponSubclass.Polearm)))
		                                               and { INVSLOT_MAINHAND, INVSLOT_OFFHAND }
		                                               or (((weapons == "any")
		                                               or (weapons == "2h")
		                                               or ((weapons == "dual wield") and (not CanDualWield()))
		                                               or ((TOC_VERSION_CURRENT < TOC_VERSION_MOP) and (weapons == "ranged")))
		                                               and { INVSLOT_TABARD }
		                                               or nil),
		[Enum.InventoryType.IndexWeaponmainhandType] = ((weapons == "any")
		                                               or (weapons == "weapon and shield")
		                                               or (weapons == "dagger and any")
		                                               or (weapons == "dagger")
		                                               or ((weapons == "dual wield") and (not IsPlayerSpell(46917)))
		                                               or ((TOC_VERSION_CURRENT < TOC_VERSION_MOP)
		                                               and (weapons == "ranged")))
		                                               and { INVSLOT_MAINHAND }
		                                               or nil,
		[Enum.InventoryType.IndexWeaponoffhandType]  = (CanDualWield()
		                                               and ((weapons == "any")
		                                               or (weapons == "dagger and any")
		                                               or (weapons == "dagger")
		                                               or ((weapons == "dual wield") and (not IsPlayerSpell(46917)))
		                                               or ((TOC_VERSION_CURRENT < TOC_VERSION_MOP)
		                                               and (weapons == "ranged"))))
		                                               and { INVSLOT_OFFHAND }
		                                               or nil,
		[Enum.InventoryType.IndexHoldableType]       = (weapons == "any")
		                                               and { INVSLOT_OFFHAND }
		                                               or nil,
		[Enum.InventoryType.IndexRangedType]         = (TOC_VERSION_CURRENT < TOC_VERSION_MOP)
		                                               and { INVSLOT_RANGED }
		                                               or ((weapons == "ranged")
		                                               and { INVSLOT_MAINHAND }
		                                               or nil),
		[Enum.InventoryType.IndexThrownType]         = (TOC_VERSION_CURRENT < TOC_VERSION_MOP)
		                                               and { INVSLOT_RANGED }
		                                               or ((weapons == "ranged")
		                                               and { INVSLOT_MAINHAND }
		                                               or nil),
		[Enum.InventoryType.IndexRangedrightType]    = (TOC_VERSION_CURRENT < TOC_VERSION_MOP)
		                                               and { INVSLOT_RANGED }
		                                               or (((weapons == "ranged")
													   or (info.subclassID == Enum.ItemWeaponSubclass.Wand))
		                                               and { INVSLOT_MAINHAND }
		                                               or nil),
		[Enum.InventoryType.IndexRelicType]          = (TOC_VERSION_CURRENT < TOC_VERSION_MOP)
		                                               and { INVSLOT_RANGED }
		                                               or nil,
		[Enum.InventoryType.IndexTabardType]         = nil, -- INVSLOT_TABARD is used for evaluating 2h weapons
		[Enum.InventoryType.IndexBagType]            = JimJimGearEquippableBagSlots,
		[Enum.InventoryType.IndexQuiverType]         = (weapons == "ranged")
		                                               and JimJimGearEquippableBagSlots
                                                       or nil
	}

	return gearSlotTable[info.invType]
end

-- indicates slots that go together as a set
-- for example, the set of slots for a shield is { main-hand and off-hand } even though the shield can only be equipped in the off-hand
-- this is useful to find which slots to use to add scores together from all items in those slots
function JimJimGearGetSetSlots(info)
	local setSlotTable = {
		[Enum.InventoryType.IndexNonEquipType]       = nil,
		[Enum.InventoryType.IndexAmmoType]           = nil, -- ignore ammo because it's hard to match with weapon type
		[Enum.InventoryType.IndexHeadType]           = { INVSLOT_HEAD },
		[Enum.InventoryType.IndexNeckType]           = { INVSLOT_NECK },
		[Enum.InventoryType.IndexShoulderType]       = { INVSLOT_SHOULDER },
		[Enum.InventoryType.IndexBodyType]           = { INVSLOT_BODY },
		[Enum.InventoryType.IndexChestType]          = { INVSLOT_CHEST },
		[Enum.InventoryType.IndexRobeType]           = { INVSLOT_CHEST },
		[Enum.InventoryType.IndexWaistType]          = { INVSLOT_WAIST },
		[Enum.InventoryType.IndexLegsType]           = { INVSLOT_LEGS },
		[Enum.InventoryType.IndexFeetType]           = { INVSLOT_FEET },
		[Enum.InventoryType.IndexWristType]          = { INVSLOT_WRIST },
		[Enum.InventoryType.IndexHandType]           = { INVSLOT_HAND },
		[Enum.InventoryType.IndexFingerType]         = { INVSLOT_FINGER1, INVSLOT_FINGER2 },
		[Enum.InventoryType.IndexTrinketType]        = { INVSLOT_TRINKET1, INVSLOT_TRINKET2 },
		[Enum.InventoryType.IndexCloakType]          = { INVSLOT_BACK },
		[Enum.InventoryType.IndexWeaponType]         = ((weapons == "any")
		                                               or (weapons == "dagger and any")
		                                               or (weapons == "dagger")
		                                               or ((weapons == "dual wield") and (not IsPlayerSpell(46917)))
		                                               or ((TOC_VERSION_CURRENT < TOC_VERSION_MOP)
		                                               and (weapons == "ranged")))
		                                               and (CanDualWield()
		                                               and { INVSLOT_MAINHAND, INVSLOT_OFFHAND }
		                                               or { INVSLOT_MAINHAND })
		                                               or ((weapons == "weapon and shield")
		                                               and { INVSLOT_MAINHAND, INVSLOT_OFFHAND }
		                                               or nil),
		[Enum.InventoryType.IndexShieldType]         = ((weapons == "any")
		                                               or (weapons == "weapon and shield"))
		                                               and { INVSLOT_MAINHAND, INVSLOT_OFFHAND }
		                                               or nil,
		[Enum.InventoryType.Index2HweaponType]       = ((weapons == "2hDW")
		                                               and CanDualWield() and IsPlayerSpell(46917)
		                                               and (info.subclassID ~= Enum.ItemWeaponSubclass.Staff)
		                                               and ((TOC_VERSION_CURRENT >= TOC_VERSION_MOP)
		                                               or (info.subclassID ~= Enum.ItemWeaponSubclass.Polearm)))
		                                               and { INVSLOT_MAINHAND, INVSLOT_OFFHAND }
		                                               or (((weapons == "any")
		                                               or (weapons == "2h")
		                                               or ((weapons == "dual wield") and (not CanDualWield()))
		                                               or ((TOC_VERSION_CURRENT < TOC_VERSION_MOP) and (weapons == "ranged")))
		                                               and { INVSLOT_TABARD }
		                                               or nil),
		[Enum.InventoryType.IndexWeaponmainhandType] = ((weapons == "any")
		                                               or (weapons == "weapon and shield")
		                                               or (weapons == "dagger and any")
		                                               or (weapons == "dagger")
		                                               or ((weapons == "dual wield") and (not IsPlayerSpell(46917)))
		                                               or ((TOC_VERSION_CURRENT < TOC_VERSION_MOP)
		                                               and (weapons == "ranged")))
		                                               and { INVSLOT_MAINHAND, INVSLOT_OFFHAND }
		                                               or nil,
		[Enum.InventoryType.IndexWeaponoffhandType]  = (CanDualWield()
		                                               and ((weapons == "any")
		                                               or (weapons == "dagger and any")
		                                               or (weapons == "dagger")
		                                               or ((weapons == "dual wield") and (not IsPlayerSpell(46917)))
		                                               or ((TOC_VERSION_CURRENT < TOC_VERSION_MOP)
		                                               and (weapons == "ranged"))))
		                                               and { INVSLOT_MAINHAND, INVSLOT_OFFHAND }
		                                               or nil,
		[Enum.InventoryType.IndexHoldableType]       = (weapons == "any")
		                                               and { INVSLOT_MAINHAND, INVSLOT_OFFHAND }
		                                               or nil,
		[Enum.InventoryType.IndexRangedType]         = (TOC_VERSION_CURRENT < TOC_VERSION_MOP)
		                                               and { INVSLOT_RANGED }
		                                               or ((weapons == "ranged")
													   and { INVSLOT_MAINHAND }
													   or nil),
		[Enum.InventoryType.IndexThrownType]         = (TOC_VERSION_CURRENT < TOC_VERSION_MOP)
		                                               and { INVSLOT_RANGED }
		                                               or ((weapons == "ranged")
													   and { INVSLOT_MAINHAND }
													   or nil),
		[Enum.InventoryType.IndexRangedrightType]    = (TOC_VERSION_CURRENT < TOC_VERSION_MOP)
		                                               and { INVSLOT_RANGED }
		                                               or ((weapons == "ranged")
		                                               and { INVSLOT_MAINHAND }
		                                               or (((info.subclassID == Enum.ItemWeaponSubclass.Wand)
		                                               and { INVSLOT_MAINHAND, INVSLOT_OFFHAND })
		                                               or nil)),
		[Enum.InventoryType.IndexRelicType]          = (TOC_VERSION_CURRENT < TOC_VERSION_MOP)
		                                               and { INVSLOT_RANGED }
		                                               or nil,
		[Enum.InventoryType.IndexTabardType]         = nil, -- INVSLOT_TABARD is used for evaluating 2h weapons
		[Enum.InventoryType.IndexBagType]            = JimJimGearEquippableBagSlots,
		[Enum.InventoryType.IndexQuiverType]         = (weapons == "ranged")
		                                               and JimJimGearEquippableBagSlots
                                                       or nil
	}

	return setSlotTable[info.invType]
end

function JimJimGearIsInvTypeWeapon(invType)
	if not invType then return nil end
	return JimJimGearIsInvTypeTwoHanded(invType) or
	JimJimGearIsInvTypeOneHanded(invType) or
	JimJimGearIsInvTypeRangedOrRelic(invType)
end

function JimJimGearIsInvTypeOneHanded(invType)
	if not invType then return nil end
	return (invType == Enum.InventoryType.IndexWeaponType) or
	(invType == Enum.InventoryType.IndexWeaponmainhandType) or
	(invType == Enum.InventoryType.IndexWeaponoffhandType) or
	(invType == Enum.InventoryType.IndexShieldType) or
	(invType == Enum.InventoryType.IndexHoldableType) or
	((TOC_VERSION_CURRENT >= TOC_VERSION_MOP) and (invType == Enum.InventoryType.IndexRangedrightType))
end

function JimJimGearIsInvTypeTwoHanded(invType)
	if not invType then return nil end
	return (invType == Enum.InventoryType.Index2HweaponType) or
	((TOC_VERSION_CURRENT >= TOC_VERSION_MOP) and (invType == Enum.InventoryType.IndexRangedType))
end

function JimJimGearIsInvTypeRangedOrRelic(invType)
	if not invType then return nil end
	return (TOC_VERSION_CURRENT < TOC_VERSION_MOP) and (
		JimJimGearIsInvTypeRanged(invType) or
		JimJimGearIsInvTypeRelic(invType)
	)
end

function JimJimGearIsInvTypeRanged(invType)
	if not invType then return nil end
	return (TOC_VERSION_CURRENT < TOC_VERSION_MOP) and (
		(invType == Enum.InventoryType.IndexRangedType) or
		(invType == Enum.InventoryType.IndexRangedrightType) or
		(invType == Enum.InventoryType.IndexThrownType)
	)
end

function JimJimGearIsInvTypeRelic(invType)
	if not invType then return nil end
	return (TOC_VERSION_CURRENT < TOC_VERSION_MOP) and (
		invType == Enum.InventoryType.IndexRelicType
	)
end

function JimJimGearIsAmmoBagAQuiverForArrows(info)
	if (not info.classID) or (not info.subclassID) then return nil end
	return (info.isAmmoBag) and (info.subclassID == 2)
end

function JimJimGearIsAmmoBagABulletPouch(info)
	if (not info.classID) or (not info.subclassID) then return nil end
	return (info.isAmmoBag) and (info.subclassID == 3)
end

function JimJimGearIsAmmoBagValidForRangedWeapon(ammoBag, rangedWeapon)
	if (not ammoBag.isAmmoBag)
	or (not rangedWeapon.isRangedWeapon)
	or (not rangedWeapon.classID)
	or (not rangedWeapon.subclassID) then
		return nil
	end
	return (JimJimGearIsAmmoBagAQuiverForArrows(ammoBag) and
	(JimJimGearIsRangedWeaponABowOrCrossbow(rangedWeapon))) or
	(JimJimGearIsAmmoBagABulletPouch(ammoBag) and
	JimJimGearIsRangedWeaponAGun(rangedWeapon))
end

function JimJimGearIsRangedWeaponABowOrCrossbow(info)
	if (not info.classID) or (not info.subclassID) then return nil end
	return (info.classID == Enum.ItemClass.Weapon) and
	((info.subclassID == Enum.ItemWeaponSubclass.Bows) or
	(info.subclassID == Enum.ItemWeaponSubclass.Crossbow))
end

function JimJimGearIsRangedWeaponAGun(info)
	if (not info.classID) or (not info.subclassID) then return nil end
	return ((info.classID == Enum.ItemClass.Weapon) and
	(info.subclassID == Enum.ItemWeaponSubclass.Guns))
end

function JimJimGearIsItemTwoHanded(itemID)
	if not itemID then return nil end
	return JimJimGearIsInvTypeTwoHanded(C_Item.GetItemInventoryTypeByID(itemID))
end

function JimJimGearIsTwoHandEquipped()
	return JimJimGearIsItemTwoHanded(GetInventoryItemID("player", INVSLOT_MAINHAND))
end

function JimJimGearIsMainHandAFishingPole()
	local mainHandID = GetInventoryItemID("player", INVSLOT_MAINHAND)
	if mainHandID then
		local itemClassID, itemSubClassID = select(6, GetItemInfoInstant(mainHandID))
		return ((itemClassID == Enum.ItemClass.Weapon) and (itemSubClassID == (Enum.ItemWeaponSubclass.Fishingpole or 20)))
	end
end

function JimJimGearPrintItem(info)
	JimJimGearPrint("JimJimGear:     "..(info.link or info.name)..":", 2)
	if JimJimGearDB.UsePawn and PawnIsReady and PawnIsReady() then
		local pawnScaleName, pawnScaleLocalizedName = JimJimGearGetPawnScaleName()
		local pawnScaleColor = PawnGetScaleColor(pawnScaleName)
		local score = JimJimGearDetermineItemScore(info)
		-- 3 decimal places max
		score = math.floor(score * 1000) / 1000
		JimJimGearPrint("JimJimGear:         "..(((pawnScaleLocalizedName or pawnScaleName) and pawnScaleColor) and ("Pawn \""..pawnScaleColor..(pawnScaleLocalizedName or pawnScaleName)..FONT_COLOR_CODE_CLOSE.."\"") or "JimJimGear").." score: "..(score or "nil"),2)
	elseif (not (JimJimGearDB.UsePawn and PawnIsReady and PawnIsReady())) then
		for k,v in pairs(info) do
			if (k ~= "Name" and JimJimGearCurrentWeighting[k]) then
				JimJimGearPrint("JimJimGear:         "..k..": "..string.format("%.2f", v).." * "..JimJimGearCurrentWeighting[k].." = "..string.format("%.2f", v * JimJimGearCurrentWeighting[k]), 2)
			end
		end
	else
		JimJimGearPrint("JimJimGear:         (error: Stats aren't ready to be printed.)", 2)
	end
end

--matches the item set header line in item tooltips, like "Midnight Herald's Regalia (2/5)"; ITEM_SET_NAME is "%s (%d/%d)" in English and is localized, so magic characters are escaped before turning its format specifiers into pattern items
local ITEM_SET_NAME_PATTERN = "^"..(ITEM_SET_NAME:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0"):gsub("%%s", ".+"):gsub("%%d", "%%d+")).."$"

function JimJimGearReadItemInfo(inventoryID, lootRollID, container, slot, questRewardIndex, link, tooltipData)
	if not tooltipData then
		JimJimGearTooltip:SetOwner(UIParent, "ANCHOR_NONE")
		JimJimGearTooltip:ClearLines()
	end

	local info = {}

	info.link = link

	if container and slot then
		info.item = Item:CreateFromBagAndSlot(container, slot)
		if info.item:IsItemEmpty() then
			info.empty = 1
			info.name = "nothing"
			return info
		end
		if not info.link then
			info.link = info.item:GetItemLink()
		end
		if not tooltipData then tooltipData = C_TooltipInfo and C_TooltipInfo.GetBagItem(container, slot) end
		if not tooltipData then JimJimGearTooltip:SetBagItem(container, slot) end
	elseif inventoryID then
		info.item = Item:CreateFromEquipmentSlot(inventoryID)
		if info.item:IsItemEmpty() then
			info.empty = 1
			info.name = "nothing"
			return info
		end
		if not info.link then
			info.link = info.item:GetItemLink()
		end
		if not tooltipData then
			if C_TooltipInfo and C_TooltipInfo.GetInventoryItem then
				tooltipData = C_TooltipInfo.GetInventoryItem("player", inventoryID)
			else
				JimJimGearTooltip:SetInventoryItem("player", inventoryID)
			end
		end
	elseif lootRollID then
		if not info.link then
			info.link = GetLootRollItemLink(lootRollID)
		end
		info.item = Item:CreateFromItemLink(select(3,ExtractHyperlinkString(info.link)))
		if C_TooltipInfo and C_TooltipInfo.GetLootRollItem then
			tooltipData = C_TooltipInfo.GetLootRollItem(lootRollID)
		else
			JimJimGearTooltip:SetLootRollItem(lootRollID)
		end
	elseif questRewardIndex then
		if not info.link then
			info.link = GetQuestItemLink("choice", questRewardIndex)
		end
		info.item = Item:CreateFromItemLink(select(3,ExtractHyperlinkString(info.link)))
		if C_TooltipInfo and C_TooltipInfo.GetQuestItem then
			tooltipData = C_TooltipInfo.GetQuestItem("choice", questRewardIndex)
		else
			JimJimGearTooltip:SetQuestItem("choice", questRewardIndex)
		end
	elseif link then
		info.link = link
		info.item = Item:CreateFromItemLink(select(3,ExtractHyperlinkString(info.link)))
		if C_TooltipInfo and C_TooltipInfo.GetHyperlink then
			tooltipData = C_TooltipInfo.GetHyperlink(info.link)
		else
			JimJimGearTooltip:SetHyperlink(info.link)
		end
	else
		JimJimGearPrint(
			"inventoryID: "..tostring(inventoryID or "nil")..
			"; lootRollID: "..tostring(lootRollID or "nil")..
			"; container: "..tostring(container or "nil")..
			"; slot: "..tostring(slot or "nil")..
			"; questRewardIndex: "..tostring(questRewardIndex or "nil")..
			"; link: "..tostring(link or "nil"),
			3
		)
	end

	info.id = info.item:GetItemID()
	info.itemLocation = info.item and info.item.HasItemLocation and info.item:HasItemLocation() and info.item:GetItemLocation()
	if not (info.itemLocation and info.itemLocation.IsValid and info.itemLocation:IsValid() and info.itemLocation:HasAnyLocation()) then
		info.itemLocation = nil
	end
	if not info.id then
		JimJimGearPrint("Error: "..tostring(info.name or "nil").." doesn't have an item ID",3)
		JimJimGearPrint(
			"inventoryID: "..tostring(inventoryID or "nil")..
			"; lootRollID: "..tostring(lootRollID or "nil")..
			"; container: "..tostring(container or "nil")..
			"; slot: "..tostring(slot or "nil")..
			"; questRewardIndex: "..tostring(questRewardIndex or "nil")..
			"; link: "..tostring(info.link or "nil"),
			3
		)
		return info
	end
	info.classID, info.subclassID = select(6,GetItemInfoInstant(info.id))
	info.name = C_Item.GetItemNameByID(info.id)
	info.rarity = info.item:GetItemQuality()
	info.rarityColor = info.item:GetItemQualityColor()
	info.guid = tooltipData and tooltipData.guid or info.item:GetItemGUID()
	if info.link == nil then
		JimJimGearPrint("Error: "..tostring(info.name or "nil").." doesn't have a link",3)
		JimJimGearPrint(
			"inventoryID: "..tostring(inventoryID or "nil")..
			"; lootRollID: "..tostring(lootRollID or "nil")..
			"; container: "..tostring(container or "nil")..
			"; slot: "..tostring(slot or "nil")..
			"; questRewardIndex: "..tostring(questRewardIndex or "nil")..
			"; link: "..tostring(info.link or "nil"),
			3
		)
		return info
	end

	-- EF: this might actually be breaking it as I think it's caching empty tooltips before they're fully loaded
	-- caching did not show a performance benefit, so commented this and the below out
	-- info.linkHash = JimJimGearStringHash(info.link)
	-- local cachediteminfo = JimJimGearItemInfoCache[info.linkHash]
	-- if cachediteminfo then return cachediteminfo end

	info.invType = C_Item.GetItemInventoryTypeByID(info.id) or 0
	info.isGear = info.invType > 0

	if (info.classID == Enum.ItemClass.Miscellaneous) and
	(info.subclassID == Enum.ItemMiscellaneousSubclass.Mount) then
		info.isMount = 1
		if JimJimGearIsMountItemAlreadyCollected(info.id) then
			info.alreadyKnown = 1
		end
	elseif not info.isGear then
		return info -- return early if the item isn't a mount or gear
	end

	info.RedSockets = 0
	info.YellowSockets = 0
	info.BlueSockets = 0
	info.MetaSockets = 0
	local localizedClass, class, spec = JimJimGearGetClassAndSpec()

	if info.isGear then
		if JimJimGearIsInvTypeWeapon(info.invType) then
			info.isWeaponOrOffHand = 1
		end
		if JimJimGearIsInvTypeTwoHanded(info.invType) then
			info.is2hWeapon = 1
		elseif JimJimGearIsInvTypeOneHanded(info.invType) then
			info.is1hWeaponOrOffHand = 1
		elseif JimJimGearIsInvTypeRanged(info.invType) then
			info.isRangedWeapon = 1
		elseif JimJimGearIsInvTypeRelic(info.invType) then
			info.isRelic = 1
		end
		if info.classID == Enum.ItemClass.Quiver then
			info.isAmmoBag = 1
		end
		info.validGearSlots = JimJimGearGetValidGearSlots(info)
		info.numValidGearSlots = 0
		if not info.validGearSlots then
			info.unusable = 1
			info.reason = "(invalid item for "..RAID_CLASS_COLORS[class]:WrapTextInColorCode(spec.." "..localizedClass)..")"
		else
			for _, slot in pairs(info.validGearSlots) do
				info.numValidGearSlots = info.numValidGearSlots + 1
			end
		end
	end

	local numLines = tooltipData and #tooltipData.lines or JimJimGearTooltip:NumLines()
	local textLeft, textRight
	--disabled set bonuses used to be grey but turned red in Midnight, leading to needing this detection to prevent falsely detecting items with disabled set bonuses as unusable
	--the item set section starts at its header line and comes after the item's own requirements; red text there (like an inactive set bonus's "Requires level 80 or below") is about the set, not about using the item
	local isInItemSetSection = false

	for i = 1, numLines do
		local textLeftText
		if tooltipData and tooltipData.lines then
			textLeft = tooltipData.lines[i].leftText
			textLeftText = textLeft
		else
			textLeft = _G["JimJimGearTooltipTextLeft"..i]
		end
		if textLeft then
			local r, g, b
			if textLeft.GetTextColor then
				r, g, b = textLeft:GetTextColor()
			else
				r, g, b = tooltipData.lines[i].leftColor:GetRGB()
			end
			if not textLeftText then
				textLeftText = textLeft:GetText() or ""
			end
			--tooltip text can be a secret value under the Midnight addon restrictions (Retail 12, WoW Forever); it can't be parsed then
			if issecretvalue and issecretvalue(textLeftText) then
				info.unusable = 1
				info.reason = "(item data is restricted right now)"
				return info
			end
			local text = select(1,string.gsub(textLeftText:lower(),",",""))
			if (i > 1) and string.match(textLeftText, ITEM_SET_NAME_PATTERN) then
				isInItemSetSection = true
			end
			if i==1 then
				info.name = textLeftText
				if info.name == "Retrieving item information" or not info.item:IsItemDataCached() then
					if not JimJimGearSomeItemDataIsMissing then
						JimJimGearSomeItemDataIsMissing = 1
						JimJimGearPrint("JimJimGear: An item was not yet ready on the client side when updating JimJimGear's local item info, so updating JimJimGear's table of equipped items again.",3)
						JimJimGearQueueLocalUpdate()
					end
					info.unusable = 1
					info.reason = "(this item's tooltip is not yet available)"
				end
			end
			if (i==2 or i==3) then
				-- local currentItem = GameTooltip:GetItem()
				-- if currentItem and info.id == Item:CreateFromItemLink(currentItem):GetItemID() then JimJimGearPrint(text,3) end
				if string.find(textLeftText, ITEM_BIND_ON_EQUIP) or
				string.find(textLeftText, ITEM_BIND_ON_USE) then
					info.boe = 1
				end
				if string.find(textLeftText, ITEM_SOULBOUND) or
				string.find(textLeftText, ITEM_BIND_ON_PICKUP) or
				string.find(textLeftText, ITEM_BIND_TO_ACCOUNT) or
				string.find(textLeftText, ITEM_BIND_TO_BNETACCOUNT) or
				string.find(textLeftText, ITEM_BIND_QUEST) then
					info.bop = 1
				end
			end
			if (i==numLines) and
			(not info.bop) then
				info.boe = 1
			end
			if textLeftText == ITEM_UNIQUE or textLeftText == ITEM_UNIQUE_EQUIPPABLE then
				info.unique = 1
			elseif string.find(textLeftText, ITEM_UNIQUE_EQUIPPABLE_SANITIZED_PATTERN) then
				local uniqueType, numEquippable = string.match(textLeftText, ITEM_UNIQUE_EQUIPPABLE_SANITIZED_PATTERN.."[：:]+ ?(%C-) ?[%(（]-(%d+)[%)）]-$")
				if uniqueType and numEquippable then
					info.uniqueType = uniqueType
					info.numEquippable = tonumber(numEquippable)
				end
				JimJimGearPrint("JimJimGear: uniqueType, numEquippable in \""..textLeftText.."\": \""..tostring(uniqueType).."\", "..tostring(numEquippable), 3)
			end
			local multiplier = 1.0
			if string.find(text, "chance to") and not string.find(text, "improves") then multiplier = multiplier/3.0 end
			if string.find(text, "use:") then multiplier = multiplier/6.0 end
			-- don't count greyed out set bonus lines
			if r < 0.8 and g < 0.8 and b < 0.8 and string.find(text, "set:") then multiplier = 0 end
			-- note: these proc checks may not be correct for all cases
			if string.find(text, "chance") or string.find(text, "use:") then
				if string.find(text, "deal damage") then multiplier = multiplier * (JimJimGearCurrentWeighting.DamageProc or 0) end
				if string.find(text, "damage and healing") then multiplier = multiplier * math.max((JimJimGearCurrentWeighting.HealingProc or 0), (JimJimGearCurrentWeighting.DamageProc or 0))
				elseif string.find(text, "healing spells") then multiplier = multiplier * (JimJimGearCurrentWeighting.HealingProc or 0)
				elseif string.find(text, "damage spells") then multiplier = multiplier * (JimJimGearCurrentWeighting.DamageSpellProc or 0)
				end
				if string.find(text, "melee and ranged") then multiplier = multiplier * math.max((JimJimGearCurrentWeighting.MeleeProc or 0), (JimJimGearCurrentWeighting.RangedProc or 0))
				elseif string.find(text, "melee attacks") then multiplier = multiplier * (JimJimGearCurrentWeighting.MeleeProc or 0)
				elseif string.find(text, "ranged attacks") then multiplier = multiplier * (JimJimGearCurrentWeighting.RangedProc or 0)
				end
			end
			local value = tonumber(string.match(text, "-?[0-9]+%.?[0-9]*")) or 0
			if value then
				value = value * multiplier
			else
				value = 0
			end
			if value > 0
			and (
				string.find(text, " bag") or
				string.find(text, " quiver") or
				string.find(text, " ammo pouch") or
				string.find(text, " tackle box")
			) then
				info.numBagSlots = (info.numBagSlots or 0) + value
			end
			if value > 0
			and info.isAmmoBag
			and string.find(text, "ranged attack speed") then
				info.ammoBagRangedAttackSpeed = (info.ammoBagRangedAttackSpeed or 0) + value
			end
			if string.find(text, "already known") then
				info.alreadyKnown = 1
				info.unusable = 1
				info.reason = "(this item has been learned already)"
			end
			local isHealer = spec=="Holy" or spec=="Restoration" or spec=="Mistweaver" or spec=="Discipline" or spec=="Preservation"
			local isGreyText = r < 0.6 and g < 0.6 and b < 0.6
			local skipStatLine = (i == 1) or isGreyText or string.find(text, "^requires ") or string.find(text, "^item level")
			if not skipStatLine then
				local isPercentLine = string.find(text, "%%") ~= nil
				local isCasterOrHealer = (JimJimGearCurrentWeighting and (JimJimGearCurrentWeighting.SpellPower or 0) > E) or isHealer
				if string.find(text, L["strength"]) and not string.find(text, "strength of") then info.Strength = (info.Strength or 0) + value end
				if string.find(text, L["agility"]) then info.Agility = (info.Agility or 0) + value end
				if string.find(text, L["intellect"]) then info.Intellect = (info.Intellect or 0) + value end
				if string.find(text, L["stamina"]) then info.Stamina = (info.Stamina or 0) + value end
				if string.find(text, L["spirit"]) and not string.find(text, "spirit of") and not string.find(text, "spirit wolf") then info.Spirit = (info.Spirit or 0) + value end
				if string.find(text, L["armor"]) and not string.find(text, "lowers their armor") and not string.find(text, "reduces.*armor") and not string.find(text, "ignores.*armor") and not string.find(text, "armor penetration") then info.Armor = (info.Armor or 0) + value end
				if string.find(text, "attack power") and not string.find(text, "when fighting") and (not string.find(text, "forms only") or class=="DRUID") and (not string.find(text, "ranged attack power") or class=="HUNTER") then info.AttackPower = (info.AttackPower or 0) + value end
				local isHealingLine = string.find(text, "healing") and not string.find(text, "healing taken") and not string.find(text, "reduces healing")
				local isFrostDamage = string.find(text, "frost spell damage") or string.find(text, "damage done by frost spells and effects")
				local isFireDamage = string.find(text, "fire spell damage") or string.find(text, "damage done by fire spells and effects")
				local isArcaneDamage = string.find(text, "arcane spell damage") or string.find(text, "damage done by arcane spells and effects")
				local isShadowDamage = string.find(text, "shadow spell damage") or string.find(text, "damage done by shadow spells and effects")
				local isNatureDamage = string.find(text, "nature spell damage") or string.find(text, "damage done by nature spells and effects")
				local isHolyDamage = string.find(text, "holy spell damage") or string.find(text, "damage done by holy spells and effects")
				local isSchoolSpellDamage = isFrostDamage or isFireDamage or isArcaneDamage or isShadowDamage or isNatureDamage or isHolyDamage
				if (isFrostDamage and (spec=="Frost" or spec=="Elemental" or ((class=="MAGE" or class=="SHAMAN") and spec=="None"))) or
					(isFireDamage and (spec=="Fire" or spec=="Destruction" or spec=="Elemental" or ((class=="MAGE" or class=="WARLOCK" or class=="SHAMAN") and spec=="None"))) or
					(isArcaneDamage and (spec=="Arcane" or spec=="Balance" or ((class=="MAGE" or class=="DRUID") and spec=="None"))) or
					(isShadowDamage and (class=="WARLOCK" or spec=="Shadow" or (class=="PRIEST" and spec=="None"))) or
					(isNatureDamage and (spec=="Balance" or spec=="Elemental" or ((class=="DRUID" or class=="SHAMAN") and spec=="None"))) or
					(isHolyDamage and (class=="PALADIN" or (class=="PRIEST" and spec~="Shadow"))) or
					((not isSchoolSpellDamage) and (string.find(text, "spell power") or string.find(text, "spell damage") or string.find(text, "damage and healing"))) or
					(isHealingLine and isHealer) or
					(string.find(text, "increases healing done") and isHealer) then
					info.SpellPower = (info.SpellPower or 0) + value
				elseif IS_WOW_FOREVER and isHealingLine then
					-- on WoW Forever, bonus healing also grants spell damage at one third of its value
					info.SpellPower = (info.SpellPower or 0) + (value / 3)
				end
				local isSpellOnlyLine = string.find(text, "with spells") or string.find(text, "spell critical") or string.find(text, "spell hit")
				local isCritProcOrModifier = string.find(text, "on critical strike") or string.find(text, "deal a critical strike") or string.find(text, "from critical strike") or string.find(text, "critical strike damage")
				if IS_WOW_FOREVER then
					-- WoW Forever combines melee, ranged and spell critical strike on gear (14 rating = 1%)
					if string.find(text, "critical strike") and (not isCritProcOrModifier) and ((not isSpellOnlyLine) or isCasterOrHealer) then
						info.Crit = (info.Crit or 0) + (value * (isPercentLine and 14 or 1))
					end
				elseif TOC_VERSION_CURRENT < TOC_VERSION_WOTLK then
					if (string.find(text, "critical strike with spells by") or string.find(text, "spell critical strike") or string.find(text, "spell critical rating")) and (not isCritProcOrModifier) then info.SpellCrit = (info.SpellCrit or 0) + value end
					if string.find(text, "critical strike by") and (not isCritProcOrModifier) then info.Crit = (info.Crit or 0) + value end
					if string.find(text, "hit with spells by") or string.find(text, "spell hit rating by") then info.SpellHit = (info.SpellHit or 0) + value end
				else
					if string.find(text, "critical strike") and (not isCritProcOrModifier) then info.Crit = (info.Crit or 0) + value end
				end
				if TOC_VERSION_CURRENT < TOC_VERSION_WOD then
					local isHitStatLine = string.find(text, "chance to hit by") or string.find(text, "improves hit rating by") or string.find(text, "your hit rating by")
						or (IS_WOW_FOREVER and (string.find(text, "hit rating") or string.find(text, "chance to hit")))
					if isHitStatLine and ((not isSpellOnlyLine) or isCasterOrHealer) then
						info.Hit = (info.Hit or 0) + (value * ((IS_WOW_FOREVER and isPercentLine) and 10 or 1))
					end
				end
				if IS_WOW_FOREVER then
					if string.find(text, "expertise") then info.Expertise = (info.Expertise or 0) + (value * (isPercentLine and 10 or 1)) end
					if string.find(text, "armor penetration") then info.ArmorPenetration = (info.ArmorPenetration or 0) + value end
					if string.find(text, "spell penetration") or string.find(text, "spell piercing") then info.SpellPenetration = (info.SpellPenetration or 0) + value end
				end
				if string.find(text, "haste") then info.Haste = (info.Haste or 0) + (value * ((IS_WOW_FOREVER and isPercentLine) and 10 or 1)) end
				if string.find(text, "mana per 5") or string.find(text, "mana every 5") then info.Mp5 = (info.Mp5 or 0) + value end
				if string.find(text, "meta socket") then info.MetaSockets = info.MetaSockets + 1 end
				if string.find(text, "red socket") then info.RedSockets = info.RedSockets + 1 end
				if string.find(text, "yellow socket") then info.YellowSockets = info.YellowSockets + 1 end
				if string.find(text, "blue socket") then info.BlueSockets = info.BlueSockets + 1 end
				if string.find(text, "dodge") and not string.find(text, "when you dodge") and not string.find(text, "cannot be dodged") then info.Dodge = (info.Dodge or 0) + (value * ((IS_WOW_FOREVER and isPercentLine) and 12 or 1)) end
				if string.find(text, "parry") and not string.find(text, "when you parry") and not string.find(text, "cannot be parried") then info.Parry = (info.Parry or 0) + (value * ((IS_WOW_FOREVER and isPercentLine) and 15 or 1)) end
				if string.find(text, L["block"]) and not string.find(text, "when you block") and not string.find(text, "cannot be blocked") then info.Block = (info.Block or 0) + (value * ((IS_WOW_FOREVER and isPercentLine) and 5 or 1)) end
				if string.find(text, "defense") then info.Defense = (info.Defense or 0) + value end
				if string.find(text, "mastery") then info.Mastery = (info.Mastery or 0) + value end
				if string.find(text, "multistrike") then info.Multistrike = (info.Multistrike or 0) + value end
				if string.find(text, "versatility") then info.Versatility = (info.Versatility or 0) + value end
				if string.find(text, "experience gained") then info.ExperienceGained = (info.ExperienceGained or 0) + value end
				if info.classID == Enum.ItemClass.Weapon then
					if string.find(text, "damage per second") then info.DPS = (info.DPS or 0) + value end
					local minDamage, maxDamage = string.match(text, "^([0-9]+%.?[0-9]*) ?%- ?([0-9]+%.?[0-9]*) damage")
					if minDamage and maxDamage then
						info.Damage = (info.Damage or 0) + ((tonumber(minDamage) + tonumber(maxDamage))/2)
						minDamage, maxDamage = nil, nil
					end
				end
			end
			--check for being a pattern or the like
			if string.find(text, "pattern:") then info.unusable = 1 end
			if string.find(text, "plans:") then info.unusable = 1 end

			--check for red text on the left
			if (not isInItemSetSection) and ((g==0 or r/g>3) and (b==0 or r/b>3) and math.abs(b-g)<0.1 and r>0.5 and textLeftText) then --this is red text
				--if Within5levels was already set but we found another red text, clear it, because we really can't use this
				if info.Within5levels then info.Within5levels = nil end
				--if there's not already a reason we cannot use and this is just a required level, check if it's within 5 levels
				if (not info.unusable and string.find(text, "requires level") and value - UnitLevel("player") <= 5) then
					info.Within5levels = 1
				end
				info.reason = "(found red text: \""..((textLeftText:len() > 25) and ((textLeftText):sub(1,20).."[...]") or textLeftText).."\")"
				info.unusable = 1
			end

			--check for red text on the right side
			local textRight, textRightText
			if tooltipData and tooltipData.lines then
				textRight = tooltipData.lines[i].rightText or tooltipData.lines[i].textRight
				textRightText = textRight
			else
				textRight = _G["JimJimGearTooltipTextRight"..i]
			end
			if textRight then
				local r, g, b
				if textRight.GetTextColor then
					r, g, b = textRight:GetTextColor()
				else
					r, g, b = tooltipData.lines[i].rightColor:GetRGB()
				end
				if not textRightText then
					textRightText = textRight:GetText()
				end
				if issecretvalue and issecretvalue(textRightText) then
					info.unusable = 1
					info.reason = "(item data is restricted right now)"
					return info
				end
				if (not isInItemSetSection) and ((g==0 or r/g>3) and (b==0 or r/b>3) and math.abs(b-g)<0.1 and r>0.5 and textRightText) then --this is red text
					info.reason = "(found red text: \""..textRightText.."\")"
					info.unusable = 1
				end
			end
		end
	end

	if info.RedSockets == 0 then info.RedSockets = nil end
	if info.YellowSockets == 0 then info.YellowSockets = nil end
	if info.BlueSockets == 0 then info.BlueSockets = nil end
	if info.MetaSockets == 0 then info.MetaSockets = nil end

	if info.isWeaponOrOffHand then
		if (info.classID == Enum.ItemClass.Weapon) and (info.subclassID == (Enum.ItemWeaponSubclass.Fishingpole or 20)) then
			info.unusable = 1
			info.reason = "(fishing pole)"
		elseif info.invType == Enum.InventoryType.IndexWeaponmainhandType then
			if ((weapons == "dagger")
			or (weapons == "dagger and any"))
			and info.subclassID ~= Enum.ItemWeaponSubclass.Dagger then
				info.unusable = 1
				info.reason = "("..RAID_CLASS_COLORS[class]:WrapTextInColorCode(spec.." "..localizedClass).." needs a dagger main hand)"
			elseif weapons == "2h"
			or (weapons == "2hDW" and CanDualWield() and IsPlayerSpell(46917)) or
			((TOC_VERSION_CURRENT >= TOC_VERSION_MOP)
			and weapons == "ranged") then
				info.unusable = 1
				info.reason = "("..RAID_CLASS_COLORS[class]:WrapTextInColorCode(spec.." "..localizedClass).." needs a two-handed weapon)"
			end
		elseif info.invType == Enum.InventoryType.IndexShieldType then
			if (weapons ~= "weapon and shield") and (weapons ~= "any") then
				info.unusable = 1
				info.reason = "("..RAID_CLASS_COLORS[class]:WrapTextInColorCode(spec.." "..localizedClass).." should not use a shield)"
			end
		elseif info.invType == Enum.InventoryType.Index2HweaponType then
			if weapons == "weapon and shield" then
				info.unusable = 1
				info.reason = "("..RAID_CLASS_COLORS[class]:WrapTextInColorCode(spec.." "..localizedClass).." needs a weapon and shield)"
			elseif weapons == "dual wield" and CanDualWield() and (not IsPlayerSpell(46917)) then
				info.unusable = 1
				info.reason = "("..RAID_CLASS_COLORS[class]:WrapTextInColorCode(spec.." "..localizedClass).." should dual wield one-handers)"
			elseif weapons == "2hDW" and CanDualWield() and IsPlayerSpell(46917) then
				if info.subclassID == Enum.ItemWeaponSubclass.Staff then
					info.unusable = 1
					info.reason = "(Titan's Grip doesn't work with a staff)"
				elseif info.subclassID == Enum.ItemWeaponSubclass.Polearm and TOC_VERSION_CURRENT < TOC_VERSION_MOP then
					info.unusable = 1
					info.reason = "(Titan's Grip doesn't work with a polearm)"
				end
			elseif ((TOC_VERSION_CURRENT >= TOC_VERSION_MOP)
			and weapons == "ranged") then
				info.unusable = 1
				info.reason = "("..RAID_CLASS_COLORS[class]:WrapTextInColorCode(spec.." "..localizedClass).." should use a ranged weapon)"
			end
		elseif info.invType == Enum.InventoryType.IndexHoldableType then
			if weapons == "2h"
			or (weapons == "dual wield" and CanDualWield())
			or weapons == "weapon and shield"
			or ((TOC_VERSION_CURRENT >= TOC_VERSION_MOP)
			and weapons == "ranged") then
				info.unusable = 1
				info.reason = "("..RAID_CLASS_COLORS[class]:WrapTextInColorCode(spec.." "..localizedClass).." needs the off-hand for a weapon or shield)"
			end
		elseif info.invType == Enum.InventoryType.IndexWeaponoffhandType then
			if weapons == "2h"
			or ((TOC_VERSION_CURRENT >= TOC_VERSION_MOP)
			and weapons == "ranged") then
				info.unusable = 1
				info.reason = "("..RAID_CLASS_COLORS[class]:WrapTextInColorCode(spec.." "..localizedClass).." needs a two-handed weapon)"
			elseif weapons == "dagger"
			and info.subclassID ~= Enum.ItemWeaponSubclass.Dagger then
				info.unusable = 1
				info.reason = "("..RAID_CLASS_COLORS[class]:WrapTextInColorCode(spec.." "..localizedClass).." needs a dagger in the off-hand)"
			elseif weapons == "weapon and shield"
			and (info.classID ~= Enum.ItemClass.Armor)
			and (info.subclassID ~= Enum.ItemArmorSubclass.Shield) then
				info.unusable = 1
				info.reason = "("..RAID_CLASS_COLORS[class]:WrapTextInColorCode(spec.." "..localizedClass).." needs a shield in the off-hand)"
			elseif weapons == "dual wield"
			and CanDualWield()
			and (not IsPlayerSpell(46917))
			and (info.classID == Enum.ItemClass.Armor)
			and (info.subclassID == Enum.ItemArmorSubclass.Shield) then
				info.unusable = 1
				info.reason = "("..RAID_CLASS_COLORS[class]:WrapTextInColorCode(spec.." "..localizedClass).." should dual wield and not use a shield)"
			end
		elseif info.invType == Enum.InventoryType.IndexWeaponType then
			if weapons == "2h"
			or ((TOC_VERSION_CURRENT >= TOC_VERSION_MOP)
			and (weapons == "ranged")) then
				info.unusable = 1
				info.reason = "("..RAID_CLASS_COLORS[class]:WrapTextInColorCode(spec.." "..localizedClass).." should use a two-handed weapon)"
			elseif (weapons == "2hDW" and CanDualWield() and IsPlayerSpell(46917)) then
				info.unusable = 1
				info.reason =  "("..RAID_CLASS_COLORS[class]:WrapTextInColorCode(spec.." "..localizedClass).." should dual wield two-handers)"
			elseif (weapons == "dagger"
			and info.subclassID ~= Enum.ItemWeaponSubclass.Dagger) then
				info.unusable = 1
				info.reason = "("..RAID_CLASS_COLORS[class]:WrapTextInColorCode(spec.." "..localizedClass).." needs a dagger in each hand)"
			end
		elseif (TOC_VERSION_CURRENT >= TOC_VERSION_MOP)
		and (info.invType == Enum.InventoryType.IndexRangedType)
		and	(weapons ~= "ranged"
		and info.subclassID ~= Enum.ItemWeaponSubclass.Wand) then
			info.unusable = 1
			info.reason = "("..RAID_CLASS_COLORS[class]:WrapTextInColorCode(spec.." "..localizedClass).." should not use a ranged 2h weapon)"
		end
	end

	info.equipped = not not inventoryID

	if info.isGear or info.isMount then
		info.shouldShowScoreInTooltip = 1
	end
	if (not info.unusable) and (info.isGear or info.isMount) then
		info.usable = 1
	elseif not (info.isGear or info.isMount) then
		info.unusable = 1
		info.reason = "(item can't be equipped. info.invType = '".. tostring(info.invType) .."')"
	end

	--caching did not show a performance benefit, so commented this out
	-- if not JimJimGearIsItemDataMissing then
	-- 	JimJimGearItemInfoCache[info.linkHash] = info
	-- end

	return info
end

function JimJimGearGetPawnScales()
	JimJimGearPawnScales = {
		{
			["label"] = "Visible",
			["subLabels"] = {}
		},
		{
			["label"] = "Hidden",
			["subLabels"] = {}
		}
	}
	JimJimGearPawnScalesFromPawn = PawnGetAllScalesEx()
	for _, v in ipairs(JimJimGearPawnScalesFromPawn) do
		if v["IsVisible"] then
			table.insert(JimJimGearPawnScales[1]["subLabels"], v["LocalizedName"] or v["Name"])
		else
			table.insert(JimJimGearPawnScales[2]["subLabels"], v["LocalizedName"] or v["Name"])
		end
	end
	return JimJimGearPawnScales
end

function JimJimGearGetPawnScaleName(scaleNameToFind)
	local realLocalizedClass, realClass, realSpec, realClassID = JimJimGearDetectClassAndSpec()
	local overrideLocalizedClass, overrideClass, overrideSpec, overrideClassID = JimJimGearGetClassAndSpec()

	-- Try to find the selected Pawn scale
	if JimJimGearDB.OverridePawnScale and JimJimGearDB.PawnScale then
		if not JimJimGearPawnScales then JimJimGearGetPawnScales() end
		scaleNameToFind = scaleNameToFind or JimJimGearDB.PawnScale
		for trueScaleName, scale in pairs(PawnCommon.Scales) do
			if ((scaleNameToFind == trueScaleName)
			or (scale.LocalizedName
			and (scaleNameToFind == scale.LocalizedName)))
			and scale.Values
			and next(scale.Values) then
				return trueScaleName, scale.LocalizedName
			end
		end
	end

	if JimJimGearDB.Override then

		-- Try to find a visible scale with name matching the full JimJimGearDB.OverrideSpec string (example: "Paladin: Protection")
		for scaleName, scale in pairs(PawnCommon.Scales) do
			if PawnIsScaleVisible(scaleName)
			and JimJimGearDB.OverrideSpec
			and JimJimGearDB.OverrideSpec == scaleName
			and scale.Values
			and next(scale.Values) then
				return scaleName, scale.LocalizedName
			end
		end

		-- Try to find a visible scale with localized name matching the full JimJimGearDB.OverrideSpec string (example: "Paladin: Protection")
		for scaleName, scale in pairs(PawnCommon.Scales) do
			if PawnIsScaleVisible(scaleName)
			and JimJimGearDB.OverrideSpec
			and JimJimGearDB.OverrideSpec == scale.LocalizedName
			and scale.Values
			and next(scale.Values) then
				return scaleName, scale.LocalizedName
			end
		end

		-- Try to find a visible scale with class ID matching the override class ID and override spec name found in the localized scale name (example: "Protection")
		for scaleName, scale in pairs(PawnCommon.Scales) do
			if PawnIsScaleVisible(scaleName)
			and JimJimGearDB.OverrideSpec
			and overrideClassID == scale.ClassID
			and scale.LocalizedName
			and string.find(scale.LocalizedName, overrideSpec)
			and scale.Values and next(scale.Values) then
				return scaleName, scale.LocalizedName
			end
		end

		-- Try to find a visible scale matching just the override spec name (example: "Protection")
		for scaleName, scale in pairs(PawnCommon.Scales) do
			if PawnIsScaleVisible(scaleName)
			and overrideSpec == scaleName
			and scale.Values
			and next(scale.Values) then
				return scaleName, scale.LocalizedName
			end
		end

		-- Try to find a visible scale with name matching just the override localized class name (example: "Paladin")
		for scaleName, scale in pairs(PawnCommon.Scales) do
			if PawnIsScaleVisible(scaleName)
			and overrideLocalizedClass == scaleName
			and scale.Values
			and next(scale.Values) then
				return scaleName, scale.LocalizedName
			end
		end

		-- Try to find any scale matching the full JimJimGearDB.OverrideSpec string (example: "Paladin: Protection")
		for scaleName, scale in pairs(PawnCommon.Scales) do
			if JimJimGearDB.OverrideSpec
			and JimJimGearDB.OverrideSpec == scaleName
			and scale.Values
			and next(scale.Values) then
				return scaleName, scale.LocalizedName
			end
		end

		-- Try to find any scale with localized name matching the full JimJimGearDB.OverrideSpec string (example: "Paladin: Protection")
		for scaleName, scale in pairs(PawnCommon.Scales) do
			if JimJimGearDB.OverrideSpec
			and JimJimGearDB.OverrideSpec == scale.LocalizedName
			and scale.Values
			and next(scale.Values) then
				return scaleName, scale.LocalizedName
			end
		end

		-- Try to find any scale with class ID matching the override class ID and name containing the override spec name (example: "Protection")
		for scaleName, scale in pairs(PawnCommon.Scales) do
			if scale.ClassID == overrideClassID
			and string.find(scaleName, overrideSpec)
			and scale.Values
			and next(scale.Values) then
				return scaleName, scale.LocalizedName
			end
		end

		-- Try to find any scale with name containing just the override spec name (example: "Protection")
		for scaleName, scale in pairs(PawnCommon.Scales) do
			if string.find(scaleName, overrideSpec)
			and scale.Values
			and next(scale.Values) then
				return scaleName, scale.LocalizedName
			end
		end

		-- Try to find any scale with class ID matching override class ID
		for scaleName, scale in pairs(PawnCommon.Scales) do
			if overrideClassID == scale.ClassID
			and scale.Values
			and next(scale.Values) then
				return scaleName, scale.LocalizedName
			end
		end

		-- Try to find any scale with name containing just the override localized class name (example: "Paladin")
		for scaleName, scale in pairs(PawnCommon.Scales) do
			if string.find(scaleName, overrideLocalizedClass)
			and scale.Values
			and next(scale.Values) then
				return scaleName, scale.LocalizedName
			end
		end

		-- Try to find any scale with name containing just the override class name (example: "PALADIN")
		for scaleName, scale in pairs(PawnCommon.Scales) do
			if string.find(scaleName, overrideClass)
			and scale.Values
			and next(scale.Values) then
				return scaleName, scale.LocalizedName
			end
		end

	end

	local realClassAndSpec = realLocalizedClass..": "..realSpec

	-- Try to find a visible scale matching the real class and spec string (example: "Warrior: Arms")
	for scaleName, scale in pairs(PawnCommon.Scales) do
		if PawnIsScaleVisible(scaleName)
		and realClassAndSpec == scaleName
		and scale.Values
		and next(scale.Values) then
			return scaleName, scale.LocalizedName
		end
	end

	-- Try to find a visible scale matching the real localized class and spec string (example: "Warrior: Arms")
	for scaleName, scale in pairs(PawnCommon.Scales) do
		if PawnIsScaleVisible(scaleName)
		and realClassAndSpec == scale.LocalizedName
		and scale.Values
		and next(scale.Values) then
			return scaleName, scale.LocalizedName
		end
	end

	-- Try to find a visible scale with matching real class ID and with localized name containing the real spec name (example: "Arms")
	for scaleName, scale in pairs(PawnCommon.Scales) do
		if PawnIsScaleVisible(scaleName)
		and scale.ClassID == realClassID
		and scale.LocalizedName
		and string.find(scale.LocalizedName, realSpec)
		and scale.Values
		and next(scale.Values) then
			return scaleName, scale.LocalizedName
		end
	end

	-- Try to find a visible scale matching just the real spec name (example: "Arms")
	for scaleName, scale in pairs(PawnCommon.Scales) do
		if PawnIsScaleVisible(scaleName)
		and realSpec == scaleName
		and scale.Values
		and next(scale.Values) then
			return scaleName, scale.LocalizedName
		end
	end

	-- Try to find a visible scale matching just the real class name (example: "Warrior")
	for scaleName, scale in pairs(PawnCommon.Scales) do
		if PawnIsScaleVisible(scaleName)
		and realLocalizedClass == scaleName
		and scale.Values
		and next(scale.Values) then
			return scaleName, scale.LocalizedName
		end
	end

	-- Try to find any scale matching the real class and spec string (example: "Warrior: Arms")
	for scaleName, scale in pairs(PawnCommon.Scales) do
		if realClassAndSpec == scaleName
		and scale.Values
		and next(scale.Values) then
			return scaleName, scale.LocalizedName
		end
	end

	-- Try to find any scale matching the real localized class and spec string (example: "Warrior: Arms")
	for scaleName, scale in pairs(PawnCommon.Scales) do
		if realClassAndSpec == scale.LocalizedName
		and scale.Values
		and next(scale.Values) then
			return scaleName, scale.LocalizedName
		end
	end

	-- Try to find any scale matching just the real spec name (example: "Arms")
	for scaleName, scale in pairs(PawnCommon.Scales) do
		if realSpec == scaleName
		and scale.Values
		and next(scale.Values) then
			return scaleName, scale.LocalizedName
		end
	end

	-- Try to find any scale matching just the real localized class name (example: "Warrior")
	for scaleName, scale in pairs(PawnCommon.Scales) do
		if realLocalizedClass == scaleName
		and scale.Values
		and next(scale.Values) then
			return scaleName, scale.LocalizedName
		end
	end

	-- Try to find the matching class with the matching real spec in the localized scale name
	for scaleName, scale in pairs(PawnCommon.Scales) do
		if scale.ClassID == realClassID
		and scale.LocalizedName
		and string.find(scale.LocalizedName, realSpec)
		and scale.Values
		and next(scale.Values) then
			return scaleName, scale.LocalizedName
		end
	end

	-- Try to find the matching class with the matching real spec in the scale name
	for scaleName, scale in pairs(PawnCommon.Scales) do
		if scale.ClassID == realClassID
		and string.find(scaleName, realSpec)
		and scale.Values
		and next(scale.Values) then
			return scaleName, scale.LocalizedName
		end
	end

	-- Try to find the matching real class
	for scaleName, scale in pairs(PawnCommon.Scales) do
		if scale.ClassID == realClassID
		and scale.Values
		and next(scale.Values) then
			return scaleName, scale.LocalizedName
		end
	end

	-- Use the first visible
	for scaleName, scale in pairs(PawnCommon.Scales) do
		if PawnIsScaleVisible(scaleName)
		and scale.Values
		and next(scale.Values) then
			return scaleName, scale.LocalizedName
		end
	end

	-- Just use the first one that has values
	for ScaleName, Scale in pairs(PawnCommon.Scales) do
		if Scale.Values and next(Scale.Values) then
			return ScaleName, Scale.LocalizedName
		end
	end
end

function JimJimGearGetWeaponType(itemClassID, itemSubClassID)
	--ask WoW what type of weapon it is
	if (itemClassID == Enum.ItemClass.Weapon) or ((itemClassID == Enum.ItemClass.Armor) and (itemSubClassID == Enum.ItemArmorSubclass.Shield)) then
		return itemSubClassID
	end
end

function JimJimGearDetermineItemScore(info)
	if info.empty then return 0 end
	if info.isMount and (not info.alreadyKnown) then
		return math.huge
	end
	if info.classID == Enum.ItemClass.Container then
		if info.subclassID == 0 then -- generic (typical) bag; there's no Enum.ItemContainerSubclass
			return info.numBagSlots or 0
		else
			return (info.numBagSlots or 0) * E -- specialized bags suck, so consider them only better than nothing
		end
	elseif info.isAmmoBag and info.numBagSlots and (UnitClassBase("player") == "HUNTER") then
		return info.numBagSlots + (info.ammoBagRangedAttackSpeed and info.ammoBagRangedAttackSpeed or 0)
	end

	if JimJimGearDB.UsePawn and PawnIsReady and PawnIsReady() then
		local pawnItemData = PawnGetItemData(info.link)
		if pawnItemData then
			local score = PawnGetSingleValueFromItem(pawnItemData, JimJimGearGetPawnScaleName())
			if score == 0 then
				return E
			else
				return score or 0
			end
		end
	end

	-- This error trap sucks, but execution can reach here with no JimJimGearCurrentWeighting and I don't know how
	if (not JimJimGearCurrentWeighting) then
		JimJimGearSetStatWeights()
		if (not JimJimGearCurrentWeighting) then return 0 end
	end

	local weaponDpsScale = 1
	if IS_WOW_FOREVER or TOC_VERSION_CURRENT < TOC_VERSION_MOP then
		local _, playerClass, playerSpec = JimJimGearGetClassAndSpec()
		if playerClass == "HUNTER" then
			-- On Classic / WoW Forever, melee slots are primarily stat sticks for ranged hunters; Survival gets partial melee value
			if info.isWeaponOrOffHand and not info.isRangedWeapon then
				weaponDpsScale = (playerSpec == "Survival") and 0.35 or 0.10
			end
		elseif info.isRangedWeapon and (playerClass == "WARRIOR" or playerClass == "ROGUE") then
			-- Warriors and Rogues use ranged weapons as stat sticks rather than for ranged DPS
			weaponDpsScale = 0.05
		end
	end

	local score = (JimJimGearCurrentWeighting.Strength or 0) * (info.Strength or 0) +
		(JimJimGearCurrentWeighting.Agility or 0) * (info.Agility or 0) +
		(JimJimGearCurrentWeighting.Stamina or 0) * (info.Stamina or 0) +
		(JimJimGearCurrentWeighting.Intellect or 0) * (info.Intellect or 0) +
		(JimJimGearCurrentWeighting.Spirit or 0) * (info.Spirit or 0) +
		(JimJimGearCurrentWeighting.Armor or 0) * (info.Armor or 0) +
		(JimJimGearCurrentWeighting.Dodge or 0) * (info.Dodge or 0) +
		(JimJimGearCurrentWeighting.Parry or 0) * (info.Parry or 0) +
		(JimJimGearCurrentWeighting.Block or 0) * (info.Block or 0) +
		(JimJimGearCurrentWeighting.Defense or 0) * (info.Defense or 0) +
		(JimJimGearCurrentWeighting.SpellPower or 0) * (info.SpellPower or 0) +
		(JimJimGearCurrentWeighting.SpellPenetration or 0) * (info.SpellPenetration or 0) +
		(JimJimGearCurrentWeighting.Haste or 0) * (info.Haste or 0) +
		(JimJimGearCurrentWeighting.Mp5 or 0) * (info.Mp5 or 0) +
		(JimJimGearCurrentWeighting.AttackPower or 0) * (info.AttackPower or 0) +
		(JimJimGearCurrentWeighting.ArmorPenetration or 0) * (info.ArmorPenetration or 0) +
		(JimJimGearCurrentWeighting.Crit or 0) * (info.Crit or 0) +
		(JimJimGearCurrentWeighting.SpellCrit or 0) * (info.SpellCrit or 0) +
		(JimJimGearCurrentWeighting.Hit or 0) * (info.Hit or 0) +
		(JimJimGearCurrentWeighting.SpellHit or 0) * (info.SpellHit or 0) +
		(JimJimGearCurrentWeighting.Expertise or 0) * (info.Expertise or 0) +
		(JimJimGearCurrentWeighting.RedSockets or 0) * (info.RedSockets or 0) +
		(JimJimGearCurrentWeighting.YellowSockets or 0) * (info.YellowSockets or 0) +
		(JimJimGearCurrentWeighting.BlueSockets or 0) * (info.BlueSockets or 0) +
		(JimJimGearCurrentWeighting.MetaSockets or 0) * (info.MetaSockets or 0) +
		(JimJimGearCurrentWeighting.Mastery or 0) * (info.Mastery or 0) +
		(JimJimGearCurrentWeighting.Multistrike or 0) * (info.Multistrike or 0) +
		(JimJimGearCurrentWeighting.Versatility or 0) * (info.Versatility or 0) +
		(JimJimGearCurrentWeighting.DPS or 0) * (info.DPS or 0) * weaponDpsScale +
		(JimJimGearCurrentWeighting.Damage or 0) * (info.Damage or 0) * weaponDpsScale +
		((UnitLevel("player") < maxPlayerLevel and not (IsXPUserDisabled and IsXPUserDisabled())) and
		(JimJimGearCurrentWeighting.ExperienceGained or 0) * (info.ExperienceGained or 0) or 0)
	if score == 0 then
		return E
	else
		return score or 0
	end
end

function JimJimGearIsMountItemAlreadyCollected(itemID)
	local mountSpellID = select(2,GetItemSpell(itemID))
	if GetItemCount(itemID, true) > 0 or
	(mountSpellID and IsPlayerSpell(mountSpellID)) or
	(C_MountJournal and C_MountJournal.GetMountInfoByID and C_MountJournal.GetMountFromItem and
	select(11,C_MountJournal.GetMountInfoByID(C_MountJournal.GetMountFromItem(itemID)))) then
		return true
	elseif GetNumCompanions then
		local itemName = C_Item.GetItemNameByID(itemID)
		local numCollectedMounts = GetNumCompanions("MOUNT")
		for i = 1, numCollectedMounts do
			if select(2,GetCompanionInfo("MOUNT", i)) == itemName then
				return true
			end
		end
	end
end

function JimJimGearGetAllBagsNumFreeSlots()
	local slotCount = 0
	for i = 0, NUM_BAG_SLOTS do
		local freeSlots, bagType = GetContainerNumFreeSlots(i)
		if (bagType == 0) then
			slotCount = slotCount + freeSlots
		end
	end
	return slotCount
end

function JimJimGearPutItemInEmptyBagSlot()
	if GetContainerNumFreeSlots(BACKPACK_CONTAINER) > 0 then PutItemInBackpack() end
	for i = 1, NUM_BAG_SLOTS do
		local freeSlots, bagType = GetContainerNumFreeSlots(i)
		if (bagType == 0 and freeSlots > 0) then
			PutItemInBag(CONTAINER_BAG_OFFSET+i)
		end
	end
end

function JimJimGearScan()
	JimJimGearSetStatWeights()
	if (not JimJimGearCurrentWeighting) then
		local localizedClass, class, spec = JimJimGearGetClassAndSpec()
		JimJimGearPrint("JimJimGear: No weighting set for "..RAID_CLASS_COLORS[class]:WrapTextInColorCode(spec.." "..localizedClass)..".", 0)
		return
	end
	JimJimGearPrint("JimJimGear: Scanning bags for upgrades.", 2)
	if (not JimJimGearConsiderAllItems()) then
		JimJimGearPrint("JimJimGear: Nothing better was found", 1)
	end
end

--[[ JimJimGearRecursivePrint(struct, [limit], [indent])   Recursively print arbitrary data.
	Set limit (default 100) to stanch infinite loops.
	Indents tables as [KEY] VALUE, nested tables as [KEY] [KEY]...[KEY] VALUE
	Set indent ("") to prefix each line:    Mytable [KEY] [KEY]...[KEY] VALUE
--]]
function JimJimGearRecursivePrint(s, l, i) -- recursive Print (structure, limit, indent)
	l = (l) or 100; i = i or ""	-- default item limit, indent string
	if (l<1) then print "ERROR: Item limit reached."; return l-1 end;
	local ts = type(s);
	if (ts ~= "table") then print (i,ts,s); return l-1 end
	print (i,ts);           -- print "table"
	for k,v in pairs(s) do  -- print "[KEY] VALUE"
		l = JimJimGearRecursivePrint(v, l, i.."["..tostring(k).."]");
		if (l < 0) then break end
	end
	return l
end

local function localDump(o)
	if type(o) == 'table' then
		local s = '{' .. string.char(10)
		for k,v in pairs(o) do
			if type(k) == 'string' then k = '"'..k..'"' end
			s = '  ' .. s .. '['..tostring(k)..'] = ' .. localDump(v) .. ',' .. string.char(10)
		end
		return s .. '}' .. string.char(10)
	else
		return tostring(o)
	end
end

function JimJimGearDump(o)
	JimJimGearPrint(localDump(o))
end

function JimJimGearGetTooltipScoreComparisonInfo(info, equipped)
	local lowestScoringValidGearSlot
	local lowestScoringValidGearSlotScore = JimJimGearDetermineItemScore(info)
	local lowestScoringValidGearInfo = info
	local equippedSetScore = 0
	for i=1,(info.numValidGearSlots or 0) do
		equippedSetScore = equippedSetScore + (JimJimGearEquippedItems[info.validGearSlots[i]].score or 0)
	end
	if info.is2hWeapon and (not (CanDualWield() and IsPlayerSpell(46917))) then
		local mainHandInfo = JimJimGearReadItemInfo(INVSLOT_MAINHAND)
		local mainHandScore = JimJimGearDetermineItemScore(mainHandInfo)
		local offHandScore = JimJimGearDetermineItemScore(JimJimGearReadItemInfo(INVSLOT_OFFHAND))
		local oneHandedWeaponsScore = mainHandScore + offHandScore
		lowestScoringValidGearInfo = mainHandInfo
		lowestScoringValidGearSlot = INVSLOT_MAINHAND
		lowestScoringValidGearSlotScore = oneHandedWeaponsScore
		equippedSetScore = oneHandedWeaponsScore
	elseif info.is1hWeaponOrOffHand
	and JimJimGearIsTwoHandEquipped() then
		lowestScoringValidGearInfo = JimJimGearReadItemInfo(INVSLOT_MAINHAND)
		lowestScoringValidGearSlot = INVSLOT_MAINHAND
		lowestScoringValidGearSlotScore = JimJimGearDetermineItemScore(lowestScoringValidGearInfo)
		equippedSetScore = lowestScoringValidGearSlotScore
	else
		if info.validGearSlots then
			local firstValidGearSlot = info.validGearSlots[1]
			lowestScoringValidGearSlot = firstValidGearSlot
			lowestScoringValidGearSlotScore = JimJimGearEquippedItems[firstValidGearSlot].score
			lowestScoringValidGearInfo = JimJimGearEquippedItems[firstValidGearSlot].info
			for _, gearSlot in ipairs(info.validGearSlots) do
				local skipThisSlot = false
				for _, otherGearSlot in pairs(info.validGearSlots) do
					if gearSlot ~= otherGearSlot then
						if not JimJimGearIsGearPairEquippableTogether(info, JimJimGearEquippedItems[otherGearSlot].info) then
							skipThisSlot = true
						end
					end
				end
				if (not skipThisSlot) and
				(JimJimGearEquippedItems[gearSlot].info.empty or
				(JimJimGearEquippedItems[gearSlot].score <= lowestScoringValidGearSlotScore)) then
					lowestScoringValidGearInfo = JimJimGearEquippedItems[gearSlot].info
					lowestScoringValidGearSlot = gearSlot
					lowestScoringValidGearSlotScore = JimJimGearEquippedItems[gearSlot].score
				end
			end
		end
		if info.is1hWeaponOrOffHand and not equipped then
			equippedSetScore = JimJimGearEquippedItems[INVSLOT_MAINHAND].score + JimJimGearEquippedItems[INVSLOT_OFFHAND].score
		end
	end
	return lowestScoringValidGearInfo, lowestScoringValidGearSlotScore, lowestScoringValidGearSlot, equippedSetScore
end

function JimJimGearGetOppositeHandSlot(invSlot)
	if (invSlot ~= INVSLOT_MAINHAND) and (invSlot ~= INVSLOT_OFFHAND) then return end
	return (invSlot == INVSLOT_MAINHAND and INVSLOT_OFFHAND or INVSLOT_MAINHAND)
end

function JimJimGearIsGearPairEquippableTogether(a, b)
	if (not a) or (not b) or a.empty or b.empty then return 1 end
	if (not a.validGearSlots)
	or (not b.validGearSlots)
	or (a.guid == b.guid)
	or ((a.id == b.id)
	and ((GetItemCount(a.id, true) < 2)
	or (a.unique)))
	or (a.uniqueType and (a.uniqueType == b.uniqueType) and (a.numEquippable < 2) and (b.numEquippable < 2))
	or (a.ammoBagRangedAttackSpeed and b.ammoBagRangedAttackSpeed)
	or ((a.is1hWeaponOrOffHand and b.is1hWeaponOrOffHand)
	and ((weapons == "dagger and any")
	and (a.subclassID ~= Enum.ItemWeaponSubclass.Dagger)
	and (b.subclassID ~= Enum.ItemWeaponSubclass.Dagger))
	or ((weapons == "weapon and shield")
	and (a.subclassID ~= Enum.ItemArmorSubclass.Shield)
	and (b.subclassID ~= Enum.ItemArmorSubclass.Shield))) then
		-- JimJimGearPrint("AG: "..a.link.." ("..(a.guid or "missing guid")..") and "..b.link.." ("..(b.guid or "missing guid")..") are not equippable together", 3)
		return
	end
	for _, firstSlot in pairs(a.validGearSlots) do
		for _, secondSlot in pairs(b.validGearSlots) do
			if (firstSlot ~= secondSlot)
			and (not (((firstSlot == INVSLOT_MAINHAND)
			or (firstSlot == INVSLOT_OFFHAND))
			and (secondSlot == INVSLOT_TABARD)))
			and (not ((firstSlot == INVSLOT_TABARD)
			and ((secondSlot == INVSLOT_MAINHAND)
			or (secondSlot == INVSLOT_OFFHAND))))
			then
				-- JimJimGearPrint("AG: "..a.link.." ("..(a.guid or "missing guid")..") and "..b.link.." ("..(b.guid or "missing guid")..") are equippable together", 3)
				return 1
			end
		end
	end
end

function JimJimGearGetBestSetItems(info)
	if not JimJimGearBestItems then JimJimGearUpdateBestItems() end
	local setSlots = JimJimGearGetSetSlots(info)
	local bestSetScore = 0
	local bestSet = {}
	local lowestBestItemIndex = 0
	local lowestBestItemScore = 0
	local bestItem
	local thisIsABestItem
	if setSlots then
		for i,slot in ipairs(setSlots) do
			if (not JimJimGearBestItems) or (not JimJimGearBestItems[slot]) or (JimJimGearBestItems[slot].info and JimJimGearBestItems[slot].info.empty) then
				return bestSet, bestSetScore, 1, lowestBestItemScore
			end
			local bestInfo = JimJimGearBestItems[slot].info
			if bestInfo and (
				(
					bestInfo.link
					and bestInfo.link == info.link
				) or (
					info.guid and
					bestInfo.guid and
					bestInfo.guid == info.guid
				)
			) then
				thisIsABestItem = 1
			end
			if bestInfo
			and JimJimGearIsGearPairEquippableTogether(info, bestInfo) then
				bestItem = JimJimGearBestItems[slot]
				if lowestBestItemScore == 0
				or bestItem.score < lowestBestItemScore then
					lowestBestItemIndex = i
					lowestBestItemScore = bestItem.score
				end
				table.insert(bestSet, bestItem)
			end
		end
		if not thisIsABestItem then
			table.remove(bestSet, lowestBestItemIndex)
		end
		for i = 1,(#bestSet or 0) do
			bestSetScore = bestSetScore + bestSet[i].score
		end
	end
	return bestSet, bestSetScore, thisIsABestItem, lowestBestItemScore
end

function JimJimGearDetectHoveredItemGUID()
	local focus = GetMouseFocus()
	if (not focus) or (focus:GetObjectType() ~= "Button") then return end
	local focusParent = focus.GetParent and focus:GetParent()
	if not focusParent then return end
	local focusParentName = focusParent.GetName and focusParent:GetName()
	if not focusParentName then return end
	if focusParentName:match("PaperDoll") then
		local item = Item:CreateFromEquipmentSlot(focus:GetID())
		if (not item) or (not item.IsItemEmpty) or item:IsItemEmpty() then return end
		return item:GetItemGUID()
	elseif (
		focusParentName:match("Inv") or
		focusParentName:match("Bag") or
		focusParentName:match("Container")
	) then
		local item = Item:CreateFromBagAndSlot(focusParent:GetID(), focus:GetID())
		if (not item) or (not item.IsItemEmpty) or item:IsItemEmpty() then return end
		return item:GetItemGUID()
	end
end

function JimJimGearGetEquippedSlotFromItemGUID(guid)
	if not guid then return end
	for slot,item in pairs(JimJimGearEquippedItems) do
		if (item.info.guid == guid) and item.equipped then return slot end
	end
end

-- WoW Forever BiS tooltip index and renderer (uses T.BisLists from BisData.lua)
local bisIndexCache, bisIndexMaxRank, bisPhaseClassSpecCounts
local BIS_PHASES = {
	{ key = "preraid", label = "Pre-Raid" },
	{ key = "t1",      label = "Tier 1" },
}
local BIS_RANK_LABELS = {
	[1] = "BiS",
	[2] = "2nd BiS",
	[3] = "3rd BiS",
	[4] = "4th BiS",
	[5] = "5th BiS",
	[6] = "6th BiS",
	[7] = "7th BiS",
	[8] = "8th BiS",
	[9] = "9th BiS",
	[10] = "10th BiS",
}
local BIS_RANK_COLORS = {
	[1] = { r = 1.00, g = 0.50, b = 0.00 }, -- Legendary orange
	[2] = { r = 0.64, g = 0.21, b = 0.93 }, -- Epic purple
	[3] = { r = 0.00, g = 0.44, b = 0.87 }, -- Rare blue
	[4] = { r = 0.12, g = 1.00, b = 0.00 }, -- Uncommon green
	[5] = { r = 1.00, g = 1.00, b = 1.00 }, -- Common white
}
local BIS_RANK_FALLBACK_COLOR = { r = 0.62, g = 0.62, b = 0.62 } -- 6th-10th BiS grey

-- Maps JimJimGear's class+spec names to the matching BiS list spec keys in T.BisLists
local BIS_SPEC_MAP = {
	DRUID = {
		["Feral"] = { ["Feral DPS"] = true, ["Feral Tank"] = true },
		["Feral Combat"] = { ["Feral DPS"] = true, ["Feral Tank"] = true },
		["Guardian"] = { ["Feral Tank"] = true },
	},
	HUNTER = {
		["Survival"] = { ["Survival"] = true, ["Survival Melee"] = true },
	},
	PALADIN = {
		["Holy"] = { ["Holy"] = true, ["Shockadin"] = true },
	},
}

function JimJimGearResetBiSCache()
	bisIndexCache = nil
	bisIndexMaxRank = nil
	bisPhaseClassSpecCounts = nil
end

local function JimJimGearEnsureBiSCache()
	if not T.BisLists then return false end
	local maxRank = JimJimGearDB.BiSShowTop10 and 10 or 5
	if bisIndexCache and (bisIndexMaxRank == maxRank) then
		return true
	end
	bisIndexCache = {}
	bisPhaseClassSpecCounts = {}
	bisIndexMaxRank = maxRank
	for _, phase in ipairs(BIS_PHASES) do
		local phaseKey = phase.key
		local phaseCache = {}
		local classSpecCounts = {}
		bisIndexCache[phaseKey] = phaseCache
		bisPhaseClassSpecCounts[phaseKey] = classSpecCounts
		for classToken, specs in pairs(T.BisLists) do
			local specCount = 0
			for specName, lists in pairs(specs) do
				local slotTable = lists and lists[phaseKey]
				if slotTable then
					specCount = specCount + 1
					for _, itemList in pairs(slotTable) do
						local limit = math.min(maxRank, #itemList)
						for rank = 1, limit do
							local id = math.abs(itemList[rank])
							local entries = phaseCache[id]
							if not entries then
								entries = {}
								phaseCache[id] = entries
							end
							local existing
							for _, entry in ipairs(entries) do
								if entry.class == classToken and entry.spec == specName then
									existing = entry
									if rank < entry.rank then
										entry.rank = rank
									end
									break
								end
							end
							if not existing then
								table.insert(entries, { class = classToken, spec = specName, rank = rank })
							end
						end
					end
				end
			end
			classSpecCounts[classToken] = specCount
		end
	end
	return true
end

local function JimJimGearBuildBiSRows(rawEntries, phaseKey, playerClass, onlyClass, onlySpec, allowedSpecs)
	if (not rawEntries) or (#rawEntries == 0) then return nil end
	local rows = {}
	if onlySpec or onlyClass then
		for _, entry in ipairs(rawEntries) do
			if entry.class == playerClass and ((not allowedSpecs) or allowedSpecs[entry.spec]) then
				table.insert(rows, { class = entry.class, spec = entry.spec, rank = entry.rank })
			end
		end
	else
		-- Collapse any class where all specs list this item at the exact same rank into "<Class> - All specs"
		local perClassCount, perClassSameRank = {}, {}
		for _, entry in ipairs(rawEntries) do
			local c = entry.class
			perClassCount[c] = (perClassCount[c] or 0) + 1
			if perClassSameRank[c] == nil then
				perClassSameRank[c] = entry.rank
			elseif perClassSameRank[c] ~= entry.rank then
				perClassSameRank[c] = false
			end
		end
		local classSpecCounts = bisPhaseClassSpecCounts and bisPhaseClassSpecCounts[phaseKey]
		local collapsedDone = {}
		for _, entry in ipairs(rawEntries) do
			local c = entry.class
			if perClassSameRank[c] and perClassCount[c] == (classSpecCounts and classSpecCounts[c]) and perClassCount[c] > 1 then
				if not collapsedDone[c] then
					collapsedDone[c] = true
					table.insert(rows, { class = c, spec = nil, rank = entry.rank })
				end
			else
				table.insert(rows, { class = c, spec = entry.spec, rank = entry.rank })
			end
		end
	end

	if #rows == 0 then return nil end

	table.sort(rows, function(a, b)
		local aMine = (a.class == playerClass)
		local bMine = (b.class == playerClass)
		if aMine ~= bMine then return aMine end
		if a.rank ~= b.rank then return a.rank < b.rank end
		if a.class ~= b.class then return a.class < b.class end
		return (a.spec or "") < (b.spec or "")
	end)
	return rows
end

function JimJimGearAddBiSToTooltip(tooltip, itemID)
	if (not JimJimGearDB.BiSInTooltips) or (not itemID) then return end
	if not JimJimGearEnsureBiSCache() then return end

	local _, activeClass, activeSpec = JimJimGearGetClassAndSpec()
	local playerClass = activeClass or UnitClassBase("player")
	local onlySpec = JimJimGearDB.BiSOnlyMySpec == true
	local onlyClass = JimJimGearDB.BiSOnlyMyClass == true

	local allowedSpecs
	if onlySpec and activeSpec and activeSpec ~= "None" then
		allowedSpecs = (BIS_SPEC_MAP[playerClass] and BIS_SPEC_MAP[playerClass][activeSpec]) or { [activeSpec] = true }
	end

	local sections = {}
	for _, phase in ipairs(BIS_PHASES) do
		local phaseCache = bisIndexCache[phase.key]
		local rawEntries = phaseCache and phaseCache[itemID]
		local rows = JimJimGearBuildBiSRows(rawEntries, phase.key, playerClass, onlyClass, onlySpec, allowedSpecs)
		if rows then
			table.insert(sections, { label = phase.label, rows = rows })
		end
	end

	if #sections == 0 then return end

	local classColors = (type(CUSTOM_CLASS_COLORS) == "table" and CUSTOM_CLASS_COLORS) or (type(RAID_CLASS_COLORS) == "table" and RAID_CLASS_COLORS) or {}
	tooltip:AddLine(" ")
	for _, section in ipairs(sections) do
		tooltip:AddLine("JimJimGear BiS  •  "..section.label, 1, 0.82, 0)
		for _, row in ipairs(section.rows) do
			local className = (JimJimGearClassList and JimJimGearClassList[row.class]) or row.class
			local leftText = row.spec and (row.spec.." "..className) or (className.." - All specs")
			local rankText = BIS_RANK_LABELS[row.rank] or (tostring(row.rank).."th BiS")
			local cc = classColors[row.class]
			local rc = BIS_RANK_COLORS[row.rank] or BIS_RANK_FALLBACK_COLOR
			tooltip:AddDoubleLine(
				leftText,
				rankText,
				cc and cc.r or 1, cc and cc.g or 1, cc and cc.b or 1,
				rc.r, rc.g, rc.b
			)
		end
	end
end

function JimJimGearTooltipHook(tooltip, tooltipData)
	if (not JimJimGearDB.ScoreInTooltips) and (not JimJimGearDB.BiSInTooltips) and (not JimJimGearDB.DebugInfoInTooltips) then return end
	local tooltipName = tooltip:GetName()
	if (not (
		tooltipName=="GameTooltip"
		or tooltipName=="ShoppingTooltip1"
		or tooltipName=="ShoppingTooltip2"
		or tooltipName=="ItemRefTooltip"
		or tooltipName=="AtlasLootTooltip"
	)) then
		return
	end
	if (not JimJimGearCurrentWeighting) then JimJimGearSetStatWeights() end
	local isAComparisonTooltip = (tooltipName ~= "GameTooltip") and (tooltipName ~= "AtlasLootTooltip")
	local name, link, equipped, guid
	if tooltip.GetPrimaryTooltipData or tooltip.GetTooltipData then
		if not tooltipData then
			tooltipData = tooltip.GetPrimaryTooltipData and tooltip:GetPrimaryTooltipData() or (tooltip.GetTooltipData and tooltip:GetTooltipData())
		end
		if not tooltipData then tooltip:AddDoubleLine("JimJimGear error:", "no tooltip data") return end
		guid = tooltipData.guid or ((not isAComparisonTooltip) and JimJimGearDetectHoveredItemGUID())
		name = tooltipData.lines[1].leftText
		link = tooltipData.hyperlink or (guid and C_Item.GetItemLinkByGUID(guid))
		equipped = guid and JimJimGearGetEquippedSlotFromItemGUID(guid)
	elseif tooltip.GetItem then
		name, link = tooltip:GetItem()
		guid = (not isAComparisonTooltip) and JimJimGearDetectHoveredItemGUID()
		equipped = tooltip.IsEquippedItem and tooltip:IsEquippedItem(tooltip) or (guid and JimJimGearGetEquippedSlotFromItemGUID(guid))
	end
	if not link then
		if not guid then
			tooltip:AddDoubleLine("JimJimGear tooltip error:", "no item link or GUID")
		end
		JimJimGearPrint("JimJimGear: No item link for "..(name or "(no name)").." on "..tooltipName,3)
		return
	end
	local info = JimJimGearReadItemInfo(nil,nil,nil,nil,nil,link,tooltipData)

	if (not isAComparisonTooltip) and (not info.guid) then
		info.guid = guid
	end
	local pawnScaleName
	local pawnScaleLocalizedName
	local pawnScaleColor
	if JimJimGearDB.UsePawn and PawnIsReady and PawnIsReady() then
		pawnScaleName, pawnScaleLocalizedName = JimJimGearGetPawnScaleName()
		pawnScaleColor = PawnGetScaleColor(pawnScaleName)
	end
	local lowestScoringEquippedItemInfo
	local lowestScoringEquippedItemScore
	local lowestScoringEquippedItemSlot
	local equippedSetScore
	local score
	local bestSetScore
	local scoreWithBestSet
	local bestSet
	local scoreColor = HIGHLIGHT_FONT_COLOR
	if JimJimGearDB.ScoreInTooltips and info.shouldShowScoreInTooltip then
		local shouldShowBestSet = ((info.is1hWeaponOrOffHand
		or (info.numValidGearSlots and info.numValidGearSlots > 1))
		and (not isAComparisonTooltip))
		score = JimJimGearDetermineItemScore(info)
		bestSet, bestSetScore = JimJimGearGetBestSetItems(info)
		scoreWithBestSet = score + (bestSetScore or 0)
		lowestScoringEquippedItemInfo, lowestScoringEquippedItemScore, lowestScoringEquippedItemSlot, equippedSetScore = JimJimGearGetTooltipScoreComparisonInfo(info, equipped)
		local isAnyComparisonTooltipVisible = ItemRefTooltip:IsVisible() or ShoppingTooltip1:IsVisible() or ShoppingTooltip2:IsVisible()
		local shouldShowComparisonLine = (not isAComparisonTooltip and (not isAnyComparisonTooltipVisible or JimJimGearDB.AlwaysShowScoreComparisons)) and not equipped
		if (scoreWithBestSet > equippedSetScore) then
			scoreColor = GREEN_FONT_COLOR
		elseif (scoreWithBestSet < equippedSetScore) then
			scoreColor = RED_FONT_COLOR
		end
		-- 3 decimal places max
		score = math.floor(score * 1000) / 1000
		bestSetScore = math.floor(bestSetScore * 1000) / 1000
		scoreWithBestSet = math.floor(scoreWithBestSet * 1000) / 1000
		equippedSetScore = math.floor(equippedSetScore * 1000) / 1000
		local scoreLinePrefix = (((pawnScaleLocalizedName or pawnScaleName) and pawnScaleColor) and "JimJimGear: Pawn \""..pawnScaleColor..(pawnScaleLocalizedName or pawnScaleName)..FONT_COLOR_CODE_CLOSE.."\"" or (JimJimGearDB.PvPMode and "JimJimGear (PvP)" or "JimJimGear"))
		if shouldShowComparisonLine or shouldShowBestSet then
			lowestScoringEquippedItemScore = math.floor(lowestScoringEquippedItemScore * 1000) / 1000
			tooltip:AddDoubleLine(scoreLinePrefix.." score".." (equipped"..(((not JimJimGearIsTwoHandEquipped()) and info.isWeaponOrOffHand and not info.isRangedWeapon) and " pair" or (shouldShowBestSet and " set" or "")).."):",
			equippedSetScore,
			HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b,
			HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b)
		end
		tooltip:AddDoubleLine(scoreLinePrefix.." score"..((shouldShowComparisonLine and not isAComparisonTooltip or shouldShowBestSet) and " (this"..((shouldShowBestSet) and " and best "..(info.numValidGearSlots > 2 and "set" or "pairing") or "")..")" or "")..":",
		(((info.unusable == 1) and (RED_FONT_COLOR_CODE.."(won't equip) "..FONT_COLOR_CODE_CLOSE) or "")..scoreWithBestSet) or "nil",
		HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b,
		scoreColor.r, scoreColor.g, scoreColor.b)
		if (JimJimGearDB.ReasonsInTooltips == true) and info.unusable then
			tooltip:AddDoubleLine("JimJimGear: won't auto-equip",
			info.reason,
			RED_FONT_COLOR.r,RED_FONT_COLOR.g,RED_FONT_COLOR.b,
			RED_FONT_COLOR.r,RED_FONT_COLOR.g,RED_FONT_COLOR.b)
		end
		if shouldShowBestSet then
			local thisScore = math.floor(JimJimGearDetermineItemScore(info) * 1000) / 1000
			tooltip:AddDoubleLine(scoreLinePrefix.." score (this; "..info.link.."):",
			tostring(thisScore or 0),
			HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b,
			scoreColor.r, scoreColor.g, scoreColor.b)
			for i=1,(#bestSet or 0) do
				if bestSet[i] and bestSet[i].info then
					tooltip:AddDoubleLine(scoreLinePrefix.." score (best "..((info.numValidGearSlots or 0) > 2 and "set item "..tostring(i) or "pairing").."; "..(bestSet[i].info.link or bestSet[i].info.name).."):",
					tostring(math.floor((bestSet[i].score or 0) * 1000) / 1000),
					HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b,
					HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b)
				end
			end
		end
	end
	if JimJimGearDB.BiSInTooltips and info.id and (tooltipName == "GameTooltip" or tooltipName == "ItemRefTooltip" or tooltipName == "AtlasLootTooltip") then
		JimJimGearAddBiSToTooltip(tooltip, info.id)
	end
	if (JimJimGearDB.DebugInfoInTooltips == true) then
		tooltip:AddDoubleLine(
			"JimJimGear: item GUID:",
			tostring(info.guid or (info.item and info.item:GetItemGUID()) or "nil"),
			HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b,
			HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b
		)
		tooltip:AddDoubleLine(
			"JimJimGear: item ID:",
			tostring(info.id or "nil"),
			HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b,
			HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b
		)
		tooltip:AddDoubleLine(
			"JimJimGear: item level:",
			tostring(GetDetailedItemLevelInfo(info.link) or "nil"),
			HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b,
			HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b
		)
		tooltip:AddDoubleLine(
			"JimJimGear: InventoryType:",
			tostring(info.invType or "nil"),
			HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b,
			HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b
		)
		if PawnIsReady and PawnIsReady() then
			local pawnScaleName, pawnScaleLocalizedName = JimJimGearGetPawnScaleName()
			tooltip:AddDoubleLine(
				"JimJimGear: Pawn scale name:",
				(pawnScaleName or "nil"),
				HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b,
				HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b
			)
			tooltip:AddDoubleLine(
				"JimJimGear: Pawn scale localized name:",
				(pawnScaleLocalizedName or "nil"),
				HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b,
				HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b
			)
			local pawnItemData = PawnGetItemData(info.link)
			tooltip:AddDoubleLine(
				"JimJimGear: Pawn value:",
				tostring(
					info and (
						info.link and (
							PawnCanItemHaveStats(info.link) and (
								pawnItemData and (
									PawnGetSingleValueFromItem(
										pawnItemData,JimJimGearGetPawnScaleName()
									) or "nil Pawn value"
								) or "nil Pawn item data"
							) or "Pawn says item can't have stats"
						) or "nil AG item link"
					) or "nil AG item info"
				),
				HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b,
				HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b
			)
		end
		tooltip:AddDoubleLine(
			"JimJimGear: info.is1hWeaponOrOffHand:",
			tostring(info.is1hWeaponOrOffHand or "nil"),
			HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b,
			HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b
		)
		tooltip:AddDoubleLine(
			"JimJimGear: info.is2hWeapon:",
			tostring(info.is2hWeapon or "nil"),
			HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b,
			HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b
		)
		tooltip:AddDoubleLine(
			"JimJimGear: item class ID:",
			tostring(info.classID or "nil"),
			HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b,
			HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b
		)
		tooltip:AddDoubleLine(
			"JimJimGear: item subclass ID:",
			tostring(info.subclassID or "nil"),
			HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b,
			HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b
		)
		tooltip:AddDoubleLine(
			"JimJimGear: valid gear slots:",
			table.concat(info.validGearSlots or {}, ", "),
			HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b,
			HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b
		)
		tooltip:AddDoubleLine(
			"JimJimGear: rarity:",
			tostring(info.rarity or "nil"),
			HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b,
			info.rarityColor and info.rarityColor.r or HIGHLIGHT_FONT_COLOR.r,
			info.rarityColor and info.rarityColor.g or HIGHLIGHT_FONT_COLOR.g,
			info.rarityColor and info.rarityColor.b or HIGHLIGHT_FONT_COLOR.b
		)
		local soulbindingTable = {}
		soulbindingTable[1] = info.boe and "BoE" or info.bop and "BoP" or "none"
		if info.boe and info.bop then
			soulbindingTable[2] = "BoP"
		end
		tooltip:AddDoubleLine(
			"JimJimGear: soulbinding:",
			table.concat(soulbindingTable,", "),
			HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b,
			HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b
		)
		tooltip:AddDoubleLine(
			"JimJimGear: lowest-scoring equipped item slot:",
			tostring(lowestScoringEquippedItemSlot or "nil"),
			HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b,
			HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b
		)
		tooltip:AddDoubleLine(
			"JimJimGear: lowest-scoring equipped item:",
			lowestScoringEquippedItemInfo and ((lowestScoringEquippedItemInfo.empty and "nothing") or (lowestScoringEquippedItemInfo.link or lowestScoringEquippedItemInfo.name or "nil")) or "nil",
			HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b,
			HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b
		)
		tooltip:AddDoubleLine(
			"JimJimGear: lowest-scoring equipped item score:",
			lowestScoringEquippedItemScore or "nil",
			HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b,
			HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b
		)
		-- local rollDecision = JimJimGearDecideRoll(info.link)
		-- tooltip:AddDoubleLine(
		-- 	"JimJimGear: would roll:",
		-- 	(rollDecision == 1 and GREEN_FONT_COLOR_CODE.."NEED" or (rollDecision == 2 and RED_FONT_COLOR_CODE.."GREED" or HIGHLIGHT_FONT_COLOR_CODE.."no roll"))..FONT_COLOR_CODE_CLOSE,
		-- 	HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b,
		-- 	HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b
		-- )
	end
	-- JimJimGearPrint("tooltip type:"..tostring(tooltipData))
	-- JimJimGearPrint("name: "..tostring(name).."; link: "..tostring(link).."; guid: "..tostring(guid).."; equipped: "..tostring(JimJimGearSlotNames and JimJimGearSlotNames[equipped] or equipped))
end

--idTip adds its own "ItemID" line to item tooltips unless it's turned off overall or for items in its settings; versions without settings don't define idTipConfig and always add it
function JimJimGearIsIdTipShowingItemIDs()
	local isAddOnLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
	if not isAddOnLoaded("idTip") then return false end
	if type(idTipConfig) ~= "table" then return true end
	return (idTipConfig.enabled ~= false) and (idTipConfig.itemEnabled ~= false)
end

--show item IDs in item tooltips while the JimJimGear options are open, for filling in the grey selling exclusions
function JimJimGearAddItemIDToTooltip(tooltip)
	if (tooltip ~= GameTooltip) or (not optionsMenuParent:IsVisible()) or JimJimGearIsIdTipShowingItemIDs() then return end
	local _, link = tooltip:GetItem()
	if (not link) or (issecretvalue and issecretvalue(link)) then return end
	local itemID = string.match(link, "item:(%d+)")
	if itemID then
		tooltip:AddDoubleLine(L["Item ID"], itemID)
	end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and C_TooltipInfo then
	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, JimJimGearTooltipHook)
	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, JimJimGearAddItemIDToTooltip)
else
	GameTooltip:HookScript("OnTooltipSetItem", JimJimGearTooltipHook)
	GameTooltip:HookScript("OnTooltipSetItem", JimJimGearAddItemIDToTooltip)
	ShoppingTooltip1:HookScript("OnTooltipSetItem", JimJimGearTooltipHook)
	ShoppingTooltip2:HookScript("OnTooltipSetItem", JimJimGearTooltipHook)
	ItemRefTooltip:HookScript("OnTooltipSetItem", JimJimGearTooltipHook)
	if AtlasLootTooltip then
		AtlasLootTooltip:HookScript("OnTooltipSetItem", JimJimGearTooltipHook)
	end
end

function JimJimGearQueueLocalUpdate()
	--check if there's already a local update action in queue
	local localUpdateFound = nil
	for i, curAction in ipairs(JimJimGearActionQueue) do
		if curAction.t and (curAction.action == "localupdate") then
			localUpdateFound = 1
		end
	end
	if (not localUpdateFound) then
		--no local update found, so create a new one and set it to run immediately
		table.insert(JimJimGearActionQueue, { action = "localupdate", t = 0.0 })
	end
end

function JimJimGearQueueScan()
	--check if there's already a scan action in queue
	local scanFound = nil
	for i, curAction in ipairs(JimJimGearActionQueue) do
		if curAction.t and (curAction.action == "scan") then
			--push the time ahead until all the items have arrived
			curAction.t = GetTime() + 1.0
			scanFound = 1
		end
	end
	if (not scanFound) then
		--no scan found, so create a new one
		table.insert(JimJimGearActionQueue, { action = "scan", t = GetTime() + 0.5 })
	end
end

function JimJimGearMain()
	if (GetTime() - tUpdate > 0.05) then
		tUpdate = GetTime()
		--future actions
		local queuedActionCount = #JimJimGearActionQueue
		for i = 1, queuedActionCount do
			local curAction = JimJimGearActionQueue[i]

			-- if there's any item data missing, don't do anything that matters and instead try updating again
			if curAction.t and curAction.action == "localupdate" then
				if GetTime() > curAction.t then
					JimJimGearSomeItemDataIsMissing = nil
					curAction.t = nil
					queueQueueRebuild = 1
					JimJimGearUpdateBestItems() -- this will set JimJimGearSomeItemDataIsMissing again if necessary
				end
			end
			if (not JimJimGearSomeItemDataIsMissing) then
				if curAction.t and curAction.action == "roll" then
					if GetTime() > curAction.t then
						if curAction.rollType == 1 then
							JimJimGearPrint("JimJimGear: "..(((JimJimGearDB.AutoLootRoll == true) and (JimJimGearDB.NeverAutoNeed ~= true)) and "Rolling " or "If automatically rolling "..((JimJimGearDB.NeverAutoNeed ~= true) and "" or (GREEN_FONT_COLOR_CODE.."NEED"..FONT_COLOR_CODE_CLOSE.." ")).."on loot was enabled, would roll ")..GREEN_FONT_COLOR_CODE.."NEED"..FONT_COLOR_CODE_CLOSE.." on "..curAction.info.link..".", 1)
						elseif curAction.rollType == 2 then
							JimJimGearPrint("JimJimGear: "..((JimJimGearDB.AutoLootRoll == true) and "Rolling " or "If automatically rolling on loot was enabled, would roll ")..RED_FONT_COLOR_CODE.."GREED"..FONT_COLOR_CODE_CLOSE.." on "..curAction.info.link..".", 1)
						end
						local rarity = curAction.info.rarity
						if ((JimJimGearDB.NeverAutoNeed ~= true) or (curAction.rollType ~= 1)) and
						((((rarity < 3) or (rarity == 3 and not (curAction.info.boe))) and (JimJimGearDB.AutoLootRoll == true)) or
						((rarity == 3) and curAction.info.boe and (JimJimGearDB.AutoRollOnBoEBlues == true)) or
						((rarity == 4) and (JimJimGearDB.AutoRollOnEpics == true))) then
							RollOnLoot(curAction.rollID, curAction.rollType)
						end
						curAction.t = nil
						queueQueueRebuild = 1
					end
				elseif curAction.t and (curAction.action == "equip" and not UnitAffectingCombat("player") and not UnitIsDeadOrGhost("player")) then
					if (GetTime() > curAction.t) then
						if (curAction.replaceSlot == INVSLOT_MAINHAND or curAction.replaceSlot == INVSLOT_OFFHAND) and JimJimGearIsMainHandAFishingPole() then
							curAction.t = nil
							queueQueueRebuild = 1
						elseif ((JimJimGearDB.Enabled ~= nil) and (JimJimGearDB.Enabled == true)) then
							if (not curAction.messageAlready) then
								JimJimGearPrint("JimJimGear: Equipping "..(curAction.info.link or curAction.info.name)..".", 2)
								curAction.messageAlready = 1
							end
							if (curAction.removeMainHandFirst) then
								if (JimJimGearGetAllBagsNumFreeSlots() > 0) then
									JimJimGearPrint("JimJimGear: Removing the two-hander to equip the off-hand", 1)
									PickupInventoryItem(INVSLOT_MAINHAND)
									JimJimGearPutItemInEmptyBagSlot()
									curAction.removeMainHandFirst = nil
									curAction.waitingOnEmptyMainHand = 1
								else
									JimJimGearPrint("JimJimGear: Cannot equip the off-hand because bags are too full to remove the two-hander", 0)
									curAction.t = nil
									queueQueueRebuild = 1
								end
							elseif (curAction.waitingOnEmptyMainHand and not JimJimGearEquippedItems[INVSLOT_MAINHAND].info.empty) then
								JimJimGearUpdateEquippedItem(INVSLOT_MAINHAND)
							elseif (curAction.waitingOnEmptyMainHand and JimJimGearEquippedItems[INVSLOT_MAINHAND].info.empty) then
								JimJimGearPrint("JimJimGear: Main hand detected to be clear.  Equipping now.", 1)
								curAction.waitingOnEmptyMainHand = nil
							elseif (curAction.ensuringEquipped) then
								-- JimJimGearPrint("checking whether equipped: "..curAction.info.link,3)
								if (GetInventoryItemID("player", curAction.replaceSlot) == curAction.info.id) then
									curAction.ensuringEquipped = nil
									if (not JimJimGearActionQueue[i+1]) or (not JimJimGearActionQueue[i+1].ensuringEquipped) then
										JimJimGearUpdateEquippedItems()
									end
									curAction.t = nil
									queueQueueRebuild = 1
								end
							else
								if ((not curAction.container) or (not curAction.slot))
								and curAction.info and curAction.info.itemLocation or (curAction.info.item and curAction.info.item.GetItemLocation and curAction.info.item:HasItemLocation()) then
									local itemLocation = curAction.info.itemLocation or curAction.info.item:GetItemLocation()
									curAction.container, curAction.slot = itemLocation:GetBagAndSlot()
								end
								if (not curAction.container) or (not curAction.slot) then
									JimJimGearBrokenAction = curAction
									JimJimGearPrint("Error: The current equip action has either no container or no slot! This should never happen, so it must be a bug. It's now been saved to global variable JimJimGearBrokenAction, so try \"/dump JimJimGearBrokenAction\" and send the output to the JimJimGear author.",0)
									curAction.t = nil
									queueQueueRebuild = 1
								--everything below needs the container and slot, so it only runs when both are known
								-- prevent equip error when bag is replacing the bag it's inside
								elseif curAction.replaceSlot >= JimJimGearFirstEquippableBagSlot
								and curAction.container == (curAction.replaceSlot - JimJimGearFirstEquippableBagSlot + 1) then
									if not curAction.movedOutOfBag then
										local destBag, destSlot
										for b = 0, NUM_BAG_SLOTS do
											if b ~= curAction.container then
												local freeSlots, bagType = GetContainerNumFreeSlots(b)
												if bagType == 0 and freeSlots > 0 then
													local slotMax = GetContainerNumSlots(b)
													for s = 1, slotMax do
														if not JimJimGearGetContainerItemInfo(b, s) then
															destBag = b
															destSlot = s
															break
														end
													end
													if destBag then break end
												end
											end
										end
										if destBag then
											PickupContainerItem(curAction.container, curAction.slot)
											PickupContainerItem(destBag, destSlot)
											curAction.container = destBag
											curAction.slot = destSlot
											curAction.movedOutOfBag = true
										else
											JimJimGearPrint("JimJimGear: Cannot equip bag because there is no empty slot in another bag to move it to.", 0)
											curAction.t = nil
											queueQueueRebuild = 1
										end
									else
										PickupContainerItem(curAction.container, curAction.slot)
										EquipCursorItem(curAction.replaceSlot)
										curAction.ensuringEquipped = 1
										curAction.movedOutOfBag = nil
									end
								else
									PickupContainerItem(curAction.container, curAction.slot)
									EquipCursorItem(curAction.replaceSlot)
									curAction.ensuringEquipped = 1
								end
							end
						else
							curAction.t = nil
							queueQueueRebuild = 1
						end
					end
				elseif curAction.t and (curAction.action == "scan") then
					if (GetTime() > curAction.t) then
						JimJimGearConsiderAllItems()
						if not JimJimGearSomeItemDataIsMissing then
							curAction.t = nil
							queueQueueRebuild = 1
						end
					end
				elseif curAction.t and (curAction.action == "sellgreys") then
					if (GetTime() > curAction.t) then
						curAction.t = nil
						queueQueueRebuild = 1
						if greySelling then JimJimGearSellGreysTick() end
					end
				end
			end
		end
		if queueQueueRebuild then
			local rebuiltQueue = {}
			for _, curAction in ipairs(JimJimGearActionQueue) do
				if curAction.t then table.insert(rebuiltQueue, curAction) end
			end
			JimJimGearActionQueue = rebuiltQueue
			queueQueueRebuild = nil
		end
	end
end
