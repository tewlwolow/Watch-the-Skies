local rainbows = {}

local common = require("tew.Watch the Skies.components.common")
local config = require("tew.Watch the Skies.config")
local debugLog = common.debugLog
local shaderError = require("tew.Watch the Skies.components.shaderError")
local persistence = require("tew.Watch the Skies.components.persistence")

local RAINBOW_SHADER = "tew_rainbows" -- the only rainbow shader

-- After precipitation stops: hold at full strength, then fade.
-- The total duration (in-game hours) is set in the MCM.
-- This is the share of it spent at full strength; the rest is the fade.
local POST_RAIN_HOLD_SHARE = 1 / 3

local UPDATE_INTERVAL = 1

-- All bow type probabilities are configured here.
-- Keep the total chance at 1.0 (100%).
-- Adjust these values to change how often each type appears.
local BOW_TYPES = {
    {
        kind = "regular",
        chance = 0.65,
        weird = 0.0,
        broken = 0.0,
        forked = 0.0,
        intensity = 0.95,
        saturation = 0.7,
        brightness = 0.19,
        secondary = 0.12,
    },
    {
        kind = "weird",
        chance = 0.22,
        weird = 1.0,
        broken = 0.0,
        forked = 0.0,
        intensity = 0.90,
        saturation = 0.80,
        brightness = 0.19,
        secondary = 0.16,
    },
    {
        kind = "broken",
        chance = 0.06,
        weird = 0.0,
        broken = 1.0,
        forked = 0.0,
        intensity = 0.85,
        saturation = 0.81,
        brightness = 0.22,
        secondary = 0.04,
    },
    {
        kind = "forked",
        chance = 0.07,
        weird = 0.0,
        broken = 0.0,
        forked = 1.0,
        intensity = 0.88,
        saturation = 0.76,
        brightness = 0.20,
        secondary = 0.20,
    },
}

-- Chance for a regular bow to use one of the six unusual palettes.
local REGULAR_SPECIAL_PALETTE_CHANCE = 0.25

-- Optional testing override. Leave nil for random bow types.
-- Set to "regular", "weird", "broken" or "forked" to force a type.
local FORCE_KIND = nil

-- Palette colour stops, inner edge to outer edge.
-- Indices 0..5 retain the original FORCE_PALETTE meanings.
local PALETTES = {
    [0] = {
        { 0.75, 0.26, 1.00 }, { 0.31, 0.88, 1.00 }, { 0.65, 1.00, 0.24 },
        { 1.00, 0.65, 0.13 }, { 1.00, 0.18, 0.06 }, { 1.00, 0.04, 0.03 },
    }, -- alien natural
    [1] = {
        { 0.33, 0.20, 1.00 }, { 0.64, 0.19, 1.00 }, { 1.00, 0.21, 0.65 },
        { 1.00, 0.39, 0.39 }, { 1.00, 0.62, 0.25 }, { 1.00, 0.89, 0.42 },
    }, -- Azura's dusk
    [2] = {
        { 0.36, 0.40, 1.00 }, { 0.08, 0.69, 1.00 }, { 0.11, 1.00, 0.73 },
        { 0.69, 1.00, 0.56 }, { 1.00, 0.72, 0.13 }, { 1.00, 0.36, 0.09 },
    }, -- Dwemer
    [3] = {
        { 0.83, 0.06, 1.00 }, { 0.13, 0.20, 1.00 }, { 0.09, 1.00, 0.51 },
        { 0.79, 1.00, 0.03 }, { 1.00, 0.53, 0.02 }, { 1.00, 0.15, 0.08 },
    }, -- Bitter Coast
    [4] = {
        { 0.32, 0.26, 1.00 }, { 0.20, 0.62, 1.00 }, { 0.56, 1.00, 0.97 },
        { 1.00, 1.00, 0.80 }, { 0.76, 0.47, 1.00 }, { 1.00, 0.23, 0.47 },
    }, -- Ghostfence
    [5] = {
        { 1.00, 0.04, 0.03 }, { 1.00, 0.18, 0.06 }, { 1.00, 0.65, 0.13 },
        { 0.65, 1.00, 0.24 }, { 0.31, 0.88, 1.00 }, { 0.75, 0.26, 1.00 },
    }, -- inside out
}

local ORDINARY_PALETTE = {
    { 0.43, 0.11, 1.00 }, { 0.20, 0.47, 1.00 }, { 0.46, 1.00, 0.23 },
    { 1.00, 0.65, 0.03 }, { 1.00, 0.15, 0.02 }, { 1.00, 0.03, 0.01 },
}

local function getRandomPaletteIndex()
    return math.random(0, 5)
end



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

-- ============================================================
-- CONFIGURATION
-- ============================================================
local CONFIG = {
    -- Baseline values; setBowStyle() overrides the four style values per shower.

    -- Uncanny / Atmospheric controls
    uncannyFactor = 0.75,

    -- General
    rainbowIntensity = 1.02,
    rainbowSaturation = 0.67,
    rainbowBrightness = 0.18,

    -- Colour mood
    fogTintAmount = 0.25,
    ashTintAmount = 0.75,

    -- Physical Geometry
    violetAngle = 40.0,
    redAngle = 42.0,
    angularSoftness = 2.0,
    maxSunElevation = 42.0,
    sunElevationFade = 2.3,
    horizonCutoff = -10.0,
    horizonSoftness = 4.0,

    -- Weather
    requireWetWeather = true,
    minSunVisibility = 0.005,
    fullSunVisibility = 0.22,

    -- Occlusion
    rainbowSkyOnly = true,
    cloudContrast = 0.35,
    hazeStart = 6000.0,
    hazeFull = 40000.0,
    hazeAmount = 0.45,

    -- Atmosphere
    breakupEnabled = true,
    breakupAmount = 0.30,
    breakupScale = 3.0,
    breakupSpeed = 0.08,

    -- Secondary Bow
    secondaryEnabled = true,
    secondaryStrength = 0.12,
    secondaryRedAngle = 50.5,
    secondaryVioletAngle = 53.5,
    darkBandEnabled = true,
    darkBandStrength = 0.035,
    insideGlow = 0.025,
}

local shaders = {}
local variableTypes = {}
local initCount = 0
local weatherController
local updateTimer

local lastWetDroplets = 0.0
local lastWetTimestamp = nil

local lastRegionId = nil

local wasWet = false
local bow = { seed = 0.37, weird = 0.0, broken = 0.0, forked = 0.0, palette = -1, kind = "regular" }

local lastWritten = {}

-- ============================================================
-- GENERAL HELPERS
-- ============================================================

local function clamp(value, minimum, maximum)
    return math.max(minimum, math.min(maximum, value))
end

local function getGameTimeHours()
    return tes3.getSimulationTimestamp(true)
end

local function getShader(shaderName)
    if not mge or not mge.shaders then
        shaderError.report(shaderName)
        return nil
    end

    if not shaders[shaderName] then
        shaders[shaderName] = mge.shaders.find({ name = shaderName })
            or mge.shaders.load({ name = shaderName })
    end

    if not shaders[shaderName] then
        shaderError.report(shaderName)
    end

    return shaders[shaderName]
end

local function setEnabled(shaderName, enabled)
    local shader = getShader(shaderName)
    if shader and shader.enabled ~= enabled then
        shader.enabled = enabled
        debugLog(string.format("Rainbows: %s %s.", shaderName, enabled and "ON" or "OFF"))
    end
end

-- MWSE builds a new table every time `variables` is read, so read it once.
local function getVariableTypes(shaderName)
    if not variableTypes[shaderName] then
        local shader = getShader(shaderName)
        variableTypes[shaderName] = shader and shader.variables
    end
    return variableTypes[shaderName]
end

-- Writes to whichever of the two shaders has this variable.
local function writeVariable(shaderName, name, value)
    local types = getVariableTypes(shaderName)
    local varType = types and types[name]
    if varType ~= "f" and varType ~= "b" and varType ~= "3" then return end

    if varType == "3" then
        getShader(shaderName)[name] = value
        return
    end

    local written = lastWritten[shaderName]
    if not written then
        written = {}
        lastWritten[shaderName] = written
    end

    if written[name] ~= value then
        getShader(shaderName)[name] = value
        written[name] = value
    end
end

local function setShaderVariable(name, value)
    writeVariable(RAINBOW_SHADER, name, value)
end

local function setPaletteUniforms()
    local palette = bow.palette == -1 and ORDINARY_PALETTE or PALETTES[bow.palette]
    if not palette then return end

    for i = 1, 6 do
        local c = palette[i]
        setShaderVariable("palette" .. (i - 1), tes3vector3.new(c[1], c[2], c[3]))
    end
end

-- All bow types use the same shader. Lua changes only its exposed parameters.
local function setBowStyle()
    local style

    for _, definition in ipairs(BOW_TYPES) do
        if definition.kind == bow.kind then
            style = definition
            break
        end
    end

    style = style or BOW_TYPES[1]

    local brightness = (config.rainbowStrength or 100) / 100
    setShaderVariable("rainbowIntensity", style.intensity * brightness)
    setShaderVariable("rainbowSaturation", style.saturation)
    setShaderVariable("rainbowBrightness", style.brightness)
    setShaderVariable("secondaryStrength", style.secondary)
end

-- ============================================================
-- WEATHER
-- ============================================================

local function getWetStrength(weather)
    local range = PARTICLE_RANGES[weather.index]
    if not range then return 0.0 end

    local particleCount = weather.maxParticles or 0
    if particleCount <= 0 then return 0.0 end

    local normalized = clamp(
        (particleCount - range.minimum) / (range.maximum - range.minimum),
        0.0, 1.0
    )

    return MINIMUM_WET_STRENGTH + normalized * (1.0 - MINIMUM_WET_STRENGTH)
end

local function rollBow()
    local selected
    local unusualChance = (config.rainbowUnusualChance or 35) / 100
    -- Unusual colours on regular bows follow the same setting.
    local paletteChance = REGULAR_SPECIAL_PALETTE_CHANCE
        * unusualChance / (1.0 - BOW_TYPES[1].chance)

    if FORCE_KIND then
        for _, definition in ipairs(BOW_TYPES) do
            if definition.kind == FORCE_KIND then
                selected = definition
                break
            end
        end

        if not selected then
            debugLog("Rainbows: invalid FORCE_KIND; using random selection.")
        end
    end

    if not selected then
        -- The MCM sets how often a bow is unusual. The unusual types keep
        -- their proportions to each other, as given in BOW_TYPES.
        if math.random() < unusualChance then
            local regularChance = BOW_TYPES[1].chance
            local roll = math.random() * (1.0 - regularChance)
            local cumulative = 0.0

            for i = 2, #BOW_TYPES do
                selected = BOW_TYPES[i]
                cumulative = cumulative + selected.chance
                if roll <= cumulative then break end
            end
        end
    end

    -- Fallback protects against rounding errors or probabilities
    -- whose total is slightly below 1.0.
    selected = selected or BOW_TYPES[1]

    bow.seed = math.random()
    bow.kind = selected.kind
    bow.weird = selected.weird
    bow.broken = selected.broken
    bow.forked = selected.forked

    -- Special palettes are always available to unusual bows.
    -- Regular bows have a configurable chance of getting one too.
    local useSpecialPalette = bow.kind ~= "regular"
        or math.random() < paletteChance

    if useSpecialPalette then
        bow.palette = getRandomPaletteIndex()
    else
        bow.palette = -1
    end

    local saved = persistence.get("rainbows")
    if saved then saved.bow = table.copy(bow) end

    debugLog(string.format(
        "Rainbows: next bow is %s, seed %.3f, palette %s.",
        bow.kind,
        bow.seed,
        bow.palette == -1 and "ordinary" or tostring(bow.palette)
    ))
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
-- POST-RAIN FADE
-- ============================================================

local function resetFade()
    lastWetDroplets = 0.0
    lastWetTimestamp = nil
end

-- ============================================================
-- TIMER
-- ============================================================

local function cancelTimer()
    if updateTimer then
        pcall(function() updateTimer:cancel() end)
        updateTimer = nil
    end
end

-- ============================================================
-- INITIALIZATION
-- ============================================================

function rainbows.init()
    weatherController = tes3.worldController.weatherController
    shaders = {}
    variableTypes = {}
    lastWritten = {}
    lastRegionId = nil

    initCount = initCount + 1
    debugLog(string.format("Rainbows: init number %d.", initCount))

    resetFade()
    cancelTimer()

    wasWet = false

    if not getShader(RAINBOW_SHADER) then
        debugLog("Rainbows: unable to find or load an MGE XE shader.")
        return
    end

    setEnabled(RAINBOW_SHADER, false)
    debugLog("Rainbows: shaders loaded.")

    -- Apply static configuration values to the shader
    for key, value in pairs(CONFIG) do
        setShaderVariable(key, value)
    end

    setPaletteUniforms()
    setBowStyle()

    updateTimer = timer.start({
        type = timer.simulate,
        duration = UPDATE_INTERVAL,
        iterations = -1,
        callback = function()
            rainbows.update()
        end,
    })

    -- Enabled from the MCM mid-game
    if tes3.player then rainbows.onLoaded() end
end

-- ============================================================
-- UPDATE
-- ============================================================

function rainbows.update()
    if not tes3.player then return end

    weatherController = weatherController or tes3.worldController.weatherController
    if not weatherController then return end

    local weather = weatherController.currentWeather
    if not weather then return end

    local currentGameTime = getGameTimeHours()
    local wetStrength = getWetStrength(weather)

    local rainDroplets = 0.0

    if wetStrength > 0.0 and not wasWet then
        rollBow()
        setPaletteUniforms()
        setBowStyle()
    end
    wasWet = wetStrength > 0.0

    if wetStrength > 0.0 then
        lastWetDroplets = wetStrength
        lastWetTimestamp = currentGameTime

        rainDroplets = lastWetDroplets
    elseif lastWetTimestamp then
        local elapsed = math.max(currentGameTime - lastWetTimestamp, 0.0)
        local duration = config.rainbowDuration or 1
        local hold = duration * POST_RAIN_HOLD_SHARE
        local fade = 0.0

        if duration > 0 then
            fade = 1.0 - clamp((elapsed - hold) / (duration - hold), 0.0, 1.0)
        end

        if fade > 0.0 then
            rainDroplets = lastWetDroplets * fade
        else
            resetFade()
        end
    end

    local regionId = getRegionId()

    -- Reapplied so that MCM changes show without a new shower.
    setBowStyle()

    setShaderVariable("bowSeed", bow.seed)
    setShaderVariable("bowBroken", bow.broken)
    setShaderVariable("bowForked", bow.forked)
    setShaderVariable("bowWeird", bow.weird)

    -- The single shader handles every bow style; Lua supplies the style flags.
    local active = rainDroplets > 0.01
    setEnabled(RAINBOW_SHADER, active)

    setShaderVariable("rainDroplets", clamp(rainDroplets, 0.0, 1.0))
    setShaderVariable("rainFogginess", FOGGINESS_BY_WEATHER[weather.index] or 0.0)
    setShaderVariable("rainbowAshTint", regionId and config.ashRainbowRegions[regionId] and 1.0 or 0.0)

    local saved = persistence.get("rainbows")
    if saved then
        saved.wasWet = wasWet
        saved.lastWetDroplets = lastWetDroplets
        saved.lastWetTimestamp = lastWetTimestamp
        saved.lastRegionId = lastRegionId
    end
end

-- ============================================================
-- RESTORE
-- ============================================================

function rainbows.onLoaded()
    local saved = persistence.get("rainbows")
    if not saved then return end

    wasWet = saved.wasWet or false
    lastWetDroplets = saved.lastWetDroplets or 0.0
    lastWetTimestamp = saved.lastWetTimestamp
    lastRegionId = saved.lastRegionId

    if saved.bow then
        bow = table.copy(saved.bow)
    else
        rollBow()
    end

    setPaletteUniforms()
    setBowStyle()
    rainbows.update()
end

-- ============================================================
-- SHUTDOWN
-- ============================================================

function rainbows.stop()
    cancelTimer()

    setEnabled(RAINBOW_SHADER, false)

    resetFade()
    shaders = {}
    variableTypes = {}
    weatherController = nil
    lastWritten = {}

    debugLog("Rainbows: service stopped.")
end

return rainbows
