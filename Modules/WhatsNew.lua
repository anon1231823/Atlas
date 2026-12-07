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
-- What's New notification
-- ----------------------------------------------------------------------------
-- Shows a window with the new features of this Atlas release the first time
-- the user logs in after an update.
--
--   Notice definitions:  Data/WhatsNew.lua   (ids, client filters, locale keys)
--   Notice text:         Locale/Atlas-*.lua  (WHATSNEW_* keys)
--   User state:          AtlasDB.global.whatsNew
--     seen[id] = true    the user chose "Don't show again" for that notice
--     snoozed  = true    the user chose "Remind me later"; skipped on /reload,
--                        shown again on the next real login
--     enabled  = false   the user turned the automatic window off
--     initialized        set after the first run; on a fresh install every
--                        existing notice is marked as seen silently
--
-- SavedVariables live in each client's own WTF folder (_retail_, _classic_,
-- _classic_era_, ...), so the state is already separated per game client.

local _G = getfenv(0)

local _, private = ...
---@cast private AtlasNamespace
local LibStub = _G.LibStub
local addon = LibStub("AceAddon-3.0"):GetAddon(private.addon_name)
---@cast addon AtlasAddon
local L = LibStub("AceLocale-3.0"):GetLocale(private.addon_name)
local AceGUI = LibStub("AceGUI-3.0")

local C_Timer = _G.C_Timer
local InCombatLockdown = _G.InCombatLockdown
local GetBuildInfo = _G.GetBuildInfo
local format, ipairs, pairs, type, select, tonumber, print = string.format, ipairs, pairs, type, select, tonumber, print
local tinsert, tconcat = table.insert, table.concat

local WhatsNew = addon:NewModule("WhatsNew", "AceEvent-3.0")
---@cast WhatsNew AtlasWhatsNewModule

local SHOW_DELAY = 5 -- seconds after login, so other login popups settle first
local HEADER_COLOR = "|cffffd200"
local BULLET = "- "

-- Maps the client tokens used in Data/WhatsNew.lua to private.Client fields.
local CLIENT_TOKENS = {
	retail = "isRetail",
	classicEra = "isClassicEra",
	tbc = "isTBCClassic",
	cataclysm = "isCataclysmClassic",
	mists = "isMistsClassic",
	forever = "isForever",
	progressionClassic = "isProgressionClassic",
	anyClassic = "isAnyClassic",
}
WhatsNew.CLIENT_TOKENS = CLIENT_TOKENS

-- ----------------------------------------------------------------------------
-- Filtering (pure functions, covered by tests/WhatsNew.lua)
-- ----------------------------------------------------------------------------

---@return number build interface number of the running client, e.g. 120107
local function getBuild()
	local build = select(4, GetBuildInfo())
	return tonumber(build) or 0
end

-- Returns true when the filter table matches the running client.
-- A filter without `clients`, `minBuild` and `maxBuild` matches everything.
---@param filter AtlasWhatsNewNotice|AtlasWhatsNewItem
---@param client AtlasClient
---@param build number
---@return boolean
function WhatsNew:IsClientMatch(filter, client, build)
	if filter.minBuild and build < filter.minBuild then
		return false
	end
	if filter.maxBuild and build > filter.maxBuild then
		return false
	end
	if type(filter.clients) ~= "table" then
		return true
	end
	for _, token in ipairs(filter.clients) do
		local field = CLIENT_TOKENS[token]
		if field and client[field] then
			return true
		end
	end
	return false
end

-- Returns a localized string, or nil when the key has no translation at all.
---@param key string
---@return string?
local function localize(key)
	local text = L[key]
	if type(text) == "string" and text ~= "" and text ~= key then
		return text
	end
	return nil
end
WhatsNew.Localize = localize

-- Locale keys referenced by Data/WhatsNew.lua that have no text at all.
-- Filled by CollectNotices; reported in development copies and by the tests.
---@type table<string, string> [key] = notice id
WhatsNew.missingKeys = {}


-- Builds the notices that apply to this client, each with its visible lines.
---@param notices AtlasWhatsNewNotice[]
---@param client AtlasClient
---@param build number
---@param seen table<string, boolean>? when given, notices in this set are skipped
---@return AtlasWhatsNewEntry[]
function WhatsNew:CollectNotices(notices, client, build, seen)
	local result = {}
	local missing = self.missingKeys
	for _, notice in ipairs(notices or {}) do
		if not (seen and seen[notice.id]) and self:IsClientMatch(notice, client, build) then
			local lines = {}
			for _, item in ipairs(notice.items or {}) do
				if self:IsClientMatch(item, client, build) then
					local text = localize(item.key)
					if text then
						tinsert(lines, text)
					else
						missing[item.key or "?"] = notice.id
					end
				end
			end
			if #lines > 0 then
				local title = notice.title and localize(notice.title)
				if notice.title and not title then
					missing[notice.title] = notice.id
				end
				tinsert(result, { notice = notice, title = title, lines = lines })
			end
		end
	end
	return result
end

-- Converts entries into display blocks: a header per notice, then one block
-- per feature line, so every line gets its own label in the window.
---@param entries AtlasWhatsNewEntry[]
---@return AtlasPopupTextBlock[]
function WhatsNew:BuildBlocks(entries)
	local blocks = {}
	for i, entry in ipairs(entries) do
		if i > 1 then
			tinsert(blocks, { spacer = true })
		end
		if entry.title then
			tinsert(blocks, { text = HEADER_COLOR..entry.title.."|r", font = _G.GameFontNormalLarge })
		end
		for _, line in ipairs(entry.lines) do
			tinsert(blocks, { text = BULLET..line })
		end
	end
	return blocks
end

-- Plain-text form of the entries, e.g. for chat output or tests.
---@param entries AtlasWhatsNewEntry[]
---@return string
function WhatsNew:FormatEntries(entries)
	local out = {}
	for _, block in ipairs(self:BuildBlocks(entries)) do
		tinsert(out, block.spacer and "" or block.text)
	end
	return tconcat(out, "\n")
end

-- ----------------------------------------------------------------------------
-- Saved state
-- ----------------------------------------------------------------------------
---@return AtlasWhatsNewState
function WhatsNew:GetState()
	local state = addon.db.global.whatsNew
	state.seen = state.seen or {}
	return state
end

---@param entries { notice: AtlasWhatsNewNotice }[]
function WhatsNew:MarkSeen(entries)
	local state = self:GetState()
	for _, entry in ipairs(entries) do
		state.seen[entry.notice.id] = true
	end
	state.snoozed = false
end

---@return AtlasWhatsNewEntry[]
function WhatsNew:GetPending()
	return self:CollectNotices(private.WhatsNewNotices, private.Client, getBuild(), self:GetState().seen)
end

---@return AtlasWhatsNewEntry[]
function WhatsNew:GetAll()
	return self:CollectNotices(private.WhatsNewNotices, private.Client, getBuild(), nil)
end

-- ----------------------------------------------------------------------------
-- Window
-- ----------------------------------------------------------------------------
---@param entries AtlasWhatsNewEntry[]
---@param pending boolean true for the automatic window, false for history
function WhatsNew:ShowWindow(entries, pending)
	local Popup = addon:GetModule("StaticPopup")
	---@cast Popup AtlasPopupModule
	local choice -- "dismiss" | "later" | nil (closed with Close / Escape)

	local window = Popup:CreateWindow("AtlasWhatsNewFrame", {
		title = L["WHATSNEW_TITLE"],
		width = 520,
		height = 420,
		statusText = format(L["WHATSNEW_STATUS"], _G.ATLAS_VERSION or ""),
		onClose = function()
			if pending and choice ~= "dismiss" then
				-- Closing without a choice counts as "Remind me later"
				self:GetState().snoozed = true
			end
		end,
	})

	local blocks = #entries > 0 and self:BuildBlocks(entries) or { { text = L["WHATSNEW_NOTHING"] } }
	Popup:AddScrollBlocks(window, blocks, pending and 270 or 310)

	if pending then
		local dismiss = AceGUI:Create("Button")
		---@cast dismiss AceGUIButton
		dismiss:SetText(L["WHATSNEW_DONT_SHOW_AGAIN"])
		dismiss:SetRelativeWidth(0.5)
		dismiss:SetCallback("OnClick", function()
			choice = "dismiss"
			self:MarkSeen(entries)
			window:Hide()
		end)
		window:AddChild(dismiss)

		local later = AceGUI:Create("Button")
		---@cast later AceGUIButton
		later:SetText(L["WHATSNEW_REMIND_LATER"])
		later:SetRelativeWidth(0.5)
		later:SetCallback("OnClick", function()
			choice = "later"
			window:Hide()
		end)
		window:AddChild(later)

		local hint = AceGUI:Create("Label")
		---@cast hint AceGUILabel
		hint:SetFullWidth(true)
		hint:SetFontObject(_G.GameFontDisableSmall)
		hint:SetText(L["WHATSNEW_REOPEN_HINT"])
		window:AddChild(hint)
	end

	Popup:PresentWindow(window)

--@do-not-package@
	for key, id in pairs(self.missingKeys) do
		print(format("|cffff6666Atlas What's New:|r notice %q uses locale key %q, which has no text.", id, key))
	end
--@end-do-not-package@
end

-- Opens every notice that applies to this client, including dismissed ones.
function WhatsNew:ShowHistory()
	self:ShowWindow(self:GetAll(), false)
end

-- Opens the pending notices if there are any. Returns true when shown.
---@return boolean
function WhatsNew:ShowPending()
	local entries = self:GetPending()
	if #entries == 0 then
		return false
	end
	self:ShowWindow(entries, true)
	return true
end

-- ----------------------------------------------------------------------------
-- Login flow
-- ----------------------------------------------------------------------------
function WhatsNew:TryShowPending()
	if InCombatLockdown() then
		self:RegisterEvent("PLAYER_REGEN_ENABLED")
		return
	end
	self:ShowPending()
end

function WhatsNew:PLAYER_REGEN_ENABLED()
	self:UnregisterEvent("PLAYER_REGEN_ENABLED")
	self:ShowPending()
end

---@param isInitialLogin boolean?
---@param isReloadingUi boolean?
function WhatsNew:PLAYER_ENTERING_WORLD(_, isInitialLogin, isReloadingUi)
	-- Only the first loading screen of a session matters
	self:UnregisterEvent("PLAYER_ENTERING_WORLD")

	local state = self:GetState()
	if state.enabled == false then
		return
	end

	-- "Remind me later" waits for the next real login, not a /reload
	if state.snoozed then
		if isReloadingUi and not isInitialLogin then
			return
		end
		state.snoozed = false
	end

	C_Timer.After(SHOW_DELAY, function()
		self:TryShowPending()
	end)
end

function WhatsNew:OnInitialize()
	local state = self:GetState()
	if not state.initialized then
		-- A brand-new install has nothing to compare against: treat every
		-- notice shipped with this version as already seen.
		if addon.isFreshInstall then
			for _, notice in ipairs(private.WhatsNewNotices or {}) do
				state.seen[notice.id] = true
			end
		end
		state.initialized = true
	end
end

function WhatsNew:OnEnable()
	self:RegisterEvent("PLAYER_ENTERING_WORLD")
end
