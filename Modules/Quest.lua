--[[

	Atlas, a World of Warcraft instance map browser
	Copyright 2005 ~ 2010 - Dan Gilbert <dan.b.gilbert at gmail dot com>
	Copyright 2010 - Lothaer <lothayer at gmail dot com>, Atlas Team
	Copyright 2011 ~ 2026 - Arith Hsu, Atlas Team

	This file is part of Atlas.

	Atlas is free software; you can redistribute it and/or modify
	it under the terms of the GNU General Public License as published by
	the Free Software Foundation; either version 2 of the License, or
	(at your option) any later version.

	Atlas is distributed in the hope that it will be useful,
	but WITHOUT ANY WARRANTY; without even the implied warranty of
	MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
	GNU General Public License for more details.

	You should have received a copy of the GNU General Public License
	along with Atlas; if not, write to the Free Software
	Foundation, Inc., 51 Franklin St, Fifth Floor, Boston, MA  02110-1301  USA

--]]

-- ----------------------------------------------------------------------------
-- Quest handling functions for Atlas addon
-- ----------------------------------------------------------------------------

local _G = getfenv(0)
local _, private = ...
---@cast private AtlasNamespace
local pairs, ipairs, next, type = _G.pairs, _G.ipairs, _G.next, _G.type
local C_QuestLog = _G.C_QuestLog
local C_Timer = _G.C_Timer
local IsQuestFlaggedCompleted = C_QuestLog.IsQuestFlaggedCompleted
local GetTitleForQuestID = C_QuestLog.GetTitleForQuestID
local GetQuestInfo = C_QuestLog.GetQuestInfo
local GetQuestDifficultyLevel = C_QuestLog.GetQuestDifficultyLevel
local RequestLoadQuestByID = C_QuestLog.RequestLoadQuestByID
local HaveQuestData = _G.HaveQuestData

local LibStub = _G.LibStub
local addon = LibStub("AceAddon-3.0"):GetAddon(private.addon_name)
---@cast addon AtlasAddon

local colors = private.constants.colors

-- Map data files build their quest rows while they load, which is before the
-- quest cache and the player data are ready on a fresh login. The difficulty
-- read at that time is not reliable (it often comes back as 1), so every built
-- row is tracked and rebuilt once the real data is available.
-- trackedQuests[questID][renderedText] = fallbackTitle
---@type table<number, table<string, string>>
local trackedQuests = {}
local playerReady = false
local refreshScheduled = false

---@return number
function addon:GetQuestLevelRange()
	if (ATLAS_USES_MAINLINE_API) then
		return _G.UnitQuestTrivialLevelRange('player')
	else
		return _G.GetQuestGreenRange()
	end
end

-- The quest data, including its difficulty, is only valid once the client
-- has received it from the server and the player is in the world
---@param id number
---@return boolean
local function isQuestDataReady(id)
	if (not playerReady) then
		return false
	end
	if (HaveQuestData and not HaveQuestData(id)) then
		if (RequestLoadQuestByID) then
			RequestLoadQuestByID(id)
		end
		return false
	end
	return true
end

---@param title string?
---@param id number
---@return string?
local function buildQuestTitle(title, id)
	local isCompleted = IsQuestFlaggedCompleted(id)
	local questTitle

	if ATLAS_USES_MAINLINE_API then
		questTitle = GetTitleForQuestID(id) or title
		if (not questTitle) then
			return nil
		end

		local difficulty = GetQuestDifficultyLevel and isQuestDataReady(id) and GetQuestDifficultyLevel(id)
		if (type(difficulty) == "number" and difficulty > 0) then
			if isCompleted then
				questTitle = colors.labels.GREY.."["..difficulty.."] "..questTitle
			else
				local colorTag = addon:FormatColor(addon:GetDungeonDifficultyColor(difficulty)) or ""
				questTitle = colorTag.."["..difficulty.."] "..questTitle
			end
		elseif isCompleted then
			questTitle = colors.labels.GREY..questTitle
		end
	else
		questTitle = GetQuestInfo(id) or title
		if (questTitle and isCompleted) then
			questTitle = colors.labels.GREY..questTitle
		end
	end

	return questTitle
end

---@param title string?
---@param id number?
---@return string?
function addon:GetQuestTitlebyID(title, id)
	if not id then
		return title
	end

	local questTitle = buildQuestTitle(title, id)
	if not questTitle then
		return title
	end

	trackedQuests[id] = trackedQuests[id] or {}
	trackedQuests[id][questTitle] = title or ""

	return questTitle
end

-- Rebuilds the tracked quest rows inside the already built map data.
-- Returns true when at least one row has changed.
---@param questID number?
---@return boolean
function addon:RefreshQuestTitles(questID)
	if (not next(trackedQuests)) then
		return false
	end

	-- Collect only the texts that have really changed, so the map data is
	-- scanned only when needed
	local replacements = {}
	local hasReplacement = false
	for id, rendered in pairs(trackedQuests) do
		if (not questID or id == questID) then
			-- Do not add keys to the table while traversing it
			local changed = {}
			for oldText, fallback in pairs(rendered) do
				local newText = buildQuestTitle(fallback ~= "" and fallback or nil, id)
				if (newText and newText ~= oldText) then
					changed[oldText] = newText
				end
			end
			for oldText, newText in pairs(changed) do
				rendered[newText] = rendered[oldText]
				rendered[oldText] = nil
				replacements[oldText] = newText
				hasReplacement = true
			end
		end
	end
	if (not hasReplacement) then
		return false
	end

	local updated = false
	for _, map in pairs(AtlasMaps) do
		if (type(map) == "table") then
			for _, entry in ipairs(map) do
				if (type(entry) == "table" and type(entry[1]) == "string") then
					for oldText, newText in pairs(replacements) do
						local first, last = entry[1]:find(oldText, 1, true)
						if (first) then
							entry[1] = entry[1]:sub(1, first - 1)..newText..entry[1]:sub(last + 1)
							updated = true
							break
						end
					end
				end
			end
		end
	end

	return updated
end

local function refreshQuestTitlesAndMap(questID)
	if (addon:RefreshQuestTitles(questID) and addon.db) then
		addon:RefreshMap()
	end
end

-- Several quest data results usually arrive together, so refresh once per frame batch
local function scheduleRefresh()
	if (refreshScheduled) then
		return
	end
	if (not C_Timer) then
		refreshQuestTitlesAndMap()
		return
	end
	refreshScheduled = true
	C_Timer.After(0.5, function()
		refreshScheduled = false
		refreshQuestTitlesAndMap()
	end)
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("PLAYER_LEVEL_UP")
eventFrame:RegisterEvent("QUEST_TURNED_IN")
if (RequestLoadQuestByID) then
	eventFrame:RegisterEvent("QUEST_DATA_LOAD_RESULT")
end
eventFrame:SetScript("OnEvent", function(_, event, arg1, arg2)
	if (event == "PLAYER_ENTERING_WORLD") then
		playerReady = true
		scheduleRefresh()
	elseif (event == "QUEST_DATA_LOAD_RESULT") then
		-- arg1: questID, arg2: success
		if (arg2 and trackedQuests[arg1]) then
			scheduleRefresh()
		end
	else
		-- UnitLevel and completion flags are updated right after these events
		scheduleRefresh()
	end
end)
