--[[
[Weather Rain] change these:
Rain Diameter=1200
Max Raindrops=1500
[Weather Thunderstorm] change these:
Rain Diameter=1200
Max Raindrops=3000
[Weather Snow] change these:
Snow Diameter=1600
Max Snowflakes=1500
]]

local particleAmount = {}

--------------------------------------------------------------------------------------

local common = require("tew.Watch the Skies.components.common")
local debugLog = common.debugLog
local WtC = tes3.worldController.weatherController

--------------------------------------------------------------------------------------

local allowedIndexes = { 5, 6, 9 }

local particleAmountData = {
	[5] = {
		1000,
		1100,
		1200,
		1300,
		1350,
		1400,

		1500,
		1600,
		1700,
		1800,
		1900,
		1950,
		2000,

		2100,
		2400,
		2500,
		2600,
		2650,
	},
	[6] = {
		1300,
		1400,
		1470,

		1900,
		2000,

		2100,
		2700,
		3000,
		3500,
		3700,
	},
	[9] = {
		1500,
		1700,
		1900,
		2000,

		2100,
		2400,
		2500,
		2600,
	},
}


local defaultValues = {}

--------------------------------------------------------------------------------------

function particleAmount.storeDefaults()
	if not table.empty(defaultValues) then return end
	for index, weather in ipairs(WtC.weathers) do
		if table.contains(allowedIndexes, index) then
			defaultValues[index] = {
				maxParticles = weather.maxParticles,
				particleRadius = weather.particleRadius,
			}
		end
	end
	debugLog("Default particle values stored.")
end

function particleAmount.restoreDefaults()
	for index, values in pairs(defaultValues) do
		if WtC.weathers[index] then
			WtC.weathers[index].maxParticles = values.maxParticles
			WtC.weathers[index].particleRadius = values.particleRadius
		end
	end

	debugLog("Particle values restored to defaults.")

	-- AURA interop
	event.trigger("WtS:maxParticlesChanged")
end

function particleAmount.init()
	particleAmount.storeDefaults()
	-- Make sure we have a baseline to start with --
	-- Compatible with MCP particle occlusion feature --
	WtC.weathers[5].particleRadius = 1200
	WtC.weathers[6].particleRadius = 1200
	WtC.weathers[9].particleRadius = 1600
	particleAmount.randomise()
end

function particleAmount.randomise()
	local currentWeatherIndex = WtC.currentWeather.index
	if WtC.nextWeather then return end

	for weather, values in pairs(particleAmountData) do
		if (currentWeatherIndex + 1 ~= weather) then
			WtC.weathers[weather].maxParticles = table.choice(values)
		end
	end

	debugLog("Particles amount randomised.")
	debugLog("Rain particles: " .. WtC.weathers[5].maxParticles)
	debugLog("Thunderstorm particles: " .. WtC.weathers[6].maxParticles)
	debugLog("Snow particles: " .. WtC.weathers[9].maxParticles)

	-- AURA interop
	event.trigger("WtS:maxParticlesChanged")
end

function particleAmount.startTimer()
	particleAmount.randomise()
	timer.start {
		duration = common.centralTimerDuration,
		callback = particleAmount.randomise,
		iterations = -1,
		type = timer.game,
	}
end

--------------------------------------------------------------------------------------

return particleAmount
