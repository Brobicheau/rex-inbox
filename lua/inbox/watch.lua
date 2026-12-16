local source = debug.getinfo(1, "S").source:gsub("^@", "")
local config_dir = source:gsub("/inbox/watch%.lua$", "")
package.path = config_dir .. "/?.lua;" .. config_dir .. "/?/init.lua;" .. package.path

local model = require("inbox.model")
local rex_inbox = require("inbox.rex_inbox")

local INBOX_LABEL = tostring(rex.args.label or "inbox")
local SETTLE_SECONDS = 1.0
local CREATE_SECONDS = 0.2
local CATCH_UP_SECONDS = 30

local pending = {}
local closing = {}
local dismissed = {}
local labels = {}

local function log(message)
	print(os.date("%H:%M:%S") .. " " .. message)
end

local function guarded(name, fn)
	return function(...)
		local ok, err = pcall(fn, ...)
		if not ok then
			log(name .. " failed: " .. tostring(err))
		end
	end
end

local function inbox_session()
	return rex_inbox.find_session(INBOX_LABEL)
end

local function tabs_for_source(inbox, source_block)
	local found = {}
	for _, tab in ipairs(rex_inbox.entry_tabs(inbox)) do
		if tab.source_block == source_block then
			found[#found + 1] = tab
		end
	end
	return found
end

local function close_floats_for(key)
	for _, float in pairs(rex_inbox.find_floats()) do
		if float.key == key then
			closing[float.block_id] = true
			rex_inbox.close_block(float.session_id, float.block_id)
		end
	end
end

local function resolve_tab(inbox, tab)
	closing[tab.block_id] = true
	if tab.key then
		close_floats_for(tab.key)
	end
	rex_inbox.close_entry_tab(inbox, tab.window_id)
	log("resolved " .. tostring(tab.key or tab.title))
end

local function is_inbox_block(session_id, block_id)
	local blocks = rex_inbox.list_blocks(session_id)
	for _, block in ipairs(blocks or {}) do
		if block.block_id == block_id then
			return model.is_inbox_label(block.label)
		end
	end
	return false
end

local function reconcile_block(session_id, block_id)
	local inbox = inbox_session()
	if inbox == session_id then
		return
	end
	local status, record, oc = rex_inbox.status(session_id, block_id)
	if status == nil then
		dismissed[block_id] = nil
		if inbox then
			for _, tab in ipairs(tabs_for_source(inbox, block_id)) do
				resolve_tab(inbox, tab)
			end
		end
		return
	end
	if record == nil or is_inbox_block(session_id, block_id) then
		return
	end
	local stamp = record.updated_at
	if dismissed[block_id] == stamp then
		return
	end
	local key = model.key(oc, block_id)
	local cwd = rex_inbox.block_cwd(session_id, block_id)
	local ticket = model.ticket(rex_inbox.git_branch(cwd), record.title)
	local title = model.title(ticket, status, record)
	inbox = inbox or rex_inbox.ensure_session(INBOX_LABEL)
	local existing
	for _, tab in ipairs(tabs_for_source(inbox, block_id)) do
		if tab.key == key and existing == nil then
			existing = tab
		else
			resolve_tab(inbox, tab)
		end
	end
	if existing then
		if existing.title ~= title then
			rex_inbox.relabel_entry_tab(inbox, existing.window_id, title)
			log("updated " .. key .. ": " .. title)
		end
		return
	end
	rex_inbox.open_entry_tab(inbox, {
		key = key,
		title = title,
		source_block = block_id,
		oc_session = oc,
		cwd = cwd,
	})
	log("added " .. key .. ": " .. title)
end

local function schedule(session_id, block_id, delay)
	local previous = pending[block_id]
	if previous then
		previous:cancel()
	end
	pending[block_id] = rex.after(
		delay,
		guarded("reconcile", function()
			pending[block_id] = nil
			reconcile_block(session_id, block_id)
		end)
	)
end

local function on_status(ctx, ev)
	if ctx.block_id == nil or ctx.session_id == nil then
		return
	end
	local record = ev.record
	local delay = (record and model.classify(record)) and CREATE_SECONDS or SETTLE_SECONDS
	schedule(ctx.session_id, ctx.block_id, delay)
end

local function remember_labels()
	for _, s in ipairs(rex_inbox.sessions()) do
		for _, block in ipairs(rex_inbox.list_blocks(s.session_id) or {}) do
			if model.is_inbox_label(block.label) then
				labels[block.block_id] = block.label
			end
		end
	end
end

local function on_block_created(ctx, ev)
	if ev.block_id == nil or ctx.session_id == nil then
		return
	end
	local label = ev.label
	if label == nil then
		for _, block in ipairs(rex_inbox.list_blocks(ctx.session_id) or {}) do
			if block.block_id == ev.block_id then
				label = block.label
			end
		end
	end
	if model.is_inbox_label(label) then
		labels[ev.block_id] = label
	end
end

local function on_block_closed(ctx, ev)
	local block_id = ev.block_id
	if block_id == nil then
		return
	end
	local label = ev.label or labels[block_id]
	labels[block_id] = nil
	if closing[block_id] then
		closing[block_id] = nil
		return
	end
	local inbox = inbox_session()
	local float_key = model.float_key(label)
	if float_key then
		if inbox then
			for _, tab in ipairs(rex_inbox.entry_tabs(inbox)) do
				if tab.key == float_key then
					local status = rex_inbox.status(rex_inbox.owner_session(tab.source_block) or "", tab.source_block)
					if model.resolves(status or "done", status, true) then
						resolve_tab(inbox, tab)
					end
				end
			end
		end
		return
	end
	local decoded = model.decode_label(label)
	if decoded then
		close_floats_for(decoded.key)
		local source_session = rex_inbox.owner_session(decoded.source_block)
		if source_session then
			local _, record = rex_inbox.status(source_session, decoded.source_block)
			dismissed[decoded.source_block] = record and record.updated_at
		end
		log("dismissed " .. decoded.key)
		return
	end
	if inbox and not model.is_inbox_label(label) then
		for _, tab in ipairs(tabs_for_source(inbox, block_id)) do
			resolve_tab(inbox, tab)
		end
	end
end

local function catch_up()
	remember_labels()
	local inbox = inbox_session()
	local seen = {}
	if inbox then
		local live, stale = rex_inbox.entries(inbox)
		for _, tab in ipairs(stale) do
			resolve_tab(inbox, tab)
		end
		for _, entry in ipairs(live) do
			seen[entry.key] = true
		end
	end
	for _, s in ipairs(rex_inbox.sessions()) do
		if s.session_id ~= inbox then
			local blocks = rex_inbox.list_blocks(s.session_id)
			for _, block in ipairs(blocks or {}) do
				if block.creator_name == rex_inbox.TERMINAL and not model.is_inbox_label(block.label) then
					local status = rex_inbox.status(s.session_id, block.block_id)
					if status then
						pcall(reconcile_block, s.session_id, block.block_id)
					end
				end
			end
		end
	end
	if inbox then
		local live = rex_inbox.entries(inbox)
		seen = {}
		for _, entry in ipairs(live) do
			seen[entry.key] = true
		end
	end
	for _, float in pairs(rex_inbox.find_floats()) do
		if not seen[float.key] then
			closing[float.block_id] = true
			rex_inbox.close_block(float.session_id, float.block_id)
			log("closed orphan float " .. float.key)
		end
	end
end

rex.on("terminal.program_status_changed", guarded("status", on_status))
rex.on(
	"terminal.program_status_removed",
	guarded("status", function(ctx)
		if ctx.block_id and ctx.session_id then
			schedule(ctx.session_id, ctx.block_id, SETTLE_SECONDS)
		end
	end)
)
rex.on(
	"terminal.child_exited",
	guarded("exit", function(ctx)
		if ctx.block_id and ctx.session_id then
			schedule(ctx.session_id, ctx.block_id, SETTLE_SECONDS)
		end
	end)
)
rex.on("block_created", guarded("created", on_block_created))
rex.on("block_closed", guarded("closed", on_block_closed))

local guarded_catch_up = guarded("catch-up", catch_up)
rex.after(0.5, guarded_catch_up)
rex.every(CATCH_UP_SECONDS, guarded_catch_up)
log("inbox watcher started (session label " .. INBOX_LABEL .. ")")
