local defaults = require("tew.Watch the Skies.defaults")

-- deepcopy, so editing the config never changes the stored defaults
return mwse.loadConfig("Watch the Skies", table.deepcopy(defaults))
