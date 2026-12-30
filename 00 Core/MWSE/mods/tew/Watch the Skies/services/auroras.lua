local auroras = {}

local common = require("tew.Watch the Skies.components.common")
local config = require("tew.Watch the Skies.config")
local debugLog = common.debugLog
local shaderError = require("tew.Watch the Skies.components.shaderError")
local persistence = require("tew.Watch the Skies.components.persistence")

local SHADER_NAME = "tew_auroras"

--------------------------------------------------------------------------------------
-- Settings
--------------------------------------------------------------------------------------

-- Same latitude range as seasonalDaytime.
local SOUTH_Y = -400000
local NORTH_Y = 225000

-- Chance of an aurora on any given night, from the far south to the far north.
local CHANCE_SOUTH = 0.03
local CHANCE_NORTH = 0.85

-- A geomagnetic storm pushes the whole display "north" for one night.
local STORM_CHANCE = 0.07
local STORM_BOOST = 0.30

-- Testing: set to true to force an aurora, or give a latitude from 0 to 1.
local FORCE_AURORA = false
local FORCE_LATITUDE = nil
local FORCE_PALETTE = nil -- 0 to 9, see the list below
local FORCE_FORM = nil    -- 0 to 5, see the list below

-- Colour palettes, one picked each night. A higher weight means more common,
-- 0 disables a palette. The colours themselves are in the shader.
local PALETTES = {
    { index = 0, weight = 3 }, -- Classic green and violet
    { index = 1, weight = 2 }, -- Gong bronze
    { index = 2, weight = 1 }, -- Red Mountain
    { index = 3, weight = 2 }, -- Frangipani
    { index = 4, weight = 2 }, -- Sea of Ghosts
    { index = 5, weight = 2 }, -- Bitter Coast
    { index = 6, weight = 1 }, -- Five tones
    { index = 7, weight = 2 }, -- Telvanni spores
    { index = 8, weight = 1 }, -- Daedric shrine
    { index = 9, weight = 2 }, -- Strider dusk
}

-- Curtain shapes. Each night moves through three of them. The columns are
-- weights for the evening, the middle of the night, a storm's middle of the
-- night, and the morning. The shapes themselves are in the shader.
local FORMS = {
    { index = 0, early = 4, weight = 1, storm = 0, late = 2 }, -- Quiet arc
    { index = 1, early = 2, weight = 3, storm = 2, late = 1 }, -- Drapery
    { index = 2, early = 0, weight = 2, storm = 3, late = 0 }, -- Great swirl
    { index = 3, early = 0, weight = 1, storm = 1, late = 4 }, -- Broken pillars
    { index = 4, early = 2, weight = 2, storm = 1, late = 1 }, -- Twin bands
    { index = 5, early = 0, weight = 1, storm = 3, late = 0 }, -- Crown
}

-- When the changes happen, as fractions of the night.
local FIRST_CHANGE = { 0.15, 0.35 }
local SECOND_CHANGE = { 0.65, 0.85 }

-- Movement speed, as a multiple of BASE_SPEED.
local CALM_SPEED_SOUTH = 0.55
local CALM_SPEED_NORTH = 0.65

-- Occasional outbursts in the north. Times are in real seconds.
local OUTBURST_GAP_MIN = 45
local OUTBURST_GAP_MAX = 150 -- try 5 and 10 to test
local OUTBURST_LENGTH_MIN = 12
local OUTBURST_LENGTH_MAX = 28
local OUTBURST_SPEED = 4.5 -- extra speed at the peak
local OUTBURST_GLOW = 0.20 -- extra brightness at the peak

-- Seconds (roughly) for changes to fade in.
local FADE_TIME = 6.0

-- Must match the speed you like in the shader.
local BASE_SPEED = 0.035

local OPACITY_BY_WEATHER = {
    [tes3.weather.clear] = 1.0,
    [tes3.weather.cloudy] = 0.65,
    [tes3.weather.foggy] = 0.35,
}

-- Rain opacity is determined by weather.glareView.
local RAIN_MIN_OPACITY = 0.0
local RAIN_MAX_OPACITY = 0.75

--------------------------------------------------------------------------------------
-- State
--------------------------------------------------------------------------------------

local shader
local weatherController
local lastWritten = {}
local current = {}
local target = {}
local latitude = 0.5
local phase = 0.0
local sinceUpdate = 0.0
local outburst = {}


local function clamp(value, minimum, maximum)
    return math.max(minimum, math.min(maximum, value))
end

local function lerp(a, b, t)
    return a + (b - a) * t
end

local function scheduleOutburst()
    outburst = {
        wait = math.random(OUTBURST_GAP_MIN, OUTBURST_GAP_MAX),
        time = 0.0,
        length = math.random(OUTBURST_LENGTH_MIN, OUTBURST_LENGTH_MAX),
        power = lerp(0.5, 1.0, math.random()),
    }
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

local function getWeatherOpacity(weather)
    if not weather then
        return 0.0
    end

    local opacity = OPACITY_BY_WEATHER[weather.index]
    if opacity then
        return opacity
    end

    if weather.index == tes3.weather.rain then
        local glareView = clamp(weather.glareView or 0.0, 0.0, 1.0)
        return lerp(RAIN_MIN_OPACITY, RAIN_MAX_OPACITY, glareView)
    end

    return 0.0
end

-- 0 = far south, 1 = far north. Interiors keep the last exterior value.
local function updateLatitude()
    local cell = tes3.player.cell
    if cell and not cell.isInterior then
        latitude = clamp((tes3.player.position.y - SOUTH_Y) / (NORTH_Y - SOUTH_Y), 0.0, 1.0)
    end
    return FORCE_LATITUDE or latitude
end

local function pickWeighted(list, key)
    local total = 0
    for _, entry in ipairs(list) do
        total = total + entry[key]
    end

    local roll = math.random() * total
    for _, entry in ipairs(list) do
        roll = roll - entry[key]
        if roll < 0 then
            return entry.index
        end
    end

    return list[1].index
end

-- One set of dice per night (noon to noon), stored in the save.
local function getNight()
    local wc = tes3.worldController
    if not wc then return nil end
    local night = math.floor((wc.daysPassed.value * 24 + wc.hour.value - 12) / 24)
    local saved = persistence.get("auroras")
    if not saved then return nil end

    if saved.night ~= night then
        saved.night = night
        saved.roll = math.random()
        saved.power = lerp(0.75, 1.15, math.random())
        saved.storm = math.random() < STORM_CHANCE
        saved.palette = nil
        saved.form = nil
        saved.earlyForm = nil
        debugLog(string.format("Auroras: new night, roll %.2f, power %.2f, storm %s.",
            saved.roll, saved.power, tostring(saved.storm)))
    end

    -- Also covers nights saved before palettes existed.
    if not saved.palette then
        saved.palette = pickWeighted(PALETTES, "weight")
        debugLog("Auroras: palette " .. saved.palette .. ".")
    end

    -- Also covers nights saved before shapes existed or could change.
    if not saved.earlyForm then
        saved.form = saved.form or pickWeighted(FORMS, saved.storm and "storm" or "weight")
        saved.earlyForm = pickWeighted(FORMS, "early")
        saved.lateForm = pickWeighted(FORMS, "late")
        saved.seed = saved.seed or math.random(0, 999)
        debugLog(string.format("Auroras: forms %d, %d, %d, seed %d.",
            saved.earlyForm, saved.form, saved.lateForm, saved.seed))
    end

    return saved
end

-- 0 in daylight, 1 at night, with a one hour fade at each end.
-- Reads the current hours, so seasonalDaytime changes are followed.
local function getNightFactor()
    local wc = tes3.worldController
    local weather = wc.weatherController
    local nightStart = weather.sunsetHour + weather.sunsetDuration
    local nightLength = (weather.sunriseHour - nightStart) % 24
    local elapsed = (wc.hour.value - nightStart) % 24

    if elapsed >= nightLength then
        return 0.0, 0.0
    end

    return clamp(math.min(elapsed, nightLength - elapsed), 0.0, 1.0),
        elapsed / nightLength
end

local function smoothRange(range, value)
    local t = clamp((value - range[1]) / (range[2] - range[1]), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)
end

-- Set directly: the blend is already smooth, and fading the indices
-- themselves would pass through other forms.
local function setForms(night, progress)
    local from, to, blend = night.earlyForm, night.form, smoothRange(FIRST_CHANGE, progress)
    if progress > 0.5 then
        from, to, blend = night.form, night.lateForm, smoothRange(SECOND_CHANGE, progress)
    end
    if FORCE_FORM then
        from, to, blend = FORCE_FORM, FORCE_FORM, 0.0
    end

    setShaderVariable("auroraForm", from)
    setShaderVariable("auroraNextForm", to)
    setShaderVariable("auroraFormMix", blend)
end

local function updateTargets()
    local night = getNight()
    if not night then return end
    local lat = updateLatitude()

    -- Set directly: fading between indices would flash other palettes.
    setShaderVariable("auroraPaletteIndex", FORCE_PALETTE or night.palette)
    setShaderVariable("auroraSeed", night.seed)

    if night.storm then
        lat = math.min(1.0, lat + STORM_BOOST)
    end

    -- The same roll is checked wherever you are, so travelling north
    -- can reveal an aurora and travelling south can lose it.
    local chance = lerp(CHANCE_SOUTH, CHANCE_NORTH, lat ^ 2.2)
    local frequency = (config.auroraFrequency or 100) / 100
    local active = FORCE_AURORA or night.roll < chance * frequency

    weatherController = weatherController or tes3.worldController.weatherController
    local weather = weatherController and weatherController.currentWeather

    -- Most of the change happens between mid-Vvardenfell and Solstheim.
    local north = clamp((lat - 0.35) / 0.60, 0.0, 1.0)

    local opacity = getWeatherOpacity(weather)
    -- Follow the clouds as the weather changes.
    local nextWeather = weatherController and weatherController.nextWeather
    if nextWeather then
        opacity = lerp(opacity, getWeatherOpacity(nextWeather),
            clamp(weatherController.transitionScalar, 0.0, 1.0))
    end

    local nightFactor, progress = getNightFactor()
    setForms(night, progress)

    target.auroraVisibility = active and opacity * nightFactor or 0.0
    target.auroraIntensity = lerp(0.75, 1.15, north) * night.power
        * (config.auroraStrength or 100) / 100
    target.auroraAmount = north
    -- Elevation of the curtains: low on the horizon in the south.
    target.auroraBottom = lerp(2.0, 21.0, north)
    target.auroraTop = lerp(28.0, 58.0, north)
    target.auroraRedShift = clamp(1.0 - north * 1.8, 0.0, 0.85)
    target.auroraDistortion = lerp(0.6, 1.3, north)
    target.auroraWeirdness = lerp(0.25, 1.35, north) * (night.storm and 1.3 or 1.0)
    target.activity = lerp(CALM_SPEED_SOUTH, CALM_SPEED_NORTH, north)
    -- Outbursts only happen from the middle latitudes up.
    target.surge = config.auroraOutbursts ~= false
        and clamp((north - 0.3) / 0.5, 0.0, 1.0) or 0.0
    target.storm = night.storm and 1.0 or 0.0
end

local function apply(blend)
    for name, value in pairs(target) do
        current[name] = lerp(current[name] or value, value, blend)
        -- Snap once close, so we stop writing tiny changes.
        if math.abs(current[name] - value) < 0.001 then
            current[name] = value
        end
        -- The others are only used here, not by the shader.
        if name:find("^aurora") then
            setShaderVariable(name, current[name])
        end
    end
end

local function onEnterFrame(e)
    if not tes3.player then
        return
    end

    sinceUpdate = sinceUpdate + e.delta
    if sinceUpdate >= 1.0 then
        sinceUpdate = 0.0
        updateTargets()
    end

    apply(math.min(1.0, e.delta / FADE_TIME))

    -- Storm nights count down twice as fast between outbursts.
    local envelope = 0.0
    if outburst.wait > 0 then
        outburst.wait = outburst.wait - e.delta * (1.0 + (current.storm or 0.0))
    else
        outburst.time = outburst.time + e.delta
        if outburst.time >= outburst.length then
            scheduleOutburst()
        else
            -- Smooth rise and fall.
            envelope = math.sin(math.pi * outburst.time / outburst.length) ^ 2
                * outburst.power * (current.surge or 0.0)
        end
    end

    if current.auroraIntensity then
        setShaderVariable("auroraIntensity",
            current.auroraIntensity * (1.0 + OUTBURST_GLOW * envelope))
    end

    -- Changing auroraSpeed directly would make the sky jump, so the
    -- extra (or reduced) movement is added up here instead.
    phase = phase + e.delta * BASE_SPEED * ((current.activity or 1.0) + OUTBURST_SPEED * envelope - 1.0)
    setShaderVariable("auroraPhase", phase)
    setShaderVariable("auroraSurge", envelope)
end

--------------------------------------------------------------------------------------

function auroras.init()
    weatherController = tes3.worldController.weatherController
    shader = nil
    lastWritten = {}
    current = {}
    target = {}
    sinceUpdate = 0.0
    scheduleOutburst()

    if not getShader() then
        debugLog("Auroras: unable to find or load MGE XE shader.")
        return
    end

    setShaderVariable("auroraSpeed", BASE_SPEED)

    if not event.isRegistered("enterFrame", onEnterFrame) then
        event.register("enterFrame", onEnterFrame)
    end

    auroras.update()
    debugLog("Auroras: shader loaded and enabled.")
end

function auroras.update()
    if not tes3.player then
        return
    end

    local first = next(current) == nil
    updateTargets()

    -- No fade right after loading.
    if first then
        apply(1.0)
    end
end

-- Don't fade in from whatever the previously loaded save was showing
function auroras.onLoaded()
    current = {}
    target = {}
    auroras.update()
end

function auroras.stop()
    if event.isRegistered("enterFrame", onEnterFrame) then
        event.unregister("enterFrame", onEnterFrame)
    end

    if shader then
        lastWritten = {}
        setShaderVariable("auroraVisibility", 0.0)
        shader.enabled = false
    end

    shader = nil
    weatherController = nil
    lastWritten = {}
    current = {}
    target = {}

    debugLog("Auroras: service stopped.")
end

return auroras
