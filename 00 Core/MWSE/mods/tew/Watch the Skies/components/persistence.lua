-- Per-save storage shared by all services.
local persistence = {}

-- Looked up on every call, so it never points at a previously loaded save.
function persistence.get(serviceName)
	if not (serviceName and tes3.player and tes3.player.data) then return nil end
	local data = tes3.player.data
	data.wts = data.wts or {}
	data.wts[serviceName] = data.wts[serviceName] or {}
	return data.wts[serviceName]
end

-- Restore what this save had; roll fresh values only if it has nothing.
function persistence.sync(serviceName, service)
	local saved = persistence.get(serviceName)
	if not (saved and service) then return end
	if next(saved) then
		service.apply()
	else
		service.randomise(true)
	end
end

return persistence
