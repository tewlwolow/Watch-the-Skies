local auroras = {}

local common = require("tew.Watch the Skies.components.common")
local debugLog = common.debugLog

local SHADER_NAME = "tew_auroras"

-- Aurora opacity by weather type.
local OPACITY_BY_WEATHER = {
    [tes3.weather.clear] = 1.0,
    [tes3.weather.cloudy] = 0.65,
    [tes3.weather.foggy] = 0.35,
}

-- Rain opacity is determined by weather.glareView.
local RAIN_MIN_OPACITY = 0.0
local RAIN_MAX_OPACITY = 0.75

local shader
local weatherController
local lastWritten = {}

local function clamp(value, minimum, maximum)
    return math.max(minimum, math.min(maximum, value))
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

local function getAuroraOpacity(weather)
    if not weather then
        return 0.0
    end

    local weatherIndex = weather.index

    -- Clear, cloudy and foggy weather.
    local opacity = OPACITY_BY_WEATHER[weatherIndex]

    if opacity ~= nil then
        return opacity
    end

    -- Rain: use glareView as the visibility factor.
    if weatherIndex == tes3.weather.rain then
        local glareView = clamp(weather.glareView or 0.0, 0.0, 1.0)

        return RAIN_MIN_OPACITY
            + glareView * (RAIN_MAX_OPACITY - RAIN_MIN_OPACITY)
    end

    -- All other weather types suppress auroras.
    return 0.0
end

function auroras.init()
    weatherController = tes3.worldController.weatherController

    shader = nil
    lastWritten = {}

    if not getShader() then
        debugLog("Auroras: unable to find or load MGE XE shader.")
        return
    end

    debugLog("Auroras: shader loaded and enabled.")

    auroras.update()
end

function auroras.update()
    if not tes3.player then
        return
    end

    weatherController = weatherController
        or tes3.worldController.weatherController

    if not weatherController then
        setShaderVariable("auroraVisibility", 0.0)
        return
    end

    -- Always use current weather, not nextWeather.
    local weather = weatherController.currentWeather

    local opacity = getAuroraOpacity(weather)

    setShaderVariable(
        "auroraVisibility",
        clamp(opacity, 0.0, 1.0)
    )
end

function auroras.stop()
    if shader then
        local variables = shader.variables

        if variables and variables.auroraVisibility == "f" then
            shader.auroraVisibility = 0.0
        end

        shader.enabled = false
    end

    shader = nil
    weatherController = nil
    lastWritten = {}

    debugLog("Auroras: service stopped.")
end

return auroras
