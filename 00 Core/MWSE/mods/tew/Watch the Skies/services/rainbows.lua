local rainbows = {}

local common = require("tew.Watch the Skies.components.common")
local debugLog = common.debugLog

local SHADER_NAME = "detd_rainbows"

-- Post-rain fade duration in in-game seconds.
local POST_RAIN_FADE_GAME_SECONDS = 45

-- Weather enum values are used as table keys.
local PARTICLE_RANGES = {
    [tes3.weather.rain] = {
        minimum = 1000,
        maximum = 2650,
    },
    [tes3.weather.thunder] = {
        minimum = 1300,
        maximum = 3700,
    },
}

local MINIMUM_WET_STRENGTH = 0.25

local FOGGINESS_BY_WEATHER = {
    [tes3.weather.rain] = 0.15,
    [tes3.weather.thunder] = 0.10,
    [tes3.weather.foggy] = 1.0,
}

local shader
local weatherController

local lastWetDroplets = 0.0
local lastWetWindSpeed = 0.0
local lastWetTimestamp = nil

local lastWritten = {}

local function clamp(value, minimum, maximum)
    return math.max(minimum, math.min(maximum, value))
end

local function getGameTimeSeconds()
    -- Simulation timestamp is measured in in-game hours.
    return tes3.getSimulationTimestamp(true) * 3600
end

local function getShader()
    if not mge or not mge.shaders then
        return nil
    end

    if not shader then
        shader = mge.shaders.find({
            name = SHADER_NAME,
        })

        if not shader then
            shader = mge.shaders.load({
                name = SHADER_NAME,
            })
        end
    end

    if shader then
        shader.enabled = true
    end

    return shader
end

local function setShaderVariable(name, value)
    local currentShader = getShader()

    if not currentShader then
        return false
    end

    local variables = currentShader.variables

    if not variables or variables[name] ~= "f" then
        return false
    end

    if lastWritten[name] ~= value then
        currentShader[name] = value
        lastWritten[name] = value
    end

    return true
end

local function getParticleCount(weather)
    if not weather then
        return 0
    end

    -- maxParticles is inherited from tes3weather.
    return weather.maxParticles or 0
end

local function getWetStrength(weather)
    if not weather then
        return 0.0
    end

    local range = PARTICLE_RANGES[weather.index]

    if not range then
        return 0.0
    end

    local particleCount = getParticleCount(weather)

    if particleCount <= 0 then
        return 0.0
    end

    local normalized = (particleCount - range.minimum)
        / (range.maximum - range.minimum)

    normalized = clamp(normalized, 0.0, 1.0)

    return MINIMUM_WET_STRENGTH
        + normalized * (1.0 - MINIMUM_WET_STRENGTH)
end

local function getFogginess(weather)
    if not weather then
        return 0.0
    end

    return FOGGINESS_BY_WEATHER[weather.index] or 0.0
end

local function getWindSpeed(weather)
    if not weather then
        return 0.0
    end

    -- windSpeed is inherited from tes3weather.
    return math.abs(weather.windSpeed or 0.0)
end

local function resetFade()
    lastWetDroplets = 0.0
    lastWetWindSpeed = 0.0
    lastWetTimestamp = nil
end

function rainbows.init()
    weatherController = tes3.worldController.weatherController

    shader = nil
    lastWritten = {}

    resetFade()

    if not getShader() then
        debugLog("Rainbows: unable to find or load MGE XE shader.")
        return
    end

    debugLog("Rainbows: shader loaded and enabled.")

    rainbows.update()
end

function rainbows.update()
    if not tes3.player then
        return
    end

    weatherController = weatherController
        or tes3.worldController.weatherController

    if not weatherController then
        return
    end

    -- Use current weather, not nextWeather.
    local weather = weatherController.currentWeather

    if not weather then
        return
    end

    local currentGameTime = getGameTimeSeconds()

    local wetStrength = getWetStrength(weather)
    local wetWindSpeed = getWindSpeed(weather)

    local rainDroplets
    local rainWindSpeed

    if wetStrength > 0.0 then
        -- Active rain or thunderstorm.
        lastWetDroplets = wetStrength
        lastWetWindSpeed = wetWindSpeed
        lastWetTimestamp = currentGameTime

        rainDroplets = wetStrength
        rainWindSpeed = wetWindSpeed
    else
        -- No active rain. Fade according to elapsed in-game time.
        if lastWetTimestamp then
            local elapsedGameSeconds = math.max(
                currentGameTime - lastWetTimestamp,
                0.0
            )

            local fade = 1.0 - clamp(
                elapsedGameSeconds / POST_RAIN_FADE_GAME_SECONDS,
                0.0,
                1.0
            )

            rainDroplets = lastWetDroplets * fade
            rainWindSpeed = lastWetWindSpeed * fade

            if rainDroplets < 0.03 or fade <= 0.0 then
                resetFade()
                rainDroplets = 0.0
                rainWindSpeed = 0.0
            end
        else
            rainDroplets = 0.0
            rainWindSpeed = 0.0
        end
    end

    local rainFogginess = getFogginess(weather)

    setShaderVariable(
        "rainDroplets",
        clamp(rainDroplets, 0.0, 1.0)
    )

    setShaderVariable(
        "rainFogginess",
        clamp(rainFogginess, 0.0, 1.0)
    )

    setShaderVariable(
        "rainWindSpeed",
        math.max(rainWindSpeed, 0.0)
    )
end

function rainbows.stop()
    if shader then
        local variables = shader.variables

        if variables then
            if variables.rainDroplets == "f" then
                shader.rainDroplets = 0.0
            end

            if variables.rainFogginess == "f" then
                shader.rainFogginess = 0.0
            end

            if variables.rainWindSpeed == "f" then
                shader.rainWindSpeed = 0.0
            end
        end

        shader.enabled = false
    end

    resetFade()

    shader = nil
    weatherController = nil
    lastWritten = {}

    debugLog("Rainbows: service stopped.")
end

return rainbows
