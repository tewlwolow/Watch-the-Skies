local this = {}

local common = require("TamrielData.common")
local config = require("TamrielData.config")

-- Default weather settings; set using findGMST instead?
local defaultSnowMesh = "bm_snow_01.nif"
local defaultStormOrigin = tes3vector2.new(25000, 70000)

-- Pseudoclass for inheritance structure within defaults
local containers = {
	fog = {
		landFogDayDepth = 0,
		landFogNightDepth = 0,
	},
	colors = {
		ambientSunriseColor = {},
		ambientDayColor = {},
		ambientSunsetColor = {},
		ambientNightColor = {},
		skySunriseColor = {},
		skyDayColor = {},
		skySunsetColor = {},
		skyNightColor = {},
		fogSunriseColor = {},
		fogDayColor = {},
		fogSunsetColor = {},
		fogNightColor = {},
		sunSunriseColor = {},
		sunDayColor = {},
		sunSunsetColor = {},
		sunNightColor = {},
		sundiscSunsetColor = {},
	},
	sky = {
		cloudsMaxPercent = 0,
		cloudsSpeed = 0,
		cloudTexture = "",
	},
	clouds = {
		stormRootIndex = 0,
		mesh = "",
	},
	sound = "",
	particles = {
		maxParticles = 0,
		particleEntranceSpeed = 0,
		particleHeightMax = 0,
		particleHeightMin = 0,
		particleRadius = 0,
		isSnow = false,
		newParticle = "",
		-- These are populated from the weather controller when defaults are captured.
		precipitationFallSpeed = false,
		snowFallSpeedScale = false,
	},
	wind = function(params) return params.weather.windSpeed end,
}

-- Our data structure
local defaults = {
	-- Ashstorm
	[6] = {
		fog = containers.fog,
		wind = containers.wind,
		colors = containers.colors,
		sky = containers.sky,
		-- procedural - from particle root?
		clouds = {
			stormRootIndex = 1,
			mesh = "ashcloud.nif",
		},
		sound = "Ashstorm",
		particles = false,
	},
	-- Snow
	[8] = {
		fog = containers.fog,
		wind = containers.wind,
		colors = containers.colors,
		sky = containers.sky,
		clouds = false,
		sound = containers.sound,
		particles = {
			isSnow = true,
			newParticle = defaultSnowMesh,
		},
	},
}

-- Helpers
local function isTable(t) return type(t) == "table" end
local function isFunction(f) return type(f) == "function" end

local function copyWeatherValue(value)
	if type(value) == "number" then
		return value
	end

	local success, r, g, b = pcall(function()
		return value.r, value.g, value.b
	end)

	if success and r ~= nil and g ~= nil and b ~= nil then
		return tes3vector3.new(r, g, b)
	end

	return value
end

local function getControllerDefaults(controller)
	return {
		precipitationFallSpeed = controller.precipitationFallSpeed,
		snowFallSpeedScale = controller.snowFallSpeedScale,
	}
end

local function getMGEDefaults(i)
	return {
		fogMGE = mgeWeatherConfig.getDistantFog(i),
		windMGE = mgeWeatherConfig.getWind(i).speed,
	}
end

-- Resolved vanilla defaults are kept separately from the templates above.
local savedDefaults = {}

-- Tracks the custom profile applied to each weather record, including the
-- region for which it was applied. A profile is specific to a weather/region
-- pair, not merely to a weather index.
local modifiedWeathers = {}

local function saveDefaults(weatherIndex)
	if savedDefaults[weatherIndex] then
		return savedDefaults[weatherIndex]
	end

	local WtC = tes3.worldController.weatherController
	if not WtC then return nil end

	local template = defaults[weatherIndex]
	local weather = WtC.weathers[weatherIndex + 1]
	if not template or not weather then return nil end

	local saved = {}

	for key, value in pairs(template) do
		if isTable(value) then
			local group = table.copy(value)

			for field in pairs(group) do
				local weatherValue = weather[field]
				if weatherValue ~= nil then
					-- Colour vectors must be copied. Otherwise, changing their
					-- components later also changes the saved vanilla values.
					group[field] = copyWeatherValue(weatherValue)
				end
			end

			if key == "particles" then
				local controllerDefaults = getControllerDefaults(WtC)

				for field, controllerValue in pairs(controllerDefaults) do
					if group[field] == false or group[field] == nil then
						group[field] = controllerValue
					end
				end
			end

			saved[key] = group
		elseif isFunction(value) then
			saved[key] = value({ weather = weather })
		else
			local weatherValue = weather[key]
			if weatherValue ~= nil then
				saved[key] = weatherValue
			else
				saved[key] = value
			end
		end
	end

	-- MGE settings are captured alongside the vanilla weather settings.
	table.copymissing(saved, getMGEDefaults(weather.index))

	savedDefaults[weatherIndex] = saved
	return saved
end

-- Custom Weather Settings
local othrelethSporefallFog = { landFogDayDepth = 1.1, landFogNightDepth = 1.3 }
local othrelethSporefallFogMGE = { distance = .16, offset = 10 }
local othrelethSporefallWind = 0.4 -- Higher than MGE's wind so that it can blow the spores around without making grass look like a thunderstorm is present
local othrelethSporefallWindMGE = 0.1
local othrelethSporefallColors = {
	ambientSunriseColor = tes3vector3.new(0.27294388413429, 0.20933870971203, 0.11750064045191),
	ambientDayColor = tes3vector3.new(0.33694046735764, 0.30483055114746, 0.21058352291584),
	ambientSunsetColor = tes3vector3.new(0.24061198532581, 0.19484589993954, 0.10204297304153),
	ambientNightColor = tes3vector3.new(0.14370784163475, 0.1271006911993, 0.067252717912197),

	skySunriseColor = tes3vector3.new(0.81255954504013, 0.62385624647141, 0.36805811524391),
	skyDayColor = tes3vector3.new(0.65067648887634, 0.64906567335129, 0.35700508952141),
	skySunsetColor = tes3vector3.new(0.72385734319687, 0.56822526454926, 0.3271227478981),
	skyNightColor = tes3vector3.new(0.10392910987139, 0.086770243942738, 0.03624227270484),

	fogSunriseColor = tes3vector3.new(0.75838434696198, 0.63241970539093, 0.31937465071678),
	fogDayColor = tes3vector3.new(0.74217289686203, 0.64066410064697, 0.32276219129562),
	fogSunsetColor = tes3vector3.new(0.64377784729004, 0.4962210059166, 0.22626619040966),
	fogNightColor = tes3vector3.new(0.11429940909147, 0.088800229132175, 0.032750491052866),

	sunSunriseColor = tes3vector3.new(0.69411766529083, 0.63529413938522, 0.53725492954254),
	sunDayColor = tes3vector3.new(0.4966846704483, 0.51434928178787, 0.42396208643913),
	sunSunsetColor = tes3vector3.new(0.56242853403091, 0.50337612628937, 0.42783063650131),
	sunNightColor = tes3vector3.new(0.14676041901112, 0.17843659222126, 0.21117457747459),

	sundiscSunsetColor = tes3vector3.new(0.87450987100601, 0.87450987100601, 0.87450987100601),
}
local othrelethSporefallSky = { cloudsMaxPercent = 1, cloudsSpeed = 1, cloudTexture = "Textures\\Tx_Sky_Othreleth.dds" }
local othrelethSporefallParticles = {
	maxParticles = 1000,
	particleEntranceSpeed = 6,
	particleHeightMax = 700,
	particleHeightMin = 400,
	particleRadius = 3600,
	newParticle = "td\\td_weather_ow_spore.nif",
	precipitationFallSpeed = -575,
	isSnow = true,
	snowFallSpeedScale = 0.075,
}
local othrelethSporefallSound = ""
local othrelethSporefall = {
	fog = othrelethSporefallFog,
	fogMGE = othrelethSporefallFogMGE,
	wind = othrelethSporefallWind,
	windMGE = othrelethSporefallWindMGE,
	colors = othrelethSporefallColors,
	sky = othrelethSporefallSky,
	particles = othrelethSporefallParticles,
	sound = othrelethSporefallSound,
}

local shipalSandstormFog = { landFogDayDepth = 1.2, landFogNightDepth = 1.2 }
local shipalSandstormFogMGE = { distance = .14, offset = 85 }
local shipalSandstormWind = 0.8
local shipalSandstormWindMGE = 0.4
local shipalSandstormColors = {
	ambientSunriseColor = tes3vector3.new(0.21530009806156, 0.14550277590752, 0.11051461100578),
	ambientDayColor = tes3vector3.new(0.29153820872307, 0.19568987190723, 0.12980020046234),
	ambientSunsetColor = tes3vector3.new(0.15863129496574, 0.13118956983089, 0.10972380638123),
	ambientNightColor = tes3vector3.new(0.1754819303751, 0.14343112707138, 0.12481042742729),

	skySunriseColor = tes3vector3.new(0.37871468067169, 0.21166057884693, 0.14759901165962),
	skyDayColor = tes3vector3.new(0.50329428911209, 0.24587486684322, 0.064963988959789),
	skySunsetColor = tes3vector3.new(0.38184657692909, 0.22245298326015, 0.11584800481796),
	skyNightColor = tes3vector3.new(0.10468325763941, 0.076288469135761, 0.056556653231382),

	fogSunriseColor = tes3vector3.new(0.37871468067169, 0.21166057884693, 0.14759904146194),
	fogDayColor = tes3vector3.new(0.47953671216965, 0.25145751237869, 0.098600476980209),
	fogSunsetColor = tes3vector3.new(0.38184657692909, 0.22245298326015, 0.11584800481796),
	fogNightColor = tes3vector3.new(0.10807107388973, 0.075333394110203, 0.051505777984858),

	sunSunriseColor = tes3vector3.new(0.6495099067688, 0.31365808844566, 0.20876568555832),
	sunDayColor = tes3vector3.new(0.83064413070679, 0.50800108909607, 0.33096680045128),
	sunSunsetColor = tes3vector3.new(0.66355347633362, 0.34237751364708, 0.1470145881176),
	sunNightColor = tes3vector3.new(0.25221019983292, 0.20912343263626, 0.18309138715267),

	sundiscSunsetColor = tes3vector3.new(0.50196081399918, 0.50196081399918, 0.50196081399918),
}
local shipalSandstormSky = { cloudsMaxPercent = 1, cloudsSpeed = 7, cloudTexture = "Textures\\tx_sky_ashstorm.tga" }
local shipalSandstormClouds = { stormRootIndex = 1, mesh = "td\\td_sh_sand_cloud.nif" }
local shipalSandstormSound = "T_SndEnv_SandStorm"
local shipalSandstorm = {
	fog = shipalSandstormFog,
	fogMGE = shipalSandstormFogMGE,
	wind = shipalSandstormWind,
	windMGE = shipalSandstormWindMGE,
	colors = shipalSandstormColors,
	sky = shipalSandstormSky,
	clouds = shipalSandstormClouds,
	sound = shipalSandstormSound,
}

local tropicalStormFog = { landFogDayDepth = 1.7, landFogNightDepth = 1.9 }
local tropicalStormFogMGE = { distance = .13, offset = 100 }
local tropicalStormWind = 2
local tropicalStormWindMGE = 0.6
local tropicalStormColors = {
	ambientSunriseColor = tes3vector3.new(0.19833926856518, 0.19834020733833, 0.19834034144878),
	ambientDayColor = tes3vector3.new(0.26627615094185, 0.266282081604, 0.26628294587135),
	ambientSunsetColor = tes3vector3.new(0.21176472306252, 0.21176472306252, 0.21176472306252),
	ambientNightColor = tes3vector3.new(0.1051777228713, 0.11253328621387, 0.12334341555834),

	skySunriseColor = tes3vector3.new(0.3021180331707, 0.30640208721161, 0.31970238685608),
	skyDayColor = tes3vector3.new(0.43943184614182, 0.46728873252869, 0.51149290800095),
	skySunsetColor = tes3vector3.new(0.3021180331707, 0.30640208721161, 0.31970238685608),
	skyNightColor = tes3vector3.new(0.087008163332939, 0.090532593429089, 0.097644492983818),

	fogSunriseColor = tes3vector3.new(0.2162476927042, 0.23177614808083, 0.27332815527916), -- Should be changed to 10
	fogDayColor = tes3vector3.new(0.32280033826828, 0.34984081983566, 0.39182490110397), -- 12
	fogSunsetColor = tes3vector3.new(0.20606455206871, 0.21729429066181, 0.24860291182995), -- 9
	fogNightColor = tes3vector3.new(0.07522377371788, 0.07911616563797, 0.086906954646111),

	sunSunriseColor = tes3vector3.new(0.10468751192093, 0.13780814409256, 0.21113251149654),
	sunDayColor = tes3vector3.new(0.19020310044289, 0.21166664361954, 0.24804016947746),
	sunSunsetColor = tes3vector3.new(0.10052275657654, 0.14052282273769, 0.19936349987984),
	sunNightColor = tes3vector3.new(0.038123168051243, 0.063679918646812, 0.11018896102905),

	sundiscSunsetColor = tes3vector3.new(0.50196081399918, 0.50196081399918, 0.50196081399918),
}
local tropicalStormSky = { cloudsMaxPercent = 1, cloudsSpeed = 10, cloudTexture = "Textures\\Tx_Sky_Tropical.dds" }
local tropicalStormStormClouds = { stormRootIndex = 1, mesh = "td\\td_tropical_cloud.nif" }
local tropicalStormSound = "T_SndEnv_TropicalStorm"
local tropicalStorm = {
	fog = tropicalStormFog,
	fogMGE = tropicalStormFogMGE,
	wind = tropicalStormWind,
	windMGE = tropicalStormWindMGE,
	colors = tropicalStormColors,
	sky = tropicalStormSky,
	clouds = tropicalStormStormClouds,
	sound = tropicalStormSound,
}

local rainParticles = { "Raindrop" }
local snowParticles = { "Snowflake", "BM_Snow_01", "tr_weather_ow_spore" }

-- Custom Region Weather Chances
-- region id, ash chance, blight chance, blizzard chance, clear chance, cloudy chance, foggy chance, overcast chance, rain chance, snow chance, thunder chance
local region_weather_chances = {
	{ "Othreleth Woods Region", 0,  0, 0, 25, 25, 5,  10, 15, 15, 5 }, -- Ash chance is set to 0 to prevent interference with sandstorms in SH
	{ "Shipal-Shin Region",     15, 0, 0, 50, 15, 10, 5,  3,  0,  2 },
	{ "Abecean Sea Region",     3,  0, 0, 72, 10, 5,  0,  0,  0,  10 },
	{ "Stirk Isle Region",      3,  0, 0, 72, 10, 5,  0,  0,  0,  10 },
	{ "Gilded Hills Region",    3,  0, 0, 55, 20, 0,  4,  10, 0,  8 },
	{ "Gold Coast Region",      3,  0, 0, 67, 15, 0,  0,  5,  0,  10 },
}

-- region id, origin x-coordinate, origin y-coordinate, y-cell top bound, y-cell bottom bound
local region_storm_origins = {
	-- Armun ashstorms
	{ "Armun Ashlands Region",     -132386.328,  -200454.234 },        -- Should eventually be set to the large volcano west of Armun once it is made
	{ "Velothi Mountains Region",  -132386.328,  -200454.234 },        -- Should be changed to Kartur Dale's ID in WBM
	{ "Othreleth Woods Region",    -132386.328,  -200454.234, -29, -38 }, -- These extra regions are necessary for the same reason as the weather transition condition; leaving AA during an ashstorm without them would immediately set the origin to be Red Mountain
	{ "Aanthirin Region",          -132386.328,  -200454.234 },
	{ "Roth Roryn Region",         -132386.328,  -200454.234 },

	-- Shipal-Shin dust storms; perhaps these should actually be tied to a function that effectively plots a circle a curve?
	{ "Shipal-Shin Region",        -18932,       -448768 },
	{ "Othreleth Woods Region",    -18932,       -448768,     -39, -50 },
	{ "Thirr Valley Region",       -18932,       -448768,     -39, -50 },

	-- Abecean tropical storms
	{ "Abecean Sea Region",        -1347424.000, -490135.000 },
	{ "Colovian Highlands Region", -1347424.000, -490135.000 },
	{ "Dasek Marsh Region",        -1347424.000, -490135.000 },
	{ "Gilded Hills Region",       -1347424.000, -490135.000 },
	{ "Gold Coast Region",         -1347424.000, -490135.000 },
	{ "Kvetchi Pass Region",       -1347424.000, -490135.000 },
	{ "Stirk Isle Region",         -1347424.000, -490135.000 },
}

---@param weather tes3weather
---@param vanillaFog table
---@param mgeFog table
local function changeWeatherFog(weather, vanillaFog, mgeFog)
	weather.landFogDayDepth = vanillaFog.landFogDayDepth
	weather.landFogNightDepth = vanillaFog.landFogNightDepth

	if mge.enabled() then
		mge.weather.setDistantFog({ weather = weather.index, distance = mgeFog.distance, offset = mgeFog.offset })
	end
end

---@param weather tes3weather
---@param windVanilla number
---@param windMGE number
local function changeWeatherWind(weather, windVanilla, windMGE)
	weather.windSpeed = windVanilla

	if mge.enabled() then
		mge.weather.setWind({ weather = weather.index, speed = windMGE })
	end
end

---@param weather tes3weather
---@param colorTable table
local function weatherColorsMatch(weather, colorTable)
	if not weather or not colorTable then
		return false
	end

	local tolerance = 0.00001

	for field, target in pairs(colorTable) do
		local current = weather[field]
		if not current or not target
			or current.r == nil or current.g == nil or current.b == nil
			or target.r == nil or target.g == nil or target.b == nil then
			return false
		end

		if math.abs(current.r - target.r) > tolerance
			or math.abs(current.g - target.g) > tolerance
			or math.abs(current.b - target.b) > tolerance then
			return false
		end
	end

	return true
end

local function changeWeatherColors(weather, colorTable)
	weather.ambientSunriseColor.r = colorTable.ambientSunriseColor.r
	weather.ambientSunriseColor.g = colorTable.ambientSunriseColor.g
	weather.ambientSunriseColor.b = colorTable.ambientSunriseColor.b
	weather.ambientDayColor.r = colorTable.ambientDayColor.r
	weather.ambientDayColor.g = colorTable.ambientDayColor.g
	weather.ambientDayColor.b = colorTable.ambientDayColor.b
	weather.ambientSunsetColor.r = colorTable.ambientSunsetColor.r
	weather.ambientSunsetColor.g = colorTable.ambientSunsetColor.g
	weather.ambientSunsetColor.b = colorTable.ambientSunsetColor.b
	weather.ambientNightColor.r = colorTable.ambientNightColor.r
	weather.ambientNightColor.g = colorTable.ambientNightColor.g
	weather.ambientNightColor.b = colorTable.ambientNightColor.b

	weather.skySunriseColor.r = colorTable.skySunriseColor.r
	weather.skySunriseColor.g = colorTable.skySunriseColor.g
	weather.skySunriseColor.b = colorTable.skySunriseColor.b
	weather.skyDayColor.r = colorTable.skyDayColor.r
	weather.skyDayColor.g = colorTable.skyDayColor.g
	weather.skyDayColor.b = colorTable.skyDayColor.b
	weather.skySunsetColor.r = colorTable.skySunsetColor.r
	weather.skySunsetColor.g = colorTable.skySunsetColor.g
	weather.skySunsetColor.b = colorTable.skySunsetColor.b
	weather.skyNightColor.r = colorTable.skyNightColor.r
	weather.skyNightColor.g = colorTable.skyNightColor.g
	weather.skyNightColor.b = colorTable.skyNightColor.b

	weather.fogSunriseColor.r = colorTable.fogSunriseColor.r
	weather.fogSunriseColor.g = colorTable.fogSunriseColor.g
	weather.fogSunriseColor.b = colorTable.fogSunriseColor.b
	weather.fogDayColor.r = colorTable.fogDayColor.r
	weather.fogDayColor.g = colorTable.fogDayColor.g
	weather.fogDayColor.b = colorTable.fogDayColor.b
	weather.fogSunsetColor.r = colorTable.fogSunsetColor.r
	weather.fogSunsetColor.g = colorTable.fogSunsetColor.g
	weather.fogSunsetColor.b = colorTable.fogSunsetColor.b
	weather.fogNightColor.r = colorTable.fogNightColor.r
	weather.fogNightColor.g = colorTable.fogNightColor.g
	weather.fogNightColor.b = colorTable.fogNightColor.b

	weather.sunSunriseColor.r = colorTable.sunSunriseColor.r
	weather.sunSunriseColor.g = colorTable.sunSunriseColor.g
	weather.sunSunriseColor.b = colorTable.sunSunriseColor.b
	weather.sunDayColor.r = colorTable.sunDayColor.r
	weather.sunDayColor.g = colorTable.sunDayColor.g
	weather.sunDayColor.b = colorTable.sunDayColor.b
	weather.sunSunsetColor.r = colorTable.sunSunsetColor.r
	weather.sunSunsetColor.g = colorTable.sunSunsetColor.g
	weather.sunSunsetColor.b = colorTable.sunSunsetColor.b
	weather.sunNightColor.r = colorTable.sunNightColor.r
	weather.sunNightColor.g = colorTable.sunNightColor.g
	weather.sunNightColor.b = colorTable.sunNightColor.b

	weather.sundiscSunsetColor.r = colorTable.sundiscSunsetColor.r
	weather.sundiscSunsetColor.g = colorTable.sundiscSunsetColor.g
	weather.sundiscSunsetColor.b = colorTable.sundiscSunsetColor.b
end

---@param weather tes3weather
---@param cloudSettings table
local function changeWeatherSky(weather, cloudSettings)
	weather.cloudsMaxPercent = cloudSettings.cloudsMaxPercent
	weather.cloudsSpeed = cloudSettings.cloudsSpeed
	weather.cloudTexture = cloudSettings.cloudTexture
end

---@param weather tes3weather
---@param newSoundID string
local function changeWeatherSound(weather, newSoundID)
	if weather.ambientLoopSoundId ~= newSoundID then
		if weather.ambientLoopSound then
			weather.ambientLoopSound:stop()
		end
		weather.ambientLoopSoundId = nil
		weather.ambientLoopSoundId = newSoundID
	end
end

--- @param particle tes3weatherControllerParticle
--- @param newParticleMesh niAVObject
--- @param isSnow boolean
local function swapNode(particle, newParticleMesh, isSnow)
	if isSnow then -- Prevent changing rain particles to snow particles
		for _, v in pairs(rainParticles) do
			if v == particle.object.name then
				return
			end
		end
	else
		for _, v in pairs(snowParticles) do
			if v == particle.object.name then
				return
			end
		end
	end

	local old = particle.object
	particle.rainRoot:detachChild(old)

	local new = newParticleMesh:clone()
	particle.rainRoot:attachChild(new)
	new.appCulled = old.appCulled

	particle.object = new
end

--- @param meshPath string
local function loadParticle(meshPath)
	local particle = tes3.loadMesh(meshPath)

	-- Strip all properties except for texturing for uniform lighting
	for _, child in pairs(particle.children) do
		child:detachProperty(ni.propertyType.alpha)
		child:detachProperty(ni.propertyType.dither)
		child:detachProperty(ni.propertyType.fog)
		child:detachProperty(ni.propertyType.material)
		child:detachProperty(ni.propertyType.shade)
		child:detachProperty(ni.propertyType.specular)
		child:detachProperty(ni.propertyType.stencil)
		child:detachProperty(ni.propertyType.vertexColor)
		child:detachProperty(ni.propertyType.wireframe)
		child:detachProperty(ni.propertyType.zBuffer)
	end

	return particle
end

---@param weather tes3weatherRain
---@param particleSettings table
local function changeWeatherPrecipitation(weather, particleSettings)
	weather.maxParticles = particleSettings.maxParticles
	weather.particleEntranceSpeed = particleSettings.particleEntranceSpeed
	weather.particleHeightMax = particleSettings.particleHeightMax
	weather.particleHeightMin = particleSettings.particleHeightMin
	weather.particleRadius = particleSettings.particleRadius

	local weatherController = weather.controller
	weatherController.precipitationFallSpeed = particleSettings.precipitationFallSpeed
	if particleSettings.isSnow then
		weatherController.snowFallSpeedScale = particleSettings.snowFallSpeedScale
	end

	local newParticle = loadParticle(particleSettings.newParticle)

	if (not weatherController.particlesActive[1] or weatherController.particlesActive[1].object.name ~= newParticle.name) and
		(not weatherController.particlesInactive[1] or weatherController.particlesInactive[1].object.name ~= newParticle.name) then -- Done for optimization, prevents iterating through all particles on every cell change that this function is called
		for _, particle in pairs(weatherController.particlesActive) do
			swapNode(particle, newParticle, particleSettings.isSnow)
		end

		for _, particle in pairs(weatherController.particlesInactive) do
			swapNode(particle, newParticle, particleSettings.isSnow)
		end
	end
end

---@param weather tes3weather
---@param stormClouds table
local function changeWeatherStormClouds(weather, stormClouds)
	local clouds = tes3.loadMesh(stormClouds.mesh, false) -- If useCache is true, then running this function twice with the same stormClouds will result in sceneStormRoot having nil children attached to it

	weather.controller.sceneStormRoot.children[stormClouds.stormRootIndex]:detachAllChildren()

	for _, child in pairs(clouds.children) do
		weather.controller.sceneStormRoot.children[stormClouds.stormRootIndex]:attachChild(child, true)
	end

	weather.controller.sceneStormRoot.children[stormClouds.stormRootIndex]:updateEffects() -- Required for the particle lighting to work correctly
end

-- Checks whether the player is loading into a cell with a suitable custom weather active so that particle settings are actually applied; this change is visible to the player, but is necessary and unavoidable until MWSE has proper support for custom weathers
---@param customWeather tes3weather
---@param isNext boolean
local function fixParticlesOnLoad(customWeather, isNext)
	if 1 == 1 then return end
	local controller = customWeather.controller

	if not isNext then
		controller:switchImmediate(tes3.weather.clear)
		controller:updateVisuals()
		controller:switchImmediate(customWeather.index)
		controller:updateVisuals()
	else
		local ts = controller.transitionScalar
		controller:switchImmediate(controller.currentWeather.index)
		controller:updateVisuals()
		controller:switchTransition(customWeather.index)
		controller.transitionScalar = ts
	end
end

---@param weather tes3weather
---@param replacement table
---@param isRestoring boolean
local function changeWeather(weather, replacement, isRestoring)
	if not weather or not replacement then return end

	changeWeatherFog(weather, replacement.fog, replacement.fogMGE)
	changeWeatherWind(weather, replacement.wind, replacement.windMGE)
	changeWeatherColors(weather, replacement.colors)
	changeWeatherSky(weather, replacement.sky)
	changeWeatherSound(weather, replacement.sound)

	if replacement.particles then
		changeWeatherPrecipitation(weather, replacement.particles)
	elseif replacement.clouds then
		changeWeatherStormClouds(weather, replacement.clouds)
	end

	local WtC = tes3.worldController.weatherController
	if not WtC then return end

	if WtC.nextWeather then
		local t = WtC.transitionScalar
		WtC:switchTransition(WtC.nextWeather.index)
		WtC.transitionScalar = t
	else
		WtC:switchImmediate(WtC.currentWeather.index)
	end

	if tes3.player then
		WtC:updateVisuals()
	end
end

-- Restores a weather only if this script previously applied a custom profile.
local function restoreWeather(weather)
	if not weather then return end

	local weatherIndex = weather.index
	if not modifiedWeathers[weatherIndex] then
		return
	end

	local replacement = savedDefaults[weatherIndex]
	if not replacement then
		return
	end

	-- Clear the marker before changing the weather so restoration cannot
	-- accidentally be treated as another custom modification.
	modifiedWeathers[weatherIndex] = nil
	changeWeather(weather, replacement, true)
end

-- Returns the custom profile applicable to a particular weather and cell.
-- Keeping these conditions in one place ensures restoration uses the exact
-- inverse of the original custom-weather selection rules.
local function getCustomWeatherReplacement(weather, extCell)
	if not weather or not extCell or not extCell.region then
		return nil
	end

	local regionID = extCell.region.id

	if weather.name == "Snow" then
		if regionID == "Othreleth Woods Region"
			or regionID == "Thirr Valley Region"
			or regionID == "Aanthirin Region"
			or regionID == "Shipal-Shin Region" then
			return othrelethSporefall
		elseif regionID == "Armun Ashlands Region" and extCell.gridX > -11 then
			return othrelethSporefall
		end
	elseif weather.name == "Ashstorm" then
		if regionID == "Shipal-Shin Region" then
			return shipalSandstorm
		elseif (regionID == "Othreleth Woods Region" or regionID == "Thirr Valley Region")
			and extCell.gridY < -39 then
			return shipalSandstorm
		elseif regionID == "Abecean Sea Region"
			or regionID == "Stirk Isle Region"
			or regionID == "Gold Coast Region"
			or regionID == "Gilded Hills Region"
			or regionID == "Dasek Marsh Region"
			or regionID == "Kvetchi Pass Region"
			or regionID == "Colovian Highlands Region" then
			return tropicalStorm
		end
	end

	return nil
end

---@param e weatherChangedImmediateEventData
function this.manageWeathers(e)
	if e.cell and not e.cell.isOrBehavesAsExterior then
		return
	end

	local weather
	local nextWeather

	if not e.to then
		weather = tes3.getCurrentWeather()
		if weather and weather.controller and weather.controller.nextWeather then
			nextWeather = weather.controller.nextWeather
		end
	else
		weather = e.to
	end

	local extCell = common.getExteriorCell(tes3.player.cell)

	-- Select the weather that the original logic would have modified.
	-- This is important during transitions: the weather being transitioned
	-- to may be Snow/Ashstorm even when the current weather is something else.
	local candidate

	if weather and weather.name == "Snow" then
		candidate = weather
	elseif nextWeather and nextWeather.name == "Snow" then
		candidate = nextWeather
	elseif weather and weather.name == "Ashstorm" then
		candidate = weather
	elseif nextWeather and nextWeather.name == "Ashstorm" then
		candidate = nextWeather
	end

	if not candidate then
		return
	end

	local replacement = getCustomWeatherReplacement(candidate, extCell)

	if replacement then
		-- Capture vanilla settings before the first custom modification.
		local vanillaDefaults = saveDefaults(candidate.index)
		if not vanillaDefaults then
			return
		end

		-- The applied-state marker is specific to this weather/region pair.
		-- Even when the same pair is still active, check the actual colour
		-- values: another mod may have overwritten them since our last apply.
		local applied = modifiedWeathers[candidate.index]
		local sameWeatherRegionPair = applied
			and applied.weatherName == candidate.name
			and applied.regionID == extCell.region.id
			and applied.replacement == replacement

		if not sameWeatherRegionPair then
			changeWeather(candidate, replacement)
			modifiedWeathers[candidate.index] = {
				weatherName = candidate.name,
				regionID = extCell.region.id,
				replacement = replacement,
			}

			if candidate.name == "Snow"
				and replacement == othrelethSporefall
				and not e.to
				and not e.previousCell then
				fixParticlesOnLoad(candidate, candidate ~= weather)
			end
		elseif not weatherColorsMatch(candidate, replacement.colors) then
			-- Reassert only the colours here. Calling changeWeather() would
			-- restart the weather transition unnecessarily.
			mwse.log("[TamrielData Weather] Reapplying custom colours for %s in %s.", candidate.name, extCell.region.id)
			changeWeatherColors(candidate, replacement.colors)

			local WtC = tes3.worldController.weatherController
			if WtC and tes3.player then
				WtC:updateVisuals()
			end
		end
	else
		-- Outside a custom-weather area, restore only if this script
		-- previously changed this particular weather.
		restoreWeather(candidate)
	end
end

function this.changeRegionWeatherChances()
	for _, v in pairs(region_weather_chances) do
		local regionID, weatherChanceAsh, weatherChanceBlight, weatherChanceBlizzard, weatherChanceClear, weatherChanceCloudy, weatherChanceFoggy, weatherChanceOvercast, weatherChanceRain, weatherChanceSnow, weatherChanceThunder =
			unpack(v)
		local region = tes3.findRegion(regionID)

		if region then
			region.weatherChanceAsh = weatherChanceAsh
			region.weatherChanceBlight = weatherChanceBlight
			region.weatherChanceBlizzard = weatherChanceBlizzard
			region.weatherChanceClear = weatherChanceClear
			region.weatherChanceCloudy = weatherChanceCloudy
			region.weatherChanceFoggy = weatherChanceFoggy
			region.weatherChanceOvercast = weatherChanceOvercast
			region.weatherChanceRain = weatherChanceRain
			region.weatherChanceSnow = weatherChanceSnow
			region.weatherChanceThunder = weatherChanceThunder
		end
	end
end

-- Ideally the following function could just be run on cell changes, but trying to access the weather field of the weather controller seems to be unreliable
---@param e weatherChangedImmediateEventData
function this.changeStormOrigin(e)
	local weather
	if not e.to then
		weather = tes3.getCurrentWeather()
	else
		weather = e.to
	end

	if weather and (
			weather.index == tes3.weather.ash
			or weather.index == tes3.weather.blight
		) then
		for _, v in pairs(region_storm_origins) do
			local regionID, xCoord, yCoord, yUpperLimit, yLowerLimit = unpack(v, 1, 5)

			local extCell = common.getExteriorCell(tes3.player.cell)
			if extCell and extCell.region and extCell.region.id == regionID and (not yUpperLimit or (extCell.gridY <= yUpperLimit and extCell.gridY >= yLowerLimit)) then -- I would like to just use getRegion, but *noooooo*, I have to account for regions between ones with different ashstorm origins like OW
				weather.stormOrigin = tes3vector2.new(xCoord, yCoord)
				return
			end
		end

		weather.stormOrigin =
			defaultStormOrigin -- This kind of solution shouldn't be necessary, but MWSE doesn't allow for weathers to be nicely reset to their default settings
	end
end

---@param e soundObjectPlayEventData
function this.silenceCreatures(e)
	if e.sound.id == "T_SndCrea_SeagullScream1" or e.sound.id == "T_SndCrea_SeagullScream2" or e.sound.id == "T_SndCrea_SeagullFlap" then -- Could also account for T_SndCrea_MastreeveMoan, T_SndCrea_MastreeveRoar, T_SndCrea_MastreeveScream?
		if tes3.getCurrentWeather().index == tes3.weather.ash then
			return false                                                                                                               -- Seeing the birds fly in a tropical storm is bad enough, having to hear them as well is just insulting
		end
	end
end

return this
