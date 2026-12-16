local model = require("inbox.model")
local settings_mod = require("inbox.settings")

local M = {}

local TERMINAL = "com.superlogical.terminal"
local SHELL = "com.superlogical.terminal.shell"
local MAX_LOG_BYTES = 1048576

function M.is_missing(err)
	return type(err) == "string" and (err:find("not_found", 1, true) ~= nil or err:find("not found", 1, true) ~= nil)
end

local function api(method, args)
	local res, err = rex.call(method, args)
	if res == nil and type(err) == "string" and err:find("not attached", 1, true) and args and args.session_id then
		local _, attach_err = rex.call("session.attach", { session_id = args.session_id })
		if attach_err ~= nil then
			return nil, attach_err
		end
		res, err = rex.call(method, args)
	end
	return res, err
end

local function must(method, args)
	local res, err = api(method, args)
	if res == nil then
		error("inbox: " .. method .. ": " .. tostring(err), 0)
	end
	return res
end

M.api = api
M.must = must

function M.sessions()
	local res, err = rex.call("session.list")
	if res == nil then
		error("inbox: session.list: " .. tostring(err), 0)
	end
	return res.sessions or {}
end

function M.find_session(label)
	for _, s in ipairs(M.sessions()) do
		if s.label == label then
			return s.session_id
		end
	end
end

function M.ensure_session(label)
	local existing = M.find_session(label)
	if existing then
		return existing
	end
	local created = must("session.create", { label = label })
	return created.session_id
end

function M.view(session_id)
	return api("session.view", { session_id = session_id })
end

function M.list_blocks(session_id)
	local res, err = api("session.list_blocks", { session_id = session_id })
	if res == nil then
		return nil, err
	end
	return res.blocks or {}
end

function M.owner_session(block_id)
	local res = rex.call("target.resolve", { queries = { block_id }, kinds = { "session" } })
	local first = res and res.results and res.results[1]
	if first and first.status == "resolved" and first.target then
		return first.target.session_id
	end
end

function M.records(session_id, block_id)
	local res, err = api("block.method", { session_id = session_id, block_id = block_id, method = "program_status" })
	if res == nil then
		return nil, err
	end
	return res.records or {}
end

function M.status(session_id, block_id)
	local records, err = M.records(session_id, block_id)
	if records == nil then
		return nil, nil, nil, err
	end
	local record, status, oc = model.pick_record(records)
	return status, record, oc
end

local function decode_pwd(pwd)
	local path = pwd:gsub("^file://[^/]*", "")
	return (path:gsub("%%(%x%x)", function(hex)
		return string.char(tonumber(hex, 16))
	end))
end

function M.block_cwd(session_id, block_id)
	local pwd = api("block.method", { session_id = session_id, block_id = block_id, method = "pwd" })
	if pwd and type(pwd.pwd) == "string" and pwd.pwd ~= "" then
		return decode_pwd(pwd.pwd)
	end
	local process = api("block.method", { session_id = session_id, block_id = block_id, method = "process" })
	if process and process.foreground and type(process.foreground.cwd) == "string" then
		return process.foreground.cwd
	end
end

function M.git_branch(cwd)
	if cwd == nil or cwd == "" then
		return nil
	end
	local r = rex.exec({ "/usr/bin/git", "-C", cwd, "branch", "--show-current" }, { timeout = 5 })
	if r == nil or not r.ok then
		return nil
	end
	local branch = r.stdout:gsub("%s+$", "")
	if branch == "" then
		return nil
	end
	return branch
end

local function opencode_command(oc_session)
	return { "/usr/bin/env", "PATH=" .. settings_mod.path_env(), "opencode", "-s", oc_session }
end

local function message_command(text)
	return { "/bin/sh", "-c", 'printf "%s\\n" "$1"; exec tail -f /dev/null', "sh", text }
end

local function entry_command(spec)
	if spec.oc_session then
		return opencode_command(spec.oc_session)
	end
	return message_command(spec.title)
end

function M.open_entry_tab(inbox_session, spec)
	local options = { shell = "none", command = entry_command(spec) }
	if spec.cwd then
		options.cwd = spec.cwd
	end
	local res = must("session.new_window", {
		session_id = inbox_session,
		window_label = spec.title,
		focus = false,
		layout = rex.layout.block({
			flavor = SHELL,
			label = model.encode_label(spec.key, spec.source_block),
			options = options,
		}),
	})
	return { window_id = res.window_id, block_id = res.block_ids and res.block_ids[1] }
end

function M.relabel_entry_tab(inbox_session, window_id, title)
	local _, err = api("session.set_window_label", { session_id = inbox_session, window_id = window_id, label = title })
	if err ~= nil then
		return false, err
	end
	return true
end

function M.close_entry_tab(inbox_session, window_id)
	local _, err = api("session.close_window", { session_id = inbox_session, window_id = window_id })
	if err ~= nil and not M.is_missing(err) then
		return false, err
	end
	return true
end

function M.close_block(session_id, block_id)
	local _, err = api("block.close", { session_id = session_id, block_id = block_id })
	if err ~= nil and not M.is_missing(err) then
		return false, err
	end
	return true
end

local function list_command()
	return { "/bin/sh", "-c", "stty -echo -icanon 2>/dev/null; printf '\\033[?25l'; exec cat" }
end

function M.find_list(inbox_session)
	local view = M.view(inbox_session)
	for position, window in ipairs(view and view.windows or {}) do
		for _, layer in ipairs(window.layers or {}) do
			for _, block in ipairs(layer.blocks or {}) do
				if model.is_list_label(block.label) then
					return { window_id = window.window_id, block_id = block.block_id, position = position }
				end
			end
		end
	end
end

function M.ensure_list(inbox_session)
	local found = M.find_list(inbox_session)
	if found then
		return found
	end
	local res = must("session.new_window", {
		session_id = inbox_session,
		window_label = "Inbox",
		focus = false,
		layout = rex.layout.block({
			flavor = SHELL,
			label = model.LIST_LABEL,
			options = { shell = "none", command = list_command() },
		}),
	})
	local window_id = res.window_id
	local first = must("session.view", { session_id = inbox_session }).windows or {}
	if first[1] and first[1].window_id ~= window_id then
		api("session.move_window", {
			session_id = inbox_session,
			window_id = window_id,
			before_window_id = first[1].window_id,
		})
	end
	return { window_id = window_id, block_id = res.block_ids and res.block_ids[1], position = 1 }
end

function M.list_size(block_id, session_id)
	local size = api("block.method", { session_id = session_id, block_id = block_id, method = "size" })
	return size and size.columns or 100
end

local CLEAR = "\27[H\27[2J\27[3J"

function M.draw_list(inbox_session, block_id, lines)
	local text = CLEAR .. table.concat(lines, "\n")
	local _, err = api("block.method", {
		session_id = inbox_session,
		block_id = block_id,
		method = "write",
		args = { data = text },
	})
	if err ~= nil and not M.is_missing(err) then
		return false, err
	end
	return true
end

function M.ask_tabs(inbox_session)
	local view = M.view(inbox_session)
	local asks = {}
	for position, window in ipairs(view and view.windows or {}) do
		local labelled = false
		local running = false
		for _, layer in ipairs(window.layers or {}) do
			for _, block in ipairs(layer.blocks or {}) do
				if model.is_inbox_label(block.label) then
					labelled = true
				end
				running = true
			end
		end
		if running and not labelled then
			asks[#asks + 1] = { window_id = window.window_id, title = window.label, position = position }
		end
	end
	return asks
end

function M.entry_tabs(inbox_session)
	local view = M.view(inbox_session)
	local tabs = {}
	if view == nil then
		return tabs
	end
	for position, window in ipairs(view.windows or {}) do
		for _, layer in ipairs(window.layers or {}) do
			for _, block in ipairs(layer.blocks or {}) do
				if model.is_inbox_label(block.label) and not model.is_list_label(block.label) then
					local decoded = model.decode_label(block.label)
					tabs[#tabs + 1] = {
						window_id = window.window_id,
						title = window.label,
						block_id = block.block_id,
						position = position,
						key = decoded and decoded.key,
						source_block = decoded and decoded.source_block,
						stray = decoded == nil,
					}
				end
			end
		end
	end
	return tabs
end

function M.entries(inbox_session)
	local live, stale = {}, {}
	for _, tab in ipairs(M.entry_tabs(inbox_session)) do
		if tab.stray then
			stale[#stale + 1] = tab
		else
			local source_session = M.owner_session(tab.source_block)
			local status, record
			if source_session then
				status, record = M.status(source_session, tab.source_block)
			end
			if status then
				live[#live + 1] = {
					repo = (M.block_cwd(source_session, tab.source_block) or ""):match("([^/]+)/*$"),
					since = record and model.parse_time(record.updated_at),
					key = tab.key,
					title = tab.title,
					status = status,
					position = tab.position,
					source_block = tab.source_block,
					source_session = source_session,
					oc_session = tab.key:match("^oc:(ses_%w+)$"),
					inbox_window = tab.window_id,
					inbox_block = tab.block_id,
				}
			else
				stale[#stale + 1] = tab
			end
		end
	end
	return live, stale
end

function M.pending(inbox_session)
	local entries = M.entries(inbox_session)
	for _, entry in ipairs(entries) do
		entry.kind = "agent"
	end
	for _, ask in ipairs(M.ask_tabs(inbox_session)) do
		entries[#entries + 1] = {
			kind = "ask",
			key = "ask:" .. ask.window_id,
			status = "question",
			title = ask.title,
			position = ask.position,
			inbox_session = inbox_session,
			inbox_window = ask.window_id,
		}
	end
	return entries
end

function M.show_ask(ctx, entry)
	must("session.focus_window", { session_id = entry.inbox_session, window_id = entry.inbox_window })
	rex.client.queue("session.select", { session_id = entry.inbox_session, window_id = entry.inbox_window })
end

function M.find_floats()
	local floats = {}
	for _, s in ipairs(M.sessions()) do
		local view = M.view(s.session_id)
		for _, window in ipairs(view and view.windows or {}) do
			for _, layer in ipairs(window.layers or {}) do
				if layer.kind == "floating" then
					for _, block in ipairs(layer.blocks or {}) do
						local key = model.float_key(block.label)
						if key then
							floats[block.block_id] = {
								key = key,
								session_id = s.session_id,
								window_id = window.window_id,
								layer_id = layer.layer_id,
								block_id = block.block_id,
								state = layer.state,
							}
						end
					end
				end
			end
		end
	end
	return floats
end

function M.focus_float(ctx, float)
	if float.state == "minimized" then
		must(
			"session.set_layer_state",
			{ session_id = float.session_id, layer_id = float.layer_id, state = "normal", focus = true }
		)
	else
		must("session.focus_block", { session_id = float.session_id, block_id = float.block_id })
	end
	if float.session_id ~= ctx.session_id then
		rex.client.queue("session.select", { session_id = float.session_id })
	end
end

function M.open_float(ctx, entry, bounds)
	local view = must("session.view", { session_id = ctx.session_id })
	local options = { shell = "none", command = opencode_command(entry.oc_session) }
	if entry.cwd then
		options.cwd = entry.cwd
	end
	must("session.new_layer", {
		session_id = ctx.session_id,
		window_id = view.active_window_id,
		bounds = bounds,
		focus = true,
		layout = rex.layout.block({
			flavor = SHELL,
			title = entry.title,
			label = model.float_label(entry.key),
			options = options,
		}),
	})
end

local function jump_to_source(ctx, entry)
	must("session.focus_block", { session_id = entry.source_session, block_id = entry.source_block })
	if entry.source_session ~= ctx.session_id then
		rex.client.queue("session.select", { session_id = entry.source_session })
	end
end

function M.show_entry(ctx, entry, bounds)
	if entry.kind == "ask" then
		return M.show_ask(ctx, entry)
	end
	if entry.oc_session == nil or model.answers_in_source(entry.status) then
		return jump_to_source(ctx, entry)
	end
	for _, float in pairs(M.find_floats()) do
		if float.key == entry.key then
			return M.focus_float(ctx, float)
		end
	end
	M.open_float(ctx, entry, bounds)
end

local function config_dir()
	local source = debug.getinfo(1, "S").source:gsub("^@", "")
	return (source:gsub("/inbox/[^/]+$", ""))
end

local function rotate_log(path)
	local file = io.open(path, "r")
	if file == nil then
		return
	end
	local size = file:seek("end")
	file:close()
	if size and size > MAX_LOG_BYTES then
		os.rename(path, path .. ".1")
	end
end

local LAUNCHER = [[
pidfile=$1
rex_bin=$2
watch=$3
label=$4
log=$5
if [ -f "$pidfile" ]; then
	old=$(cat "$pidfile" 2>/dev/null)
	if [ -n "$old" ] && kill -0 "$old" 2>/dev/null; then
		case "$(ps -p "$old" -o command= 2>/dev/null)" in
		*inbox/watch.lua*) exit 0 ;;
		esac
	fi
fi
echo $$ >"$pidfile"
exec "$rex_bin" do "$watch" --all "label=$label" >>"$log" 2>&1
]]

local STOPPER = [[
old=$(cat "$1" 2>/dev/null)
if [ -n "$old" ]; then
	case "$(ps -p "$old" -o command= 2>/dev/null)" in
	*inbox/watch.lua*) kill "$old" ;;
	esac
fi
rm -f "$1"
]]

local function pidfile(settings)
	return settings.state_dir .. "/inbox-watcher.pid"
end

function M.start_watcher(settings)
	rex.exec({ "/bin/mkdir", "-p", settings.state_dir })
	local log = settings.state_dir .. "/inbox-watcher.log"
	rotate_log(log)
	local handle, err = rex.exec.start({
		"/bin/sh",
		"-c",
		LAUNCHER,
		"inbox-launcher",
		pidfile(settings),
		settings.rex_bin,
		config_dir() .. "/inbox/watch.lua",
		settings.session_label,
		log,
	}, { detach = true, env = { PATH = settings_mod.path_env() } })
	if handle == nil then
		error("inbox: starting watcher: " .. tostring(err), 0)
	end
end

function M.stop_watcher(settings)
	rex.exec({ "/bin/sh", "-c", STOPPER, "inbox-stopper", pidfile(settings) }, { timeout = 5 })
end

M.TERMINAL = TERMINAL

return M
