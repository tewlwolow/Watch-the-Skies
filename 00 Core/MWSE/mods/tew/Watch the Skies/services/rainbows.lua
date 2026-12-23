-- rainbows.lua
-- Watch the Skies service module.
-- Module: tew.Watch the Skies.services.rainbows
--
-- Loads/enables detd_rainbows through MGE XE and feeds its
-- Lua-controlled weather uniforms.
-- Independent of Vapourmist.

local rainbows = {}

local common = require("tew.Watch the Skies.components.common")
local debugLog = common.debugLog

-- Configuration
local SHADER_NAME = "detd_rainbows"
local POST_RAIN_FADE_SECONDS = 120

-- Watch the Skies particleAmountData ranges.
-- These are configured particle caps, used here as an intensity proxy.
local PARTICLE_RANGES = {
    Rain = { minimum = 1000, maximum = 2650 },
    Thunderstorm = { minimum = 1300, maximum = 3700 },
}

local MINIMUM_WET_STRENGTH = 0.25

-- Artistic weather presets, not measured fog-density values.
-- Fog influence is also applied by the shader.
local FOGGINESS_BY_WEATHER = {
    Rain = 0.15,
    Thunderstorm = 0.10,
    Foggy = 1.0,
}

-- State
local shader
local weatherController
local lastWetDroplets = 0.0
local lastWetWindSpeed = 0.0
local postRainElapsed = POST_RAIN_FADE_SECONDS
local lastWritten = {}

local function clamp(value, minimum, maximum)
    return math.max(minimum, math.min(maximum, value))
end

local function getShader()
    if not mge or not mge.shaders then
        return nil
    end

    if not shader then
        shader = mge.shaders.find({ name = SHADER_NAME })

        if not shader then
            shader = mge.shaders.load({ name = SHADER_NAME })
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

local function getWetStrength(weather)
    if not weather then
        return 0.0
    end

    local range = PARTICLE_RANGES[weather.name]
    if not range then
        return 0.0
    end

    local particles = weather.maxParticles
    if type(particles) ~= "number" then
        return MINIMUM_WET_STRENGTH
    end

    local normalized = clamp(
        (particles - range.minimum) / (range.maximum - range.minimum),
        0.0,
        1.0
    )

    return MINIMUM_WET_STRENGTH
        + (1.0 - MINIMUM_WET_STRENGTH) * normalized
end

local function getFogginess(weather)
    if not weather then
        return 0.0
    end

    return FOGGINESS_BY_WEATHER[weather.name] or 0.0
end

local function getWindSpeed(weather)
    if not weather then
        return 0.0
    end

    return math.abs(weather.windSpeed or 0.0)
end

function rainbows.init()
    weatherController = tes3.worldController.weatherController
    shader = nil
    lastWritten = {}

    lastWetDroplets = 0.0
    lastWetWindSpeed = 0.0
    postRainElapsed = POST_RAIN_FADE_SECONDS

    if not getShader() then
        debugLog(string.format(
            "rainbows service: unable to load MGE XE shader '%s'.",
            SHADER_NAME
        ))
    else
        debugLog(string.format(
            "rainbows service: loaded and enabled shader '%s'.",
            SHADER_NAME
        ))
    end

    rainbows.update()
end

function rainbows.update(e)
    if not tes3.player then
        return
    end

    weatherController = weatherController
        or tes3.worldController.weatherController

    if not weatherController then
        return
    end

    -- Use currentWeather, not nextWeather, so pending transitions
    -- do not activate wet-weather strength prematurely.
    local weather = weatherController.currentWeather
    if not weather then
        return
    end

    local wetStrength = getWetStrength(weather)
    local wetWindSpeed = getWindSpeed(weather)

    local rainDroplets
    local rainWindSpeed

    if wetStrength > 0.0 then
        lastWetDroplets = wetStrength
        lastWetWindSpeed = wetWindSpeed
        postRainElapsed = 0.0

        rainDroplets = wetStrength
        rainWindSpeed = wetWindSpeed
    else
        local delta = (e and e.delta) or 0.0
        postRainElapsed = postRainElapsed + math.max(delta, 0.0)

        local fade = 1.0 - clamp(
            postRainElapsed / POST_RAIN_FADE_SECONDS,
            0.0,
            1.0
        )

        rainDroplets = lastWetDroplets * fade
        rainWindSpeed = lastWetWindSpeed * fade

        if fade <= 0.0 then
            lastWetDroplets = 0.0
            lastWetWindSpeed = 0.0
        end
    end

    local rainFogginess = getFogginess(weather)

    setShaderVariable("rainDroplets", clamp(rainDroplets, 0.0, 1.0))
    setShaderVariable("rainFogginess", clamp(rainFogginess, 0.0, 1.0))
    setShaderVariable("rainWindSpeed", math.max(rainWindSpeed, 0.0))
end

function rainbows.stop()
    -- Reset values and disable the shader while the service is stopped.
    if shader then
        local variables = shader.variables

        if variables and variables.rainDroplets == "f" then
            shader.rainDroplets = 0.0
        end
        if variables and variables.rainFogginess == "f" then
            shader.rainFogginess = 0.0
        end
        if variables and variables.rainWindSpeed == "f" then
            shader.rainWindSpeed = 0.0
        end

        shader.enabled = false
    end

    lastWetDroplets = 0.0
    lastWetWindSpeed = 0.0
    postRainElapsed = POST_RAIN_FADE_SECONDS

    shader = nil
    weatherController = nil
    lastWritten = {}

    debugLog("rainbows service stopped.")
end

return rainbows
