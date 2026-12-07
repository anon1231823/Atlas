-- Run from the addon directory with: lua tests\WhatsNew.lua
getfenv = getfenv or function() return _G end

local separator = package.config:sub(1, 1)
local function path(...)
	return table.concat({ ... }, separator)
end

-- ---------------------------------------------------------------------------
-- Minimal WoW / Ace3 stubs
-- ---------------------------------------------------------------------------
local build = 120107
GetBuildInfo = function() return "12.1.7", "60000", "Dec 1 2026", build end
local inCombat = false
InCombatLockdown = function() return inCombat end
local timers = {}
-- Zero-delay timers (relayout after Show) run at once; others are queued
C_Timer = { After = function(delay, fn) if delay == 0 then fn() else timers[#timers + 1] = fn end end }
UISpecialFrames = {}
StaticPopupDialogs = {}
StaticPopup_Show = function(name, text) return { name = name, text = text } end
ShowUIPanel = function() end
CLOSE, OKAY = "Close", "Okay"
GameFontHighlight, GameFontDisableSmall, GameFontNormalLarge = {}, {}, {}
ATLAS_VERSION = "1.56.00"

local L = setmetatable({}, { __index = function(_, k) return k end })
L["TITLE_2"] = "Second update"
L["WHATSNEW_STATUS"] = "Atlas version: %s"
L["ALL"] = "All clients line"
L["RETAIL"] = "Retail line"
L["CLASSIC"] = "Classic line"
L["NEW_BUILD"] = "New build line"
L["OLD"] = "Old notice line"

-- Fake AceGUI: every widget records its children and callbacks.
local created = {}
local function newWidget(kind)
	local w = { type = kind, children = {}, callbacks = {}, shown = false }
	w.frame = { IsShown = function() return w.shown end }
	function w:AddChild(c) self.children[#self.children + 1] = c end
	function w:ReleaseChildren() self.children = {} end
	function w:SetCallback(name, fn) self.callbacks[name] = fn end
	function w:Show() self.shown = true end
	function w:Hide()
		self.shown = false
		if self.callbacks.OnClose then self.callbacks.OnClose(self) end
	end
	function w:Click()
		self.callbacks.OnClick(self)
	end
	setmetatable(w, { __index = function(t, k)
		-- Any other setter is a no-op; remember text for assertions
		return function(self, v) if k == "SetText" then rawset(t, "text", v) end end
	end })
	created[#created + 1] = w
	return w
end
local AceGUI = { Create = function(_, kind) return newWidget(kind) end }

local addon = { modules = {}, db = { global = { whatsNew = { enabled = true, initialized = false, snoozed = false, seen = {} } } } }
function addon:NewModule(name)
	local m = { events = {} }
	function m:RegisterEvent(e) self.events[e] = true end
	function m:UnregisterEvent(e) self.events[e] = nil end
	self.modules[name] = m
	return m
end
function addon:GetModule(name) return self.modules[name] end

LibStub = function(name)
	if name == "AceAddon-3.0" then return { GetAddon = function() return addon end } end
	if name == "AceLocale-3.0" then return { GetLocale = function() return L end } end
	if name == "AceGUI-3.0" then return AceGUI end
	error("unexpected library "..name)
end

local private = {
	addon_name = "Atlas",
	Client = { isRetail = true, isAnyClassic = false },
	WhatsNewNotices = {
		{ id = "2", title = "TITLE_2", items = {
			{ key = "ALL" },
			{ key = "RETAIL", clients = { "retail" } },
			{ key = "CLASSIC", clients = { "anyClassic" } },
			{ key = "NEW_BUILD", minBuild = 120200 },
			{ key = "MISSING_TRANSLATION" },
		} },
		{ id = "1", clients = { "classicEra" }, items = { { key = "OLD" } } },
	},
}

assert(loadfile(path("Modules", "StaticPopup.lua")))("Atlas", private)
assert(loadfile(path("Modules", "WhatsNew.lua")))("Atlas", private)
local Popup = addon:GetModule("StaticPopup")
local WhatsNew = addon:GetModule("WhatsNew")

-- ---------------------------------------------------------------------------
-- Client filters
-- ---------------------------------------------------------------------------
local retail = { isRetail = true }
local era = { isClassicEra = true, isAnyClassic = true }
assert(WhatsNew:IsClientMatch({}, retail, build))
assert(WhatsNew:IsClientMatch({ clients = { "retail" } }, retail, build))
assert(not WhatsNew:IsClientMatch({ clients = { "retail" } }, era, build))
assert(WhatsNew:IsClientMatch({ clients = { "anyClassic" } }, era, build))
assert(not WhatsNew:IsClientMatch({ clients = { "unknownToken" } }, retail, build))
assert(not WhatsNew:IsClientMatch({ minBuild = 120200 }, retail, 120107))
assert(WhatsNew:IsClientMatch({ minBuild = 120107, maxBuild = 120107 }, retail, 120107))
assert(not WhatsNew:IsClientMatch({ maxBuild = 11509 }, retail, 120107))

-- Retail: only notice 2 applies, with the all-client and retail lines
local entries = WhatsNew:CollectNotices(private.WhatsNewNotices, retail, build)
assert(#entries == 1 and entries[1].notice.id == "2")
assert(#entries[1].lines == 2, "missing translations and other-client lines are skipped")
assert(entries[1].lines[1] == "All clients line" and entries[1].lines[2] == "Retail line")

-- Classic Era: both notices, classic line instead of retail line
entries = WhatsNew:CollectNotices(private.WhatsNewNotices, era, 11509)
assert(#entries == 2)
assert(entries[1].lines[2] == "Classic line")
assert(entries[2].lines[1] == "Old notice line")

-- Seen notices are skipped
entries = WhatsNew:CollectNotices(private.WhatsNewNotices, era, 11509, { ["2"] = true })
assert(#entries == 1 and entries[1].notice.id == "1")

local text = WhatsNew:FormatEntries(WhatsNew:CollectNotices(private.WhatsNewNotices, retail, build))
assert(text == "|cffffd200Second update|r\n- All clients line\n- Retail line", text)
assert(WhatsNew.missingKeys.MISSING_TRANSLATION == "2", "missing keys are reported")

-- Notice without a title: no header, lines only; spacer between notices
text = WhatsNew:FormatEntries(WhatsNew:CollectNotices(private.WhatsNewNotices, era, 11509))
assert(text == "|cffffd200Second update|r\n- All clients line\n- Classic line\n\n- Old notice line", text)

-- ---------------------------------------------------------------------------
-- Fresh install marks shipped notices as seen
-- ---------------------------------------------------------------------------
addon.isFreshInstall = true
WhatsNew:OnInitialize()
local state = addon.db.global.whatsNew
assert(state.initialized and state.seen["1"] and state.seen["2"])
assert(#WhatsNew:GetPending() == 0)

-- Upgrading user: nothing seen yet
state.initialized, state.seen = false, {}
addon.isFreshInstall = false
WhatsNew:OnInitialize()
assert(state.initialized and next(state.seen) == nil)
assert(#WhatsNew:GetPending() == 1)

-- ---------------------------------------------------------------------------
-- Login flow, "Remind me later" and "Don't show again"
-- ---------------------------------------------------------------------------
local function findButton(window, label)
	for _, c in ipairs(window.children) do
		if c.type == "Button" and c.text == label then return c end
	end
end

WhatsNew:OnEnable()
WhatsNew:PLAYER_ENTERING_WORLD("PLAYER_ENTERING_WORLD", true, false)
assert(not WhatsNew.events.PLAYER_ENTERING_WORLD, "unregisters after the first loading screen")
assert(#timers == 1); table.remove(timers)()
local window
for _, w in ipairs(created) do if w.type == "Frame" then window = w end end
assert(window and window.shown)

findButton(window, "WHATSNEW_REMIND_LATER"):Click()
assert(not window.shown and state.snoozed == true and next(state.seen) == nil)

-- /reload while snoozed: nothing is scheduled
WhatsNew:OnEnable()
WhatsNew:PLAYER_ENTERING_WORLD("PLAYER_ENTERING_WORLD", false, true)
assert(#timers == 0 and state.snoozed == true)

-- Next real login: shown again, then dismissed for good
WhatsNew:OnEnable()
WhatsNew:PLAYER_ENTERING_WORLD("PLAYER_ENTERING_WORLD", true, false)
assert(state.snoozed == false and #timers == 1); table.remove(timers)()
assert(window.shown)
findButton(window, "WHATSNEW_DONT_SHOW_AGAIN"):Click()
assert(state.seen["2"] and state.snoozed == false)
assert(#WhatsNew:GetPending() == 0)

-- Closing with the window's own Close button counts as "Remind me later"
state.seen = {}
assert(WhatsNew:ShowPending())
window:Hide()
assert(state.snoozed == true)

-- History view has no choice buttons and never changes state
state.snoozed = false
WhatsNew:ShowHistory()
assert(not findButton(window, "WHATSNEW_DONT_SHOW_AGAIN"))
window:Hide()
assert(state.snoozed == false)

-- Disabled in options: nothing is scheduled
state.enabled = false
WhatsNew:OnEnable()
WhatsNew:PLAYER_ENTERING_WORLD("PLAYER_ENTERING_WORLD", true, false)
assert(#timers == 0)
state.enabled = true

-- Combat: wait until combat ends
inCombat = true
WhatsNew:TryShowPending()
assert(WhatsNew.events.PLAYER_REGEN_ENABLED)
inCombat = false
WhatsNew:PLAYER_REGEN_ENABLED()
assert(not WhatsNew.events.PLAYER_REGEN_ENABLED)

-- ---------------------------------------------------------------------------
-- Popup module
-- ---------------------------------------------------------------------------
Popup:OnInitialize()
assert(StaticPopupDialogs.ATLAS_MISSING_MODULE and StaticPopupDialogs.ATLAS_NO_MODULE_OR_PLUGIN_NEW and StaticPopupDialogs.ATLAS_OLD_MODULES)
local shown = Popup:ShowMissingModules({ "Atlas_Cataclysm", "Atlas_Legion" })
assert(shown.name == "ATLAS_MISSING_MODULE")
assert(shown.text:find("Atlas_Cataclysm\nAtlas_Legion", 1, true))
shown = Popup:ShowOutdatedModules({ "AtlasQuest, 4.00" })
assert(shown.name == "ATLAS_OLD_MODULES" and shown.text:find("AtlasQuest, 4.00", 1, true))
assert(Popup:ShowDialog("UNKNOWN", "x") == nil)
Popup:ShowMapPackGuide()
assert(_G.AtlasMapPackGuideFrame and #UISpecialFrames == 2)

-- ---------------------------------------------------------------------------
-- Real data: every key in Data/WhatsNew.lua exists in Locale/Atlas-enUS.lua
-- ---------------------------------------------------------------------------
local real = {}
assert(loadfile(path("Data", "WhatsNew.lua")))("Atlas", real)
local enUS = assert(io.open(path("Locale", "Atlas-enUS.lua"), "rb")):read("*a")
local ids = {}
for _, notice in ipairs(real.WhatsNewNotices) do
	assert(type(notice.id) == "string" and notice.id ~= "", "notice needs an id")
	assert(not ids[notice.id], "duplicate notice id "..notice.id)
	ids[notice.id] = true
	assert(notice.version == nil, "use `title` instead of `version` in notice "..notice.id)
	local keys = { notice.title }
	for _, item in ipairs(notice.items) do
		keys[#keys + 1] = item.key
		for _, token in ipairs(item.clients or {}) do
			assert(WhatsNew.CLIENT_TOKENS[token], "unknown client token "..token.." in "..notice.id)
		end
	end
	for _, token in ipairs(notice.clients or {}) do
		assert(WhatsNew.CLIENT_TOKENS[token], "unknown client token "..token.." in "..notice.id)
	end
	for _, key in ipairs(keys) do
		assert(enUS:find('\n%s*L%["'..key:gsub("%p", "%%%0")..'"%]%s*='), "Locale/Atlas-enUS.lua has no "..key.." (notice "..notice.id..")")
	end
end

print("What's New tests passed")
