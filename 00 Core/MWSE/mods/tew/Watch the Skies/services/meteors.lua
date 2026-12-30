local meteors = {}

local common = require("tew.Watch the Skies.components.common")
local config = require("tew.Watch the Skies.config")
local debugLog = common.debugLog
local shaderError = require("tew.Watch the Skies.components.shaderError")
local persistence = require("tew.Watch the Skies.components.persistence")

local SHADER_NAME = "tew_meteors"

-- Chance of a meteor per shader slot and cycle, at 100% frequency.
local RATE_NORMAL = 0.08
local RATE_SHOWER = 0.70

-- Testing
local FORCE_SHOWER = false

local OPACITY_BY_WEATHER = {
    [tes3.weather.clear] = 1.0,
    [tes3.weather.cloudy] = 0.55,
    [tes3.weather.foggy] = 0.25,
}

local shader
local timer = 0.0

local function clamp(value, minimum, maximum)
    return math.max(minimum, math.min(maximum, value))
end

local function getShader()
    if not mge or not mge.shaders then
        shaderError.report(SHADER_NAME)
        return nil
    end
    if not shader then
        shader = mge.shaders.find({ name = SHADER_NAME })
            or mge.shaders.load({ name = SHADER_NAME })
    end

    if not shader then
        shaderError.report(SHADER_NAME)
    end
    return shader
end

local function setShaderVariable(name, value)
    if shader and shader.variables and shader.variables[name] == "f" then
        shader[name] = value
    end
end

-- Current weather, blended with the incoming one.
local function getWeatherValue(byWeather)
    local wc = tes3.worldController.weatherController
    if not wc or not wc.currentWeather then
        return 0.0
    end
    local value = byWeather[wc.currentWeather.index] or 0.0
    local nextWeather = wc.nextWeather
    if nextWeather then
        value = math.lerp(value, byWeather[nextWeather.index] or 0.0,
            clamp(wc.transitionScalar, 0.0, 1.0))
    end
    return value
end

-- 0 in daylight, 1 at night, with a one hour fade at each end.
local function getNightFactor()
    local wc = tes3.worldController.weatherController
    local nightStart = wc.sunsetHour + wc.sunsetDuration
    local nightLength = (wc.sunriseHour - nightStart) % 24
    local elapsed = (tes3.worldController.hour.value - nightStart) % 24
    if elapsed >= nightLength then
        return 0.0
    end
    return clamp(math.min(elapsed, nightLength - elapsed), 0.0, 1.0)
end

-- One set of dice per night (noon to noon), stored in the save.
local function getNight()
    local world = tes3.worldController
    local index = math.floor((world.daysPassed.value * 24 + world.hour.value - 12) / 24)
    local saved = persistence.get("meteors")
    if not saved then return nil end

    if saved.night ~= index then
        saved.night = index
        saved.roll = math.random()
        -- The point in the sky the night's meteors fly away from.
        saved.azimuth = math.random() * 2 * math.pi
        saved.elevation = math.lerp(0.4, 1.2, math.random())
        debugLog(string.format("Meteors: new night, roll %.2f.", saved.roll))
    end

    return saved
end

local function updateShader()
    local night = getNight()
    if not night then return end

    local shower = FORCE_SHOWER or night.roll < (config.meteorShowerChance or 7) / 100
    local frequency = (config.meteorFrequency or 100) / 100

    setShaderVariable("meteorRadiantAz", night.azimuth)
    setShaderVariable("meteorRadiantEl", night.elevation)
    setShaderVariable("meteorRate", clamp((shower and RATE_SHOWER or RATE_NORMAL) * frequency, 0.0, 1.0))
    setShaderVariable("meteorBrightness", (config.meteorStrength or 100) / 100)
    setShaderVariable("meteorMagic", (config.meteorMagicChance or 8) / 100)
    setShaderVariable("meteorVisibility", getNightFactor() * getWeatherValue(OPACITY_BY_WEATHER))
end

function meteors.init()
    shader = nil
    timer = 0.0
    if not getShader() then
        debugLog("Meteors: unable to find or load MGE XE shader.")
        return
    end
    shader.enabled = false
end

function meteors.onLoaded()
    if not tes3.player or not getShader() then return end
    updateShader()
    shader.enabled = true
end

function meteors.onEnterFrame(e)
    if not tes3.player or not shader then return end
    timer = timer + e.delta
    if timer >= 1.0 then
        timer = 0.0
        updateShader()
    end
end

function meteors.stop()
    if shader then
        setShaderVariable("meteorVisibility", 0.0)
        shader.enabled = false
    end
    shader = nil
end

return meteors
