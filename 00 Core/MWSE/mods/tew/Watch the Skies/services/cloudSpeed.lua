local cloudSpeed = {}
local config = require("tew.Watch the Skies.config")

--------------------------------------------------------------------------------------

local common = require("tew.Watch the Skies.components.common")
local debugLog = common.debugLog
local persistence = require("tew.Watch the Skies.components.persistence")
local randomiseTimer
local WtC = tes3.worldController.weatherController

--------------------------------------------------------------------------------------

local cloudSpeedData = {
	[1] = {
		50, 55, 60, 80, 98, 100, 110, 120, 130,
		150, 190, 200, 220,
		320, 340,
	},
	[2] = {
		60, 72, 85, 90, 100, 120, 140,
		150, 170, 180, 200,
		320, 345,
	},
	[3] = {
		50, 60, 70, 100, 120, 140,
		150, 190, 240, 250, 270,
	},
	[4] = {
		20, 30, 50, 60, 80, 100, 120, 140,
		150, 160, 200, 250,
	},
	[5] = {
		100, 120,
		150, 190, 200, 250, 300,
		320, 375, 390, 400,
	},
	[6] = {
		160, 180, 200, 230, 260, 300,
		360, 380, 450, 500,
	},
	[7] = {
		600, 700, 800, 900, 1000, 1200, 1500,
	},
	[8] = {
		750, 800, 900, 1000, 1250, 2360, 1470, 1600, 1800,
	},
	[9] = {
		80, 100, 110, 125, 145,
		185, 196, 200, 270,
	},
	[10] = {
		600, 760, 850, 920, 1100, 1250,
	},
}

--------------------------------------------------------------------------------------

local defaultCloudSpeeds = {}

function cloudSpeed.storeDefaults()
	if not table.empty(defaultCloudSpeeds) then return end
	for i, w in pairs(WtC.weathers) do
		defaultCloudSpeeds[i] = w.cloudsSpeed
	end
	debugLog("Default cloud speeds stored.")
end

function cloudSpeed.restoreDefaults()
	for i, w in pairs(WtC.weathers) do
		if defaultCloudSpeeds[i] then
			w.cloudsSpeed = defaultCloudSpeeds[i]
		end
	end
	debugLog("Cloud speeds restored to original values.")
end

function cloudSpeed.init()
	cloudSpeed.storeDefaults()
	-- Also covers being enabled or reconfigured from the MCM mid-game
	if tes3.player then cloudSpeed.onLoaded() end
end

-- Saved values are unscaled, so a changed cloudSpeedMode applies to them too
function cloudSpeed.apply()
	local saved = persistence.get("cloudSpeed")
	if not (saved and WtC) then return end
	for i, w in pairs(WtC.weathers) do
		local speed = saved[w.name]
		if speed then
			w.cloudsSpeed = speed / config.cloudSpeedMode
		elseif defaultCloudSpeeds[i] then
			w.cloudsSpeed = defaultCloudSpeeds[i]
		end
	end
end

function cloudSpeed.randomise(includeCurrent)
	local saved = persistence.get("cloudSpeed")
	if not (saved and WtC and WtC.currentWeather) then return end
	local currentWeatherIndex = WtC.currentWeather.index
	for i, w in pairs(WtC.weathers) do
		-- TODO: check for off-by-one. weather.index looks 0-based, this loop index is 1-based.
		if not includeCurrent and i == currentWeatherIndex then goto continue end
		local cloudSpeedDataForWeather = cloudSpeedData[i]
		if cloudSpeedDataForWeather then
			saved[w.name] = table.choice(cloudSpeedDataForWeather)
		end
		::continue::
	end
	cloudSpeed.apply()
	debugLog("Cloud speed randomised.")
end

function cloudSpeed.stopTimer()
	if randomiseTimer then
		randomiseTimer:cancel()
		randomiseTimer = nil
	end
end

function cloudSpeed.onLoaded()
	cloudSpeed.storeDefaults()
	persistence.sync("cloudSpeed", cloudSpeed)
	cloudSpeed.stopTimer()
	randomiseTimer = timer.start {
		duration = common.centralTimerDuration,
		-- Wrapped, so timer data isn't read as includeCurrent
		callback = function() cloudSpeed.randomise() end,
		iterations = -1,
		type = timer.game,
	}
end

--------------------------------------------------------------------------------------

return cloudSpeed
