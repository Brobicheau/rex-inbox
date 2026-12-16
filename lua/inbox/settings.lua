local M = {}

local function home()
	return os.getenv("HOME") or ""
end

function M.defaults()
	local h = home()
	return {
		session_label = "inbox",
		bounds = { 0.1, 0.1, 0.8, 0.8 },
		key = "alt+i",
		state_dir = h .. "/.local/state/rex",
		rex_bin = h
			.. "/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex",
	}
end

local function fail(message)
	error("inbox: " .. message, 0)
end

local function check_bounds(bounds)
	if type(bounds) ~= "table" or #bounds ~= 4 then
		fail("bounds must be four numbers: x, y, w, h")
	end
	for _, n in ipairs(bounds) do
		if type(n) ~= "number" or n < 0 or n > 1 then
			fail("bounds values must be fractions between 0 and 1")
		end
	end
end

function M.load(opts)
	opts = opts or {}
	local settings = M.defaults()
	local known =
		{ session_label = "string", bounds = "table", key = "string", state_dir = "string", rex_bin = "string" }
	for name, value in pairs(opts) do
		if known[name] == nil then
			fail("unknown option " .. tostring(name))
		end
		if name == "key" and value == false then
			settings.key = false
		elseif type(value) ~= known[name] then
			fail(name .. " must be a " .. known[name])
		else
			settings[name] = value
		end
	end
	if settings.session_label == "" then
		fail("session_label must not be empty")
	end
	check_bounds(settings.bounds)
	return settings
end

function M.path_env()
	local h = home()
	return table.concat({
		h .. "/.local/bin",
		h .. "/.local/share/mise/shims",
		h .. "/.cargo/bin",
		"/opt/homebrew/bin",
		"/usr/local/bin",
		"/usr/bin",
		"/bin",
		"/usr/sbin",
		"/sbin",
	}, ":")
end

return M
