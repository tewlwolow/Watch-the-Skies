local diamondDust = {}

local common = require("tew.Watch the Skies.components.common")
local config = require("tew.Watch the Skies.config")
local debugLog = common.debugLog

local SHADER_NAME = "tew_diamonddust"

-- Seconds (roughly) for the dust to fade in or out.
local FADE_TIME = 6.0

-- Shader values at 100% in the MCM.
local BASE_BRIGHTNESS = 0.9
local BASE_PILLAR = 0.35

-- Testing
local FORCE_DUST = false

-- Regions cold enough for diamond dust. Add modded snow regions here.
local COLD_REGIONS = {
    ["Brodir Grove Region"] = true,
    ["Felsaad Coast Region"] = true,
    ["Hirstaang Forest Region"] = true,
    ["Isinfier Plains Region"] = true,
    ["Moesring Mountains Region"] = true,
    ["Thirsk Region"] = true,
}

local AMOUNT_BY_WEATHER = {
    [tes3.weather.clear] = 1.0,
    [tes3.weather.cloudy] = 0.6,
    [tes3.weather.foggy] = 0.5,
    [tes3.weather.snow] = 0.35,
}

local amount, target = 0.0, 0.0

local shader
local timer = 0.0

local function clamp(value, minimum, maximum)
    return math.max(minimum, math.min(maximum, value))
end

local function getShader()
    if not mge or not mge.shaders then
        return nil
    end
    if not shader then
        shader = mge.shaders.find({ name = SHADER_NAME })
            or mge.shaders.load({ name = SHADER_NAME })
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

local function updateTarget()
    setShaderVariable("dustBrightness", BASE_BRIGHTNESS * (config.diamondDustStrength or 100) / 100)
    setShaderVariable("sunPillarStrength", BASE_PILLAR * (config.diamondDustPillar or 100) / 100)

    -- Interiors are skipped by the shader, so keep the last value there.
    local cell = tes3.player.cell
    if cell and not cell.isInterior then
        local cold = cell.region and COLD_REGIONS[cell.region.id]
        target = cold and getWeatherValue(AMOUNT_BY_WEATHER) * (0.6 + 0.4 * getNightFactor()) or 0.0
    end
    if FORCE_DUST then
        target = 1.0
    end
end

-- The shader is only switched on while there is something to draw.
local function apply()
    setShaderVariable("dustAmount", amount)
    shader.enabled = amount > 0.001
end

function diamondDust.init()
    shader = nil
    timer = 0.0
    amount, target = 0.0, 0.0
    if not getShader() then
        debugLog("Diamond dust: unable to find or load MGE XE shader.")
        return
    end
    shader.enabled = false
end

function diamondDust.onLoaded()
    if not tes3.player or not getShader() then return end
    target = 0.0
    updateTarget()
    -- No fade right after loading.
    amount = target
    apply()
end

function diamondDust.onEnterFrame(e)
    if not tes3.player or not shader then return end
    timer = timer + e.delta
    if timer >= 1.0 then
        timer = 0.0
        updateTarget()
    end

    if amount ~= target then
        amount = math.lerp(amount, target, math.min(1.0, e.delta / FADE_TIME))
        if math.abs(amount - target) < 0.001 then
            amount = target
        end
        apply()
    end
end

function diamondDust.stop()
    if shader then
        setShaderVariable("dustAmount", 0.0)
        shader.enabled = false
    end
    shader = nil
    amount, target = 0.0, 0.0
end

return diamondDust
