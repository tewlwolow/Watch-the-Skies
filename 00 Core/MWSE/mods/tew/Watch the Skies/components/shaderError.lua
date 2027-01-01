-- Tells the player when a shader can't be loaded.
local shaderError = {}

local reported = {} -- each shader is reported once per game session
local pending = {}
local queued = false

local function show()
    queued = false
    if #pending == 0 then return end

    tes3.messageBox({
        message = "Watch the Skies: could not load these shaders:\n\n"
            .. table.concat(pending, "\n")
            .. "\n\nCheck that the .fx files are in Data Files\\shaders\\XEshaders, "
            .. "that shaders are enabled in MGE XE, and inspect MGEXE.log for compile errors.",
        buttons = { "OK" },
    })
    pending = {}
end

-- One frame later, so that several failures share one box.
local function showSoon()
    timer.frame.delayOneFrame(show)
end

function shaderError.report(shaderName)
    if reported[shaderName] then return end
    reported[shaderName] = true
    table.insert(pending, shaderName .. ".fx")
    mwse.log("[Watch the Skies] Unable to find or load shader %s.", shaderName)

    if queued then return end
    queued = true

    if tes3.player then
        showSoon()
    else
        -- At the main menu: wait until a game is loaded.
        event.register("loaded", showSoon, { doOnce = true })
    end
end

return shaderError
