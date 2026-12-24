local rainbows = {}

local common = require("tew.Watch the Skies.components.common")
local debugLog = common.debugLog

local SHADER_NAME = "tew_rainbows"

-- After precipitation stops: hold at full strength, then fade.
-- Values are in in-game seconds.
local POST_RAIN_HOLD_GAME_SECONDS = 20 * 60
local POST_RAIN_FADE_GAME_SECONDS = 40 * 60

local UPDATE_INTERVAL = 1

local ASH_REGIONS = {
    ["Ashlands Region"] = 1.0,
    ["Red Mountain Region"] = 1.0,
}

-- Weather particle ranges.
-- Snow is intentionally excluded.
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

-- Fogbow tuning.
local FOGBOW_FOG_STRENGTH = 1.0

-- All shader variables controlled by this service.
local SHADER_VARIABLES = {
    "rainDroplets",
    "rainFogginess",
    "rainWindSpeed",
    "rainbowAshTint",
    "fogbowStrength",
}

local shader
local weatherController
local updateTimer

local lastWetDroplets = 0.0
local lastWetWindSpeed = 0.0
local lastWetTimestamp = nil

local lastRegionId = nil

local fogbowLogged = false

local lastWritten = {}

-- ============================================================
-- GENERAL HELPERS
-- ============================================================

local function clamp(value, minimum, maximum)
    return math.max(
        minimum,
        math.min(maximum, value)
    )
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
        }) or mge.shaders.load({
            name = SHADER_NAME,
        })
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

-- ============================================================
-- WEATHER
-- ============================================================

local function getWetStrength(weather)
    -- Only rain and thunderstorms contribute wetness.
    -- Snow is intentionally excluded.

    local range = PARTICLE_RANGES[weather.index]

    if not range then
        return 0.0
    end

    local particleCount = weather.maxParticles or 0

    if particleCount <= 0 then
        return 0.0
    end

    local normalized = clamp(
        (particleCount - range.minimum)
        / (range.maximum - range.minimum),
        0.0,
        1.0
    )

    return MINIMUM_WET_STRENGTH
        + normalized * (1.0 - MINIMUM_WET_STRENGTH)
end

local function getRegionId()
    local cell = tes3.player.cell
    local region = cell and cell.region

    if region then
        lastRegionId = region.id
    end

    return lastRegionId
end

-- ============================================================
-- FOGBOW
-- ============================================================

local function updateFogbow(weather)
    local strength = 0.0

    if weather.index == tes3.weather.foggy then
        strength = FOGBOW_FOG_STRENGTH
    end

    setShaderVariable(
        "fogbowStrength",
        strength
    )

    if strength > 0.0 and not fogbowLogged then
        fogbowLogged = true
        debugLog("Rainbows: fogbow active.")
    elseif strength <= 0.0 then
        fogbowLogged = false
    end
end

-- ============================================================
-- POST-RAIN FADE
-- ============================================================

local function resetFade()
    lastWetDroplets = 0.0
    lastWetWindSpeed = 0.0
    lastWetTimestamp = nil
end

-- ============================================================
-- TIMER
-- ============================================================

local function cancelTimer()
    if updateTimer then
        pcall(function()
            updateTimer:cancel()
        end)

        updateTimer = nil
    end
end

-- ============================================================
-- INITIALIZATION
-- ============================================================

function rainbows.init()
    weatherController = tes3.worldController.weatherController

    shader = nil
    lastWritten = {}
    lastRegionId = nil

    fogbowLogged = false

    resetFade()
    cancelTimer()

    if not getShader() then
        debugLog(
            "Rainbows: unable to find or load MGE XE shader."
        )

        return
    end

    debugLog(
        "Rainbows: shader loaded and enabled."
    )

    updateTimer = timer.start({
        type = timer.simulate,
        duration = UPDATE_INTERVAL,
        iterations = -1,

        callback = function()
            rainbows.update()
        end,
    })

    rainbows.update()
end

-- ============================================================
-- UPDATE
-- ============================================================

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

    local rainDroplets = 0.0
    local rainWindSpeed = 0.0

    if wetStrength > 0.0 then
        -- Active rain or thunderstorm.

        lastWetDroplets = wetStrength

        lastWetWindSpeed = math.abs(
            weather.windSpeed or 0.0
        )

        lastWetTimestamp = currentGameTime

        rainDroplets = lastWetDroplets
        rainWindSpeed = lastWetWindSpeed
    elseif lastWetTimestamp then
        -- No precipitation.
        -- Hold, then fade by elapsed in-game time.

        local elapsed = math.max(
            currentGameTime - lastWetTimestamp,
            0.0
        )

        local fade = 1.0 - clamp(
            (elapsed - POST_RAIN_HOLD_GAME_SECONDS)
            / POST_RAIN_FADE_GAME_SECONDS,
            0.0,
            1.0
        )

        if fade > 0.0 then
            rainDroplets = lastWetDroplets * fade
            rainWindSpeed = lastWetWindSpeed * fade
        else
            resetFade()
        end
    end

    -- Region tint.
    local regionId = getRegionId()

    setShaderVariable(
        "rainDroplets",
        clamp(rainDroplets, 0.0, 1.0)
    )

    setShaderVariable(
        "rainFogginess",
        FOGGINESS_BY_WEATHER[weather.index] or 0.0
    )

    setShaderVariable(
        "rainWindSpeed",
        rainWindSpeed
    )

    setShaderVariable(
        "rainbowAshTint",
        regionId and ASH_REGIONS[regionId] or 0.0
    )

    -- Independent atmospheric effect.
    updateFogbow(weather)
end

-- ============================================================
-- SHUTDOWN
-- ============================================================

function rainbows.stop()
    cancelTimer()

    if shader then
        local variables = shader.variables

        if variables then
            for _, name in ipairs(SHADER_VARIABLES) do
                if variables[name] == "f" then
                    shader[name] = 0.0
                end
            end
        end

        shader.enabled = false
    end

    resetFade()

    shader = nil
    weatherController = nil
    lastWritten = {}

    fogbowLogged = false

    debugLog("Rainbows: service stopped.")
end

return rainbows
