local configPath = "Watch the Skies"
local config = require("tew.Watch the Skies.config")
local metadata = toml.loadMetadata("Watch the Skies")
local events = require("tew.Watch the Skies.components.events") -- contains services table
local common = require("tew.Watch the Skies.components.common")
local debugLog = common.debugLog

-- helper to register variables
local function registerVariable(id)
    return mwse.mcm.createTableVariable {
        id = id,
        table = config,
    }
end

-- create template
local template = mwse.mcm.createTemplate {
    name = metadata.package.name,
    headerImagePath = "\\Textures\\tew\\Watch the Skies\\WtS_logo.tga",
}

-- main page
local mainPage = template:createSideBarPage {
    label = "Main Settings",
    description = [[

A MWSE Lua-based weather overhaul for Morrowind. Makes weather more dynamic and immersive.

Features:
- Enable weather changes indoors
- Randomised cloud textures
- Dynamic weather timing
- Seasonal weather
- Dynamic daylight hours
- Particle & fog enhancements
- Rainbows, auroras, meteors and diamond dust
]],
}

-- =========================
-- Core Settings
-- =========================
mainPage:createCategory { label = "Core Settings:" }
mainPage:createYesNoButton {
    label = "Enable Watch the Skies?",
    description = "Turns the 'Watch the Skies' mod on or off. Disabling will revert to default game weather and sky behavior.",
    variable = registerVariable("modEnabled"),
}
mainPage:createYesNoButton {
    label = "Enable debug mode?",
    description = "Activates detailed logging for troubleshooting. Requires restart.",
    variable = registerVariable("debugLogOn"),
    restartRequired = true,
}

-- =========================
-- Sky & Clouds
-- =========================
mainPage:createCategory { label = "Sky textures" }
mainPage:createYesNoButton {
    label = "Enable randomised cloud textures?",
    description = "Randomises cloud textures for a more varied and dynamic sky appearance.",
    variable = registerVariable("skyTexture"),
}
mainPage:createYesNoButton {
    label = "Use vanilla sky textures?",
    description = "Additionally use vanilla textures for more variation. Textures must be unpacked in the Data Files\\Textures folder.",
    variable = registerVariable("useVanillaSkyTextures"),
}
mainPage:createYesNoButton {
    label = "Enable variable rain textures?",
    description = "Uses a three-tiered system (light, medium, heavy) for rainy weather type based on max particles. Interops with AURA.\nVariable rain is dependent on sky texture randomisation option and will not work otherwise.\n\n!!! WARNING !!! This will temporarily overwrite your Weather Adjuster preset. Do not save the preset unless this option is off.",
    variable = registerVariable("variableRain"),
}

mainPage:createCategory { label = "Cloud speed" }
mainPage:createYesNoButton {
    label = "Enable randomised clouds speed?",
    description = "Varies the speed at which clouds move across the sky. Interops with AURA for wind sound effects.",
    variable = registerVariable("cloudSpeed"),
}
mainPage:createDropdown {
    label = "Cloud speed mode:",
    description = "Select cloud speed mode. 'Vanilla' keeps standard speed, 'Skies .iv' is faster and works with Skies .iv meshes.",
    options = {
        { label = "Vanilla",   value = 100 },
        { label = "Skies .iv", value = 500 },
    },
    variable = registerVariable("cloudSpeedMode"),
}

-- =========================
-- Weather Dynamics
-- =========================
mainPage:createCategory { label = "Weather dynamics:" }
mainPage:createYesNoButton {
    label = "Enable randomised hours between weather changes?",
    description = "Makes weather changes occur at random intervals for a more unpredictable environment.",
    variable = registerVariable("dynamicWeatherChanges"),
}
mainPage:createYesNoButton {
    label = "Enable weather changes in interiors?",
    description = "Allows interior areas to process weather changes. Best paired with AURA.",
    variable = registerVariable("interiorTransitions"),
}
mainPage:createYesNoButton {
    label = "Enable seasonal weather?",
    description = "Adjusts weather patterns according to the in-game season (month).",
    variable = registerVariable("seasonalWeather"),
}
mainPage:createYesNoButton {
    label = "Enable seasonal daytime hours?",
    description = "Changes the length of day/night to match the in-game season and latitude.",
    variable = registerVariable("seasonalDaytime"),
}

-- =========================
-- Particles & Fog
-- =========================
mainPage:createCategory { label = "Particles & fog:" }
mainPage:createYesNoButton {
    label = "Enable randomised max particles?",
    description = "Randomises the maximum number of weather particles.",
    variable = registerVariable("particleAmount"),
}
mainPage:createYesNoButton {
    label = "Enable randomised rain and snow particle meshes?",
    description = "Randomises the shapes of rain and snow particles for visual variety.",
    variable = registerVariable("particleMesh"),
}
mainPage:createYesNoButton {
    label = "Enable variable fog?",
    description = "Variable fog distance and offset per region and season in addition to weather.",
    variable = registerVariable("variableFog"),
}

-- =========================
-- Atmosphere
-- =========================

mainPage:createCategory { label = "Atmosphere:" }

mainPage:createYesNoButton {
    label = "Enable rainbows?",
    description = "Enables rainbows. Rain and thunderstorm particle amounts determine rainbow strength. Residual wetness fades after rainfall.",
    variable = registerVariable("rainbows"),
}
mainPage:createSlider {
    label = "Rainbow duration after rain (game hours)",
    description = "How long a rainbow lingers once the rain stops, including the fade out. Set to 0 to remove it as soon as the rain ends. Default: 1.",
    min = 0, max = 6, step = 1, jump = 1,
    variable = registerVariable("rainbowDuration"),
}
mainPage:createSlider {
    label = "Rainbow brightness (%)",
    description = "Makes rainbows fainter or stronger. Default: 100.",
    min = 50, max = 150, step = 5, jump = 10,
    variable = registerVariable("rainbowStrength"),
}
mainPage:createSlider {
    label = "Unusual rainbows (%)",
    description = "Chance of a weird, broken or forked rainbow. Also affects how often regular rainbows get unusual colours. Set to 0 for ordinary rainbows only. Applies from the next rain. Default: 35.",
    min = 0, max = 100, step = 5, jump = 10,
    variable = registerVariable("rainbowUnusualChance"),
}

mainPage:createYesNoButton {
    label = "Enable auroras?",
    description = "Enables auroras during non-overcast weather at night.",
    variable = registerVariable("auroras"),
}
mainPage:createSlider {
    label = "Aurora frequency (%)",
    description = "How often auroras appear. 200 roughly doubles the chance, 0 turns them off. They remain more common in the north. Default: 100.",
    min = 0, max = 200, step = 10, jump = 20,
    variable = registerVariable("auroraFrequency"),
}
mainPage:createSlider {
    label = "Aurora brightness (%)",
    description = "Makes auroras fainter or stronger. Default: 100.",
    min = 50, max = 150, step = 5, jump = 10,
    variable = registerVariable("auroraStrength"),
}
mainPage:createYesNoButton {
    label = "Enable aurora outbursts?",
    description = "Occasional surges of faster, brighter movement in northern auroras.",
    variable = registerVariable("auroraOutbursts"),
}

mainPage:createYesNoButton {
    label = "Enable meteors?",
    description = "Shooting stars and the occasional fireball on clear nights, with rare meteor showers.",
    variable = registerVariable("meteors"),
}
mainPage:createSlider {
    label = "Meteor frequency (%)",
    description = "How often meteors appear, both on ordinary nights and during showers. 0 turns them off. Default: 100.",
    min = 0, max = 300, step = 10, jump = 50,
    variable = registerVariable("meteorFrequency"),
}
mainPage:createSlider {
    label = "Meteor shower chance (%)",
    description = "Chance that a given night has a meteor shower. Default: 7.",
    min = 0, max = 100, step = 1, jump = 10,
    variable = registerVariable("meteorShowerChance"),
}
mainPage:createSlider {
    label = "Meteor brightness (%)",
    description = "Makes meteors fainter or stronger. Default: 100.",
    min = 50, max = 150, step = 5, jump = 10,
    variable = registerVariable("meteorStrength"),
}
mainPage:createYesNoButton {
    label = "Enable diamond dust?",
    description = "Glinting ice crystals in the air in the cold regions of Solstheim.",
    variable = registerVariable("diamondDust"),
}
mainPage:createSlider {
    label = "Diamond dust brightness (%)",
    description = "Makes the ice crystals fainter or stronger. Default: 100.",
    min = 50, max = 200, step = 10, jump = 20,
    variable = registerVariable("diamondDustStrength"),
}
mainPage:createSlider {
    label = "Sun pillar brightness (%)",
    description = "Brightness of the column of light at sunrise and sunset where there is diamond dust. 0 turns it off. Default: 100.",
    min = 0, max = 200, step = 10, jump = 20,
    variable = registerVariable("diamondDustPillar"),
}

-- onClose: start/stop only changed services + handle vanilla textures
template.onClose = function()
    local oldConfig = mwse.loadConfig(configPath) or {}
    mwse.saveConfig(configPath, config)

    -- Handle overall mod disable
    if not config.modEnabled then
        debugLog("Mod disabled — stopping all services.")
        for _, service in pairs(events.services) do
            service.stop()
        end
        return
    end

    -- Handle mod re-enabled
    if not oldConfig.modEnabled and config.modEnabled then
        debugLog("Mod enabled — starting enabled services.")
        for serviceName, service in pairs(events.services) do
            if config[serviceName] then
                debugLog(string.format("Starting service: %s", serviceName))
                service.init()
            end
        end
        return
    end

    -- Handle individual service toggles
    for serviceName, service in pairs(events.services) do
        local oldEnabled = oldConfig[serviceName]
        local newEnabled = config[serviceName]

        if oldEnabled ~= newEnabled then
            if newEnabled then
                debugLog(string.format("Enabling service: %s", serviceName))
                service.init()
            else
                debugLog(string.format("Disabling service: %s", serviceName))
                service.stop()
            end
        end
    end

    -- Handle vanilla sky textures toggle dynamically
    if oldConfig.useVanillaSkyTextures ~= config.useVanillaSkyTextures then
        local skyTexture = require("tew.Watch the Skies.services.skyTexture")
        if config.useVanillaSkyTextures then
            debugLog("Vanilla sky textures enabled — adding to texture table.")
            skyTexture.addVanillaTextures()
        else
            debugLog("Vanilla sky textures disabled — removing from texture table.")
            skyTexture.removeVanillaTextures()
        end
    end

    -- Handle cloud speed toggle dynamically
    if oldConfig.cloudSpeedMode ~= config.cloudSpeedMode then
        local cloudSpeed = require("tew.Watch the Skies.services.cloudSpeed")
        if config.cloudSpeed then
            cloudSpeed.restoreDefaults()
            cloudSpeed.init()
            debugLog("Cloud speed changed to " .. config.cloudSpeedMode)
        end
    end
end

mwse.mcm.register(template)
