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
-- Popup dialogs and windows for Atlas addon
-- ----------------------------------------------------------------------------
-- This file is an AceAddon module ("StaticPopup") that owns every popup Atlas
-- shows. Other files must call the module API instead of StaticPopup_Show():
--
--   local Popup = addon:GetModule("StaticPopup")
--   Popup:ShowMissingModules(list)
--   Popup:ShowNoMapPack()
--   Popup:ShowOutdatedModules(list)
--   Popup:ShowMapPackGuide()
--   Popup:CreateWindow(name, options) -- shared AceGUI window factory
--
-- Short confirmations still use Blizzard StaticPopupDialogs, because Ace3 has
-- no public dialog widget. Long text windows use AceGUI-3.0 containers.
-- Dialog tables are built from locale strings when first needed, so callers
-- that run before OnInitialize (for example Core/UI.lua) still work.

local _G = getfenv(0)

local _, private = ...
---@cast private AtlasNamespace
local LibStub = _G.LibStub
local addon = LibStub("AceAddon-3.0"):GetAddon(private.addon_name)
local L = LibStub("AceLocale-3.0"):GetLocale(private.addon_name)
local AceGUI = LibStub("AceGUI-3.0")

local C_Timer = _G.C_Timer
local InCombatLockdown = _G.InCombatLockdown
local ShowUIPanel = _G.ShowUIPanel
local StaticPopup_Show = _G.StaticPopup_Show
local StaticPopupDialogs = _G.StaticPopupDialogs
local UISpecialFrames = _G.UISpecialFrames
local CLOSE = _G.CLOSE
local OKAY = _G.OKAY
local print = _G.print
local pairs, ipairs, type, tinsert, tconcat = pairs, ipairs, type, table.insert, table.concat

---@class AtlasPopupModule: AceModule
local Popup = addon:NewModule("StaticPopup")

local MAP_PACK_GUIDE_URL = "https://github.com/arithmandar/Atlas/wiki/Atlas-Map-Packs-and-Plugins"
local LIST_COLOR = "|cff6666ff"

-- ----------------------------------------------------------------------------
-- Helpers
-- ----------------------------------------------------------------------------
local function addonList_Show()
	C_Timer.After(0, function()
		if InCombatLockdown() then
			print(L["Cannot open the AddOns window during combat."])
			return
		end

		local AddonList = _G.AddonList
		if not AddonList then
			print(L["AddonList frame is not available."])
			return
		end

		ShowUIPanel(AddonList)
	end)
end

---@param list string[]
---@return string
local function formatList(list)
	if type(list) ~= "table" or #list == 0 then
		return ""
	end
	return "\n"..LIST_COLOR..tconcat(list, "\n").."|r\n"
end

-- ----------------------------------------------------------------------------
-- Blizzard StaticPopup dialogs (short messages with up to three buttons)
-- ----------------------------------------------------------------------------
local dialogs = {
	ATLAS_MISSING_MODULE = function()
		return {
			text = "%s",
			button1 = L["ATLAS_OPEN_ADDON_LIST"], -- OnAccept
			button2 = CLOSE, -- OnCancel
			OnAccept = function()
				addonList_Show()
			end,
			preferredWidth = 500,
			timeout = 0,
			whileDead = false,
			hideOnEscape = true,
			preferredIndex = 3,
		}
	end,
	ATLAS_NO_MODULE_OR_PLUGIN_NEW = function()
		return {
			text = "%s",
			button1 = L["ATLAS_OPEN_ADDON_LIST"], -- OnAccept
			button2 = CLOSE, -- OnCancel
			button3 = L["ATLAS_MAP_PACK_GUIDE"], -- OnAlt
			OnAccept = function()
				addonList_Show()
			end,
			OnAlt = function(_, _, reason)
				if reason == "clicked" then
					Popup:ShowMapPackGuide()
				end
			end,
			preferredWidth = 500,
			timeout = 0,
			whileDead = false,
			hideOnEscape = true,
			preferredIndex = 3,
		}
	end,
	ATLAS_OLD_MODULES = function()
		return {
			text = "%s",
			button1 = OKAY,
			preferredWidth = 550,
			timeout = 0,
			whileDead = false,
			hideOnEscape = true,
			preferredIndex = 3,
		}
	end,
}

---@param name string
local function registerDialog(name)
	if not StaticPopupDialogs[name] then
		StaticPopupDialogs[name] = dialogs[name]()
	end
end

-- Shows one of the Atlas StaticPopup dialogs defined above.
---@param name string
---@param text string
---@return Frame?
function Popup:ShowDialog(name, text)
	if not dialogs[name] then
		return nil
	end
	registerDialog(name)
	return StaticPopup_Show(name, text)
end

---@param list string[]
function Popup:ShowMissingModules(list)
	return self:ShowDialog("ATLAS_MISSING_MODULE", L["ATLAS_MISSING_MODULE"]..formatList(list))
end

function Popup:ShowNoMapPack()
	return self:ShowDialog("ATLAS_NO_MODULE_OR_PLUGIN_NEW", L["ATLAS_NO_MODULE_OR_PLUGIN_NEW"])
end

---@param list string[] entries already formatted as "Name, version"
function Popup:ShowOutdatedModules(list)
	local text = L["ATLAS_DEP_MSG1"].."\n"..L["ATLAS_DEP_MSG3"].."\n"..formatList(list).."\n"..L["ATLAS_DEP_MSG4"]
	return self:ShowDialog("ATLAS_OLD_MODULES", text)
end

-- ----------------------------------------------------------------------------
-- AceGUI windows (long text, scroll area, extra controls)
-- ----------------------------------------------------------------------------
-- Windows are created once and then reused. They are not released back to the
-- AceGUI pool because each one owns a global frame name for Escape-to-close.
local windows = {}

---@class AtlasPopupWindowOptions
---@field title string
---@field width number?
---@field height number?
---@field statusText string?
---@field onClose fun(widget: table)?

-- Creates or returns a reusable AceGUI "Frame" window.
-- Callers add widgets with window:AddChild() after window:ReleaseChildren().
---@param name string global frame name, used for UISpecialFrames
---@param options AtlasPopupWindowOptions
---@return table widget AceGUI Frame widget
function Popup:CreateWindow(name, options)
	local window = windows[name]
	if not window then
		window = AceGUI:Create("Frame")
		window:EnableResize(false)
		window:SetLayout("Flow")

		_G[name] = window.frame
		tinsert(UISpecialFrames, name)
		windows[name] = window
	end

	window:SetTitle(options.title or "")
	window:SetStatusText(options.statusText or "")
	window:SetWidth(options.width or 580)
	window:SetHeight(options.height or 480)
	window:SetCallback("OnClose", function(widget)
		if options.onClose then
			options.onClose(widget)
		end
	end)
	window:ReleaseChildren()

	return window
end

---@class AtlasPopupTextBlock
---@field text string?
---@field font table? font object, defaults to GameFontHighlight
---@field spacer boolean? adds an empty gap instead of text

-- Adds a fixed-height scroll area with one full-width label per block.
-- Separate labels keep each paragraph measured on its own, so a long block
-- cannot push the following ones out of view.
---@param parent table AceGUI container
---@param blocks AtlasPopupTextBlock[]
---@param height number
---@return table scroll AceGUI ScrollFrame widget
function Popup:AddScrollBlocks(parent, blocks, height)
	local holder = AceGUI:Create("SimpleGroup")
	holder:SetFullWidth(true)
	holder:SetHeight(height)
	holder:SetLayout("Fill")
	parent:AddChild(holder)

	local scroll = AceGUI:Create("ScrollFrame")
	scroll:SetLayout("List")
	holder:AddChild(scroll)

	for _, block in ipairs(blocks) do
		local label = AceGUI:Create("Label")
		label:SetFullWidth(true)
		if block.spacer then
			label:SetText(" ")
		else
			label:SetFontObject(block.font or _G.GameFontHighlight)
			label:SetText(block.text or "")
		end
		scroll:AddChild(label)
	end

	return scroll
end

-- Adds a fixed-height scroll area with a single full-width label.
---@param parent table AceGUI container
---@param text string
---@param height number
---@return table scroll AceGUI ScrollFrame widget
function Popup:AddScrollText(parent, text, height)
	return self:AddScrollBlocks(parent, { { text = text } }, height)
end

-- Shows a window and lays it out again on the next frame, once the frame has
-- its final size, so wrapped labels get their correct height.
---@param window table AceGUI Frame widget
function Popup:PresentWindow(window)
	window:Show()
	C_Timer.After(0, function()
		if window.frame:IsShown() then
			window:DoLayout()
		end
	end)
end

-- Adds a read-only, selectable URL box so users can copy the address.
---@param parent table AceGUI container
---@param label string
---@param url string
---@return table editBox AceGUI EditBox widget
function Popup:AddCopyBox(parent, label, url)
	local box = AceGUI:Create("EditBox")
	box:SetFullWidth(true)
	box:SetLabel(label)
	box:SetText(url)
	box:SetMaxLetters(0)
	if box.SetReadOnly then
		box:SetReadOnly(true)
	else
		-- Older AceGUI EditBox: restore the address after any edit
		box:DisableButton(true)
		box:SetCallback("OnTextChanged", function(widget)
			widget:SetText(url)
		end)
	end
	parent:AddChild(box)
	return box
end

-- Map pack installation guide
function Popup:ShowMapPackGuide()
	local window = self:CreateWindow("AtlasMapPackGuideFrame", {
		title = L["ATLAS_MAP_PACK_GUIDE"],
		width = 580,
		height = 500,
		statusText = L["ATLAS_MAP_PACK_GUIDE_COPY_HINT"],
	})

	self:AddScrollText(window, L["ATLAS_MAP_PACK_GUIDE_TEXT"], 330)
	self:AddCopyBox(window, L["ATLAS_MAP_PACK_GUIDE_URL_LABEL"], MAP_PACK_GUIDE_URL)

	self:PresentWindow(window)
end

-- ----------------------------------------------------------------------------
-- Backward-compatible globals
-- ----------------------------------------------------------------------------
-- Third-party plugins may still call StaticPopup_Show("ATLAS_MISSING_MODULE", ...)
-- directly. Register the legacy names eagerly once the UI has loaded.
function Popup:OnInitialize()
	for name in pairs(dialogs) do
		registerDialog(name)
	end
end
