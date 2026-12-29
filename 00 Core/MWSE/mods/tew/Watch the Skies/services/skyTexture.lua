local skyTexture = {}

--------------------------------------------------------------------------------------

local common = require("tew.Watch the Skies.components.common")
local debugLog = common.debugLog
local config = require("tew.Watch the Skies.config")
local WtSdir = "Data Files\\Textures\\tew\\Watch the Skies"
local WtC = tes3.worldController.weatherController
local util = require("tew.Watch the Skies.util")
local variableRain = require("tew.Watch the Skies.services.variableRain")
local persistence = require("tew.Watch the Skies.components.persistence")

local randomiseTimer

--------------------------------------------------------------------------------------

local skyTextures = {}
for i = 1, 10 do
	skyTextures[i] = {}
end

local rainTextures = {
	["light"] = {},
	["medium"] = {},
	["heavy"] = {},
}

local defaultSkyTextures = {}
for i = 1, 10 do
	defaultSkyTextures[i] = ""
end

--------------------------------------------------------------------------------------

function skyTexture.storeDefaults()
	for i, w in ipairs(WtC.weathers) do
		if defaultSkyTextures[i] == "" then
			defaultSkyTextures[i] = w.cloudTexture
		end
	end
	debugLog("Default sky textures stored.")
end

function skyTexture.restoreDefaults()
	skyTexture.storeDefaults()
	for i, w in ipairs(WtC.weathers) do
		if defaultSkyTextures[i] then
			w.cloudTexture = defaultSkyTextures[i]
			debugLog("Restored default texture for weather: " .. w.name .. " - " .. defaultSkyTextures[i])
		end
	end
	util.updateController()
	debugLog("All sky textures restored to defaults.")
end

function skyTexture.addVanillaTextures()
	for index, texturePath in ipairs(defaultSkyTextures) do
		local list = skyTextures[index]
		for i = #list, 1, -1 do
			if list[i] == texturePath then
				table.remove(list, i)
			end
		end
		table.insert(list, texturePath)
		debugLog("Vanilla texture added: " .. texturePath)
	end
end

function skyTexture.removeVanillaTextures()
	for index, texturePath in ipairs(defaultSkyTextures) do
		local list = skyTextures[index]
		for i = #list, 1, -1 do
			if list[i] == texturePath then
				table.remove(list, i)
				debugLog("Vanilla texture removed: " .. texturePath)
			end
		end
	end
end

local function getNonRepeating(currentTexture, textureList)
	if #textureList == 1 then
		return textureList[1]
	end

	local texturePath

	repeat
		local i = math.random(#textureList)
		texturePath = textureList[i]
	until texturePath ~= currentTexture

	return texturePath
end

--------------------------------------------------------------------------------------

local function textureListFor(index, weather)
	if config.variableRain and index == 5 then
		return rainTextures[variableRain.getRainType(weather.maxParticles or 0)]
	end
	return skyTextures[index]
end

-- Rain colours and glare are derived from particle count, so they aren't saved
local function applyRain()
	if not config.variableRain then return end
	local rain = WtC.weathers[5]
	if not rain then return end
	common.rainType = variableRain.getRainType(rain.maxParticles or 0) -- For interop
	variableRain.adjustColours(common.rainType)
end

--------------------------------------------------------------------------------------

-- Push the saved choices into the engine. Never rolls anything.
function skyTexture.apply()
	local saved = persistence.get("skyTexture")
	if not (saved and WtC) then return end

	for i, weather in ipairs(WtC.weathers) do
		local path = saved[weather.name]
		-- The file may have been removed, or vanilla textures turned off
		if path and table.find(textureListFor(i, weather) or {}, path) then
			weather.cloudTexture = path
		else
			weather.cloudTexture = defaultSkyTextures[i]
		end
	end

	applyRain()
	util.updateController()
end

-- Choose new textures, record them in the save, then apply
function skyTexture.randomise(includeCurrent)
	local saved = persistence.get("skyTexture")
	if not saved or not WtC or not WtC.currentWeather or WtC.nextWeather then return end

	local current = WtC.currentWeather
	if util.isBlockedTamrielWeather(current.name) then return end

	for index, weather in ipairs(WtC.weathers) do
		-- TODO: check for off-by-one. weather.index looks 0-based, this loop index is 1-based.
		if includeCurrent or current.index ~= index then
			local list = textureListFor(index, weather) or {}
			if #list > 0 then
				saved[weather.name] = getNonRepeating(weather.cloudTexture, list)
			end
		end
	end

	skyTexture.apply()
end

function skyTexture.onLoaded()
	persistence.sync("skyTexture", skyTexture)
	skyTexture.startTimer()
end

function skyTexture.onCellChanged(e)
	-- No previousCell means this is the load itself: don't overwrite the restore
	if e and e.previousCell then
		skyTexture.randomise()
	end
end

-- Event data must not leak into includeCurrent
function skyTexture.onWeatherChanged()
	skyTexture.randomise()
end

--------------------------------------------------------------------------------------

function skyTexture.init()
	skyTexture.storeDefaults()

	-- Helper: add valid texture files from a directory if it exists
	local function addTexturesFromDir(dirPath, list)
		local attr = lfs.attributes(dirPath, "mode")
		if attr ~= "directory" then
			debugLog("Directory not found or inaccessible: " .. tostring(dirPath))
			return
		end

		for file in lfs.dir(dirPath) do
			if file ~= "." and file ~= ".." then
				local lower = file:lower()
				if lower:endswith(".dds") or lower:endswith(".tga") then
					local fullPath = dirPath .. "\\" .. file
					table.insert(list, fullPath)
					debugLog("File added: " .. fullPath)
				end
			end
		end
	end

	-- Populate texture tables if empty
	if table.empty(skyTextures, true) then
		for name, index in pairs(tes3.weather) do
			local weatherPath = WtSdir .. "\\" .. name
			local skyList = skyTextures[index + 1]
			local lowerName = name:lower()

			if lowerName == "rain" then
				-- Add rain/common textures
				local commonDir = weatherPath .. "\\common"
				addTexturesFromDir(commonDir, skyList)

				-- Add variable rain textures (rain/light, rain/medium, rain/heavy)

				for rainType, rainList in pairs(rainTextures) do
					local rainDir = weatherPath .. "\\" .. rainType
					addTexturesFromDir(rainDir, rainList)
				end
			else
				-- Normal weather textures
				addTexturesFromDir(weatherPath, skyList)
			end
		end
	end

	-- Handle vanilla textures according to config
	if config.useVanillaSkyTextures then
		skyTexture.addVanillaTextures()
	else
		skyTexture.removeVanillaTextures()
	end
end

function skyTexture.stopTimer()
	if randomiseTimer then
		randomiseTimer:cancel()
		randomiseTimer = nil
		debugLog("Sky texture timer stopped.")
	end
end

function skyTexture.startTimer()
	skyTexture.stopTimer()

	randomiseTimer = timer.start {
		duration = common.centralTimerDuration,
		callback = function()
			skyTexture.randomise()
		end,
		iterations = -1,
		type = timer.game,
	}
end

--------------------------------------------------------------------------------------
-- Stop service, cancel timer and restore default textures
--------------------------------------------------------------------------------------

function skyTexture.stop()
	skyTexture.stopTimer()
	skyTexture.restoreDefaults()
	debugLog("Sky texture service stopped.")
end

--------------------------------------------------------------------------------------

return skyTexture
