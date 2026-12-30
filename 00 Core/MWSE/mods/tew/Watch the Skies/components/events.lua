local events = {}

local common = require("tew.Watch the Skies.components.common")
local debugLog = common.debugLog

events.services = {}

-- Helper function for registering/unregistering events with proper references
local function registerEvents(target, list)
	target._registeredEvents = {}
	for _, info in ipairs(list) do
		event.register(info.event, info.func, info.opts)
		table.insert(target._registeredEvents, info)
	end
end

local function unregisterEvents(target)
	if not target._registeredEvents then return end
	for _, info in ipairs(target._registeredEvents) do
		event.unregister(info.event, info.func, info.opts)
	end
	target._registeredEvents = nil
end

-- particleMesh
events.services.particleMesh = {
	init = function()
		debugLog("Initialising particleMesh service...")
		local particleMesh = require("tew.Watch the Skies.services.particleMesh")
		particleMesh.init()
		registerEvents(events.services.particleMesh, {
			{ event = tes3.event.weatherTransitionStarted,  func = particleMesh.particleMeshChecker, opts = { priority = -250 } },
			{ event = tes3.event.weatherTransitionFinished, func = particleMesh.particleMeshChecker, opts = { priority = -250 } },
			{ event = tes3.event.weatherChangedImmediate,   func = particleMesh.particleMeshChecker, opts = { priority = -250 } },
			{ event = tes3.event.loaded,                    func = particleMesh.onLoaded, opts = { priority = -250 } },
			{ event = tes3.event.enterFrame,                func = particleMesh.reColourParticleMesh },
		})
		if tes3.player then particleMesh.onLoaded() end
		debugLog("particleMesh service initialized.")
	end,
	stop = function()
		debugLog("Stopping particleMesh service...")
		unregisterEvents(events.services.particleMesh)
		local particleMesh = require("tew.Watch the Skies.services.particleMesh")
		particleMesh.stop()
		debugLog("particleMesh service stopped.")
	end,
}

-- particleAmount
events.services.particleAmount = {
	init = function()
		debugLog("Initialising particleAmount service...")
		local svc = require("tew.Watch the Skies.services.particleAmount")
		svc.init()
		registerEvents(events.services.particleAmount, {
			{ event = tes3.event.loaded, func = svc.onLoaded, opts = { priority = -150 } },
		})
		if tes3.player then svc.onLoaded() end
		debugLog("particleAmount service initialized.")
	end,
	stop = function()
		debugLog("Stopping particleAmount service...")
		local svc = require("tew.Watch the Skies.services.particleAmount")
		unregisterEvents(events.services.particleAmount)
		svc.stopTimer()
		svc.restoreDefaults()
		debugLog("particleAmount service stopped.")
	end,
}

-- variableRain service
events.services.variableRain = {
	init = function()
		debugLog("Initialising variableRain service...")

		-- variableRain defaults handling
		local variableRain = require("tew.Watch the Skies.services.variableRain")
		registerEvents(events.services.variableRain, {
			{ event = tes3.event.load, func = variableRain.storeDefaultRainColours, opts = { priority = -250 } },
		})

		-- skyTexture hook
		local config = require("tew.Watch the Skies.config")
		if not config.skyTexture then
			debugLog("variableRain service skipped: skyTexture setting is disabled")
			return
		end
		local skyTexture = require("tew.Watch the Skies.services.skyTexture")
		skyTexture.randomise(true) -- invoke existing function with immediate = true

		debugLog("variableRain service initialised: applied randomisation")
	end,
	stop = function()
		debugLog("Stopping variableRain service...")

		-- variableRain defaults handling
		local variableRain = require("tew.Watch the Skies.services.variableRain")
		unregisterEvents(events.services.variableRain)
		variableRain.restoreDefaultRainColours()

		-- skyTexture hook
		local config = require("tew.Watch the Skies.config")
		if not config.skyTexture or not config.modEnabled then
			goto continue
		else
			local skyTexture = require("tew.Watch the Skies.services.skyTexture")
			skyTexture.randomise(true)
		end

		:: continue ::
		debugLog("variableRain service stopped: all weather colours restored")
	end,
}

-- skyTexture
events.services.skyTexture = {
	init = function()
		debugLog("Initialising skyTexture service...")
		local skyTexture = require("tew.Watch the Skies.services.skyTexture")
		registerEvents(events.services.skyTexture, {
			{ event = tes3.event.loaded,                  func = skyTexture.onLoaded,         opts = { priority = -250 } },
			{ event = tes3.event.cellChanged,             func = skyTexture.onCellChanged,    opts = { priority = -250 } },
			{ event = tes3.event.weatherChangedImmediate, func = skyTexture.onWeatherChanged, opts = { priority = -250 } },
		})
		skyTexture.init()
		-- Enabled from the MCM mid-game: `loaded` has already fired
		if tes3.player then skyTexture.onLoaded() end
		debugLog("skyTexture service initialized.")
	end,
	stop = function()
		debugLog("Stopping skyTexture service...")
		local skyTexture = require("tew.Watch the Skies.services.skyTexture")
		unregisterEvents(events.services.skyTexture)
		skyTexture.stop()
		debugLog("skyTexture service stopped.")
	end,
}

-- dynamicWeatherChanges
events.services.dynamicWeatherChanges = {
	init = function()
		debugLog("Initialising dynamicWeatherChanges service...")
		local svc = require("tew.Watch the Skies.services.dynamicWeatherChanges")
		svc.init()
		-- Enabled mid-game: `loaded` has already fired
		if tes3.player then svc.startTimer() end
		registerEvents(events.services.dynamicWeatherChanges, {
			{ event = tes3.event.loaded, func = svc.startTimer },
		})
		debugLog("dynamicWeatherChanges service initialized.")
	end,
	stop = function()
		debugLog("Stopping dynamicWeatherChanges service...")
		local svc = require("tew.Watch the Skies.services.dynamicWeatherChanges")
		unregisterEvents(events.services.dynamicWeatherChanges)
		svc.stopTimer()
		svc.restoreDefaults()
		debugLog("dynamicWeatherChanges service stopped.")
	end,
}

-- cloudSpeed
events.services.cloudSpeed = {
	init = function()
		debugLog("Initialising cloudSpeed service...")
		local svc = require("tew.Watch the Skies.services.cloudSpeed")
		registerEvents(events.services.cloudSpeed, {
			{ event = tes3.event.loaded, func = svc.onLoaded },
		})
		svc.init()
		debugLog("cloudSpeed service initialized.")
	end,
	stop = function()
		debugLog("Stopping cloudSpeed service...")
		local svc = require("tew.Watch the Skies.services.cloudSpeed")
		unregisterEvents(events.services.cloudSpeed)
		svc.stopTimer()
		svc.restoreDefaults()
		debugLog("cloudSpeed service stopped.")
	end,
}

-- seasonalWeather
events.services.seasonalWeather = {
	init = function()
		debugLog("Initialising seasonalWeather service...")
		local svc = require("tew.Watch the Skies.services.seasonalWeather")
		registerEvents(events.services.seasonalWeather, {
			{ event = tes3.event.loaded, func = svc.startTimer },
		})
		svc.init()
		-- Enabled mid-game: `loaded` has already fired
		if tes3.player then svc.startTimer() end
		debugLog("seasonalWeather service initialized.")
	end,
	stop = function()
		debugLog("Stopping seasonalWeather service...")
		local svc = require("tew.Watch the Skies.services.seasonalWeather")
		unregisterEvents(events.services.seasonalWeather)
		svc.stopTimer()
		svc.restoreDefaults()
		debugLog("seasonalWeather service stopped.")
	end,
}

-- seasonalDaytime
events.services.seasonalDaytime = {
	init = function()
		debugLog("Initialising seasonalDaytime service...")
		local svc = require("tew.Watch the Skies.services.seasonalDaytime")
		registerEvents(events.services.seasonalDaytime, {
			{ event = tes3.event.loaded, func = svc.startTimer },
		})
		svc.init()
		-- Enabled mid-game: `loaded` has already fired
		if tes3.player then svc.startTimer() end
		debugLog("seasonalDaytime service initialized.")
	end,
	stop = function()
		debugLog("Stopping seasonalDaytime service...")
		local svc = require("tew.Watch the Skies.services.seasonalDaytime")
		unregisterEvents(events.services.seasonalDaytime)
		svc.stopTimer()
		svc.restoreDefaults()
		debugLog("seasonalDaytime service stopped.")
	end,
}

-- interiorTransitions
events.services.interiorTransitions = {
	init = function()
		debugLog("Initialising interiorTransitions service...")
		local svc = require("tew.Watch the Skies.services.interiorTransitions")
		registerEvents(events.services.interiorTransitions, {
			{ event = tes3.event.cellChanged,               func = svc.onCellChanged, opts = { priority = -150 } },
			{ event = tes3.event.soundObjectPlay,           func = svc.stopSounds },
			{ event = tes3.event.loaded,                    func = svc.stopSounds,    opts = { priority = -150 } },
			{ event = tes3.event.weatherTransitionFinished, func = svc.stopSounds,    opts = { priority = -350 } },
			{ event = tes3.event.weatherChangedImmediate,   func = svc.stopSounds,    opts = { priority = -350 } },
		})
		if tes3.player then svc.onCellChanged({ cell = tes3.player.cell }) end
		debugLog("interiorTransitions service initialized.")
	end,
	stop = function()
		debugLog("Stopping interiorTransitions service...")
		unregisterEvents(events.services.interiorTransitions)
		require("tew.Watch the Skies.services.interiorTransitions").stop()
		debugLog("interiorTransitions service stopped.")
	end,
}

-- variableFog
events.services.variableFog = {
	init = function()
		debugLog("Initialising variableFog service...")
		local svc = require("tew.Watch the Skies.services.variableFog")
		svc.restoreDefaults()
		registerEvents(events.services.variableFog, {
			{ event = tes3.event.loaded,                  func = svc.onLoaded },
			{ event = tes3.event.cellChanged,             func = svc.onCellChanged, opts = { priority = 1001 } },
			{ event = tes3.event.weatherChangedImmediate, func = svc.onCellChanged, opts = { priority = 1001 } },
		})
		if tes3.player then svc.onLoaded() end
		debugLog("variableFog service initialized.")
	end,
	stop = function()
		debugLog("Stopping variableFog service...")
		local svc = require("tew.Watch the Skies.services.variableFog")
		unregisterEvents(events.services.variableFog)
		svc.restoreDefaults()
		debugLog("variableFog service stopped.")
	end,
}

-- rainbows
events.services.rainbows = {
	init = function()
		debugLog("Initialising rainbows service...")

		local svc = require("tew.Watch the Skies.services.rainbows")
		svc.init()

		registerEvents(events.services.rainbows, {
			{ event = tes3.event.simulate, func = svc.update },
			{ event = tes3.event.loaded,   func = svc.onLoaded, opts = { priority = -250 } },
		})

		debugLog("rainbows service initialized.")
	end,

	stop = function()
		debugLog("Stopping rainbows service...")

		unregisterEvents(events.services.rainbows)

		local svc = require("tew.Watch the Skies.services.rainbows")
		svc.stop()

		debugLog("rainbows service stopped.")
	end,
}

-- auroras
events.services.auroras = {
	init = function()
		debugLog("Initialising auroras service...")

		local svc = require("tew.Watch the Skies.services.auroras")
		svc.init()

		registerEvents(events.services.auroras, {
			{ event = tes3.event.simulate,                  func = svc.update },
			{ event = tes3.event.loaded,                    func = svc.onLoaded },
			{ event = tes3.event.weatherTransitionFinished, func = svc.update },
			{ event = tes3.event.weatherChangedImmediate,   func = svc.update },
		})

		debugLog("auroras service initialized.")
	end,

	stop = function()
		debugLog("Stopping auroras service...")

		unregisterEvents(events.services.auroras)

		local svc = require("tew.Watch the Skies.services.auroras")
		svc.stop()

		debugLog("auroras service stopped.")
	end,
}

-- meteors
events.services.meteors = {
	init = function()
		debugLog("Initialising meteors service...")
		local svc = require("tew.Watch the Skies.services.meteors")
		unregisterEvents(events.services.meteors)
		svc.init()
		registerEvents(events.services.meteors, {
			{ event = tes3.event.enterFrame, func = svc.onEnterFrame },
			{ event = tes3.event.loaded,     func = svc.onLoaded },
		})
		-- Enabled mid-game: `loaded` has already fired
		if tes3.player then svc.onLoaded() end
		debugLog("meteors service initialized.")
	end,
	stop = function()
		debugLog("Stopping meteors service...")
		unregisterEvents(events.services.meteors)
		require("tew.Watch the Skies.services.meteors").stop()
		debugLog("meteors service stopped.")
	end,
}

-- diamondDust
events.services.diamondDust = {
	init = function()
		debugLog("Initialising diamondDust service...")
		local svc = require("tew.Watch the Skies.services.diamondDust")
		unregisterEvents(events.services.diamondDust)
		svc.init()
		registerEvents(events.services.diamondDust, {
			{ event = tes3.event.enterFrame, func = svc.onEnterFrame },
			{ event = tes3.event.loaded,     func = svc.onLoaded },
		})
		-- Enabled mid-game: `loaded` has already fired
		if tes3.player then svc.onLoaded() end
		debugLog("diamondDust service initialized.")
	end,
	stop = function()
		debugLog("Stopping diamondDust service...")
		unregisterEvents(events.services.diamondDust)
		require("tew.Watch the Skies.services.diamondDust").stop()
		debugLog("diamondDust service stopped.")
	end,
}

return events
