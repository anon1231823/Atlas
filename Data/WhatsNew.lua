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
-- What's New notices
-- ----------------------------------------------------------------------------
-- This file only describes WHEN and WHERE a notice applies. The text itself
-- lives in Locale/Atlas-<locale>.lua under the keys listed in `items`.
--
-- Notice fields:
--   id        (string)  Unique and permanent. Saved in AtlasDB when the user
--                       chooses "Don't show again". Never reuse or rename it.
--   version   (string)  Atlas version shown as the section header.
--   clients   (table?)  Optional filter for the whole notice.
--   minBuild  (number?) Optional lowest client interface number, inclusive
--                       (4th return value of GetBuildInfo(), e.g. 120107).
--   maxBuild  (number?) Optional highest client interface number, inclusive.
--   items     (table)   One entry per feature line:
--                         key      locale key of the line text
--                         clients  optional filter for this line only
--                         minBuild / maxBuild  optional build range
--
-- A notice is shown only when it passes its own filter and at least one of
-- its items passes too. Items that do not match the running client are left
-- out, so one notice can carry lines for several game clients.
--
-- Client tokens (see private.Client in Data/Constants.lua):
--   "retail", "classicEra", "tbc", "cataclysm", "mists", "forever",
--   "progressionClassic" (cataclysm or mists), "anyClassic" (every Classic)
--
-- List the newest notice first.

local _, private = ...
---@cast private AtlasNamespace

---@type AtlasWhatsNewNotice[]
private.WhatsNewNotices = {
	{
		id = "1.56.00",
		version = "1.56.00",
		items = {
			{ key = "WHATSNEW_1_56_00_RELEASE_NOTES" },
			{ key = "WHATSNEW_1_56_00_MAP_PACK_GUIDE" },
			{ key = "WHATSNEW_1_56_00_CLASSIC_CLOSE_BUTTON", clients = { "anyClassic" } },
		},
	},
}
