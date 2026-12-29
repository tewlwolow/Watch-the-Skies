local particleMesh = {}

--------------------------------------------------------------------------------------

local common = require("tew.Watch the Skies.components.common")
local debugLog = common.debugLog
local WtC = tes3.worldController.weatherController
local util = require("tew.Watch the Skies.util")
local persistence = require("tew.Watch the Skies.components.persistence")

local newParticleMesh
local currentParticleType
local particleMaterials = {}

local swapQueue = {}
local swapIndex = 1
local transitionGeneration = 0

local meshRoot = "tew\\Watch the Skies\\particles\\"
local particlesPath = "Data Files\\Meshes\\" .. meshRoot

--------------------------------------------------------------------------------------

local SNOW_POINT = 0.2
local RAIN_POINT = 0.06

local defaultRainMesh = "raindrop.nif"
local defaultSnowMesh = "bm_snow_01.nif"

local particles = {
	["rain"] = {},
	["snow"] = {},
}

-- File names are what gets saved, so keep a way back to each mesh
local meshNames = { rain = {}, snow = {} }
local meshByName = { rain = {}, snow = {} }

local weatherChecklist = {
	["Rain"] = "rain",
	["Thunderstorm"] = "rain",
	["Snow"] = "snow",
}

--------------------------------------------------------------------------------------

local function invalidateTransition()
	transitionGeneration = transitionGeneration + 1

	event.unregister(
		tes3.event.enterFrame,
		particleMesh.processSwapQueue
	)

	for i = #swapQueue, 1, -1 do
		swapQueue[i] = nil
	end

	swapIndex = 1

	return transitionGeneration
end

--------------------------------------------------------------------------------------

local function validateParticleMesh(mesh, meshName)
	if not mesh then
		debugLog("Failed to load particle mesh: " .. meshName)
		return false
	end

	local node = mesh:getObjectByName("tew_particle")

	if not node then
		debugLog("Missing tew_particle node: " .. meshName)
		return false
	end

	if not node.materialProperty then
		debugLog("Missing material property: " .. meshName)
		return false
	end

	return true
end

--------------------------------------------------------------------------------------

function particleMesh.init()
	if #particles.rain > 0 or #particles.snow > 0 then
		return
	end

	if lfs.attributes(particlesPath, "mode") ~= "directory" then
		debugLog("Particles path not found: " .. particlesPath)
		return
	end

	for particleTypeFolder in lfs.dir(particlesPath) do
		if particleTypeFolder
			and particleTypeFolder ~= ".."
			and particleTypeFolder ~= "."
		then
			if particles[particleTypeFolder] then
				local folderPath = particlesPath .. "\\" .. particleTypeFolder

				if lfs.attributes(folderPath, "mode") ~= "directory" then
					debugLog("Particle folder not found: " .. folderPath)
				else
					local filenames = {}

					for particle in lfs.dir(folderPath) do
						if particle
							and particle ~= ".."
							and particle ~= "."
							and string.endswith(particle:lower(), ".nif")
						then
							table.insert(filenames, particle)
						end
					end

					table.sort(filenames)

					for _, particle in ipairs(filenames) do
						local meshName = meshRoot
							.. particleTypeFolder
							.. "\\"
							.. particle

						local mesh = tes3.loadMesh(meshName)

						if validateParticleMesh(mesh, meshName) then
							table.insert(
								particles[particleTypeFolder],
								mesh
							)
							table.insert(meshNames[particleTypeFolder], particle)
							meshByName[particleTypeFolder][particle] = mesh
						end
					end
				end
			end
		end
	end

	for particleType, particleList in pairs(particles) do
		debugLog(
			"Loaded "
			.. #particleList
			.. " "
			.. particleType
			.. " particle meshes"
		)
	end
end

--------------------------------------------------------------------------------------

local function getBleachedColour(comp, point)
	return math.clamp(math.lerp(comp, 1.0, point), 0.03, 0.88)
end

function particleMesh.getModifiedColour(weatherColour)
	local colours

	if (WtC.currentWeather.name) == "Snow"
		or (WtC.nextWeather and WtC.nextWeather.name == "Snow")
	then
		colours = {
			r = getBleachedColour(weatherColour.r, SNOW_POINT),
			g = getBleachedColour(weatherColour.g, SNOW_POINT),
			b = getBleachedColour(weatherColour.b, SNOW_POINT),
		}
	else
		colours = {
			r = getBleachedColour(weatherColour.r, RAIN_POINT),
			g = getBleachedColour(weatherColour.g, RAIN_POINT),
			b = getBleachedColour(weatherColour.b, RAIN_POINT),
		}
	end

	return colours
end

--------------------------------------------------------------------------------------
-- Change particle mesh colours in real-time
--------------------------------------------------------------------------------------

local frameCounter = 0

local lastColours = {
	r = -1,
	g = -1,
	b = -1,
}

local function applyParticleColour(materialProperty, colours)
	if not materialProperty then
		return
	end

	materialProperty.emissive = colours
	materialProperty.specular = colours
	materialProperty.diffuse = colours
	materialProperty.ambient = colours
end

function particleMesh.reColourParticleMesh()
	frameCounter = frameCounter + 1

	if frameCounter < 4 then
		return
	end

	frameCounter = 0

	if not particleMesh.isValidWeather()
		or not newParticleMesh
	then
		return
	end

	local weatherColour = WtC.currentFogColor
	local colours = particleMesh.getModifiedColour(weatherColour)

	if math.abs(colours.r - lastColours.r) < 0.005
		and math.abs(colours.g - lastColours.g) < 0.005
		and math.abs(colours.b - lastColours.b) < 0.005
	then
		return
	end

	lastColours.r = colours.r
	lastColours.g = colours.g
	lastColours.b = colours.b

	for _, materialProperty in pairs(particleMaterials) do
		applyParticleColour(materialProperty, colours)
	end
end

--------------------------------------------------------------------------------------

function particleMesh.isValidWeather()
	local current = WtC.currentWeather.name
	local nextW = WtC.nextWeather and WtC.nextWeather.name

	if util.isBlockedTamrielWeather(current)
		or (nextW and util.isBlockedTamrielWeather(nextW))
	then
		return false
	end

	return
		(current == "Rain"
			or current == "Thunderstorm"
			or current == "Snow")
		and
		(
			(not nextW)
			or nextW == "Rain"
			or nextW == "Thunderstorm"
			or nextW == "Snow")
end

--------------------------------------------------------------------------------------

local function swapNode(particle)
	if not particle
		or not particle.object
		or not particle.rainRoot
	then
		return
	end

	local old = particle.object
	local new = newParticleMesh:clone()

	new:copyTransforms(old)
	new.appCulled = old.appCulled

	local particleNode = new:getObjectByName("tew_particle")
	local materialProperty = particleNode and particleNode.materialProperty

	particle.rainRoot:detachChild(old)
	particle.rainRoot:attachChild(new)

	particle.object = new

	if materialProperty then
		particleMaterials[particle] = materialProperty
	end
end

--------------------------------------------------------------------------------------

local function restoreNode(particle, defaultMesh)
	if not particle
		or not particle.object
		or not particle.rainRoot
	then
		return
	end

	local old = particle.object
	local vanilla = defaultMesh:clone()

	vanilla:copyTransforms(old)
	vanilla.appCulled = old.appCulled

	particle.rainRoot:detachChild(old)
	particle.rainRoot:attachChild(vanilla)

	particle.object = vanilla
	particleMaterials[particle] = nil
end

--------------------------------------------------------------------------------------

local BATCH_SIZE = 20

function particleMesh.processSwapQueue()
	if swapIndex > #swapQueue then
		event.unregister(
			tes3.event.enterFrame,
			particleMesh.processSwapQueue
		)
		return
	end

	local processed = 0

	while processed < BATCH_SIZE
		and swapIndex <= #swapQueue
	do
		swapNode(swapQueue[swapIndex])

		swapIndex = swapIndex + 1
		processed = processed + 1
	end

	-- Queue finished
	if swapIndex > #swapQueue then
		if WtC.sceneRainRoot then
			WtC.sceneRainRoot:updateEffects()
		end

		event.unregister(
			tes3.event.enterFrame,
			particleMesh.processSwapQueue
		)

		for i = #swapQueue, 1, -1 do
			swapQueue[i] = nil
		end

		swapIndex = 1
	end
end

--------------------------------------------------------------------------------------
-- Get a new mesh and spread node swaps across frames
--------------------------------------------------------------------------------------

function particleMesh.changeParticleMesh(particleType, restore)
	invalidateTransition()

	local particleList = particles[particleType]

	if not particleList or #particleList == 0 then
		debugLog(
			"No particle meshes found for "
			.. tostring(particleType)
		)

		return
	end

	local saved = persistence.get("particleMesh")
	local name = restore and saved and saved[particleType]

	-- Nothing to restore, or the file has since been removed
	if not (name and meshByName[particleType] and meshByName[particleType][name]) then
		name = table.choice(meshNames[particleType])
	end

	if saved then saved[particleType] = name end
	newParticleMesh = meshByName[particleType][name]
	currentParticleType = particleType

	particleMaterials = {}

	frameCounter = 0
	lastColours.r = -1
	lastColours.g = -1
	lastColours.b = -1

	local particleTables = {
		WtC.particlesActive,
		WtC.particlesInactive,
	}

	for _, particleTable in pairs(particleTables) do
		for _, particle in pairs(particleTable) do
			table.insert(swapQueue, particle)
		end
	end

	event.register(
		tes3.event.enterFrame,
		particleMesh.processSwapQueue
	)

	debugLog(
		"Particle mesh changed (batched swap, "
		.. #swapQueue
		.. " particles)"
	)
end

--------------------------------------------------------------------------------------
-- Check if we have the weather that warrants particle change
--------------------------------------------------------------------------------------

local function checkWeather(restore)
	if not (WtC and WtC.currentWeather) then return end

	local weatherNow

	if WtC.nextWeather then
		weatherNow = WtC.nextWeather

		local particleWeatherType =
			weatherChecklist[weatherNow.name]

		if particleWeatherType ~= nil then
			if util.isBlockedTamrielWeather(WtC.currentWeather.name)
				or util.isBlockedTamrielWeather(weatherNow.name)
			then
				invalidateTransition()
				return
			end

			local generation = invalidateTransition()

			if (currentParticleType) and (currentParticleType ~= particleWeatherType) then
				timer.start {
					duration = 0.2,

					callback = function()
						if generation ~= transitionGeneration then
							return
						end

						if not particleMesh.isValidWeather()
							or (particleWeatherType == "snow"
								and util.isBlockedTamrielWeather("Snow"))
						then
							return
						end

						particleMesh.changeParticleMesh(
							particleWeatherType,
							restore
						)
					end,

					type = timer.game,
				}
			else
				particleMesh.changeParticleMesh(
					particleWeatherType,
					restore
				)
			end
		else
			invalidateTransition()
		end
	else
		weatherNow = WtC.currentWeather

		local particleWeatherType =
			weatherChecklist[weatherNow.name]

		if particleWeatherType ~= nil then
			if util.isBlockedTamrielWeather(weatherNow.name) then
				invalidateTransition()
				return
			end

			debugLog("Preparing to change particles for: " .. weatherNow.name)

			particleMesh.changeParticleMesh(
				particleWeatherType,
				restore
			)
		else
			invalidateTransition()
		end
	end
end

-- Separate wrappers, so event data is never mistaken for `restore`
function particleMesh.particleMeshChecker()
	checkWeather(false)
end

function particleMesh.onLoaded()
	checkWeather(true)
end

--------------------------------------------------------------------------------------
-- Stop pending particle mesh swaps
--------------------------------------------------------------------------------------

function particleMesh.stop()
	invalidateTransition()

	local particleType = weatherChecklist[WtC.currentWeather.name]
	local defaultMeshName

	if particleType == "rain" then
		defaultMeshName = defaultRainMesh
	elseif particleType == "snow" then
		defaultMeshName = defaultSnowMesh
	end

	if defaultMeshName then
		local defaultMesh = tes3.loadMesh(defaultMeshName)

		if defaultMesh then
			local particleTables = {
				WtC.particlesActive,
				WtC.particlesInactive,
			}

			for _, particleTable in pairs(particleTables) do
				for _, particle in pairs(particleTable) do
					restoreNode(particle, defaultMesh)
				end
			end
		end
	end

	if WtC.sceneRainRoot then
		WtC.sceneRainRoot:updateEffects()
	end

	newParticleMesh = nil
	currentParticleType = nil
	particleMaterials = {}

	frameCounter = 0

	lastColours.r = -1
	lastColours.g = -1
	lastColours.b = -1
end

--------------------------------------------------------------------------------------

return particleMesh
