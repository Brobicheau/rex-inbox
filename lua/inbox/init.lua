local model = require("inbox.model")
local rex_inbox = require("inbox.rex_inbox")
local settings_mod = require("inbox.settings")

local M = {}

local ICONS = { permission = "person", question = "person", auth = "person", error = "gear", done = "star" }

local function basename(path)
	return path and path:match("([^/]+)/*$") or nil
end

local function load_entries(settings)
	local inbox = rex_inbox.find_session(settings.session_label)
	if inbox == nil then
		return {}, nil
	end
	return model.sort(rex_inbox.pending(inbox)), inbox
end

local function items_for(entries, lookup)
	local items = {}
	for _, entry in ipairs(entries) do
		lookup[entry.key] = entry
		local repo
		if entry.kind == "ask" then
			repo = "Plannotator"
		else
			repo = basename(rex_inbox.block_cwd(entry.source_session, entry.source_block))
		end
		items[#items + 1] = {
			id = entry.key,
			title = entry.title,
			subtitle = repo,
			detail = model.status_label(entry.status),
			icon = ICONS[entry.status],
		}
	end
	return items
end

local function pick_runner(settings)
	return function(ctx)
		rex_inbox.start_watcher(settings)
		local entries = load_entries(settings)
		if #entries == 0 then
			rex.ui.pick({ title = "Inbox", placeholder = "Nothing needs your attention", items = {} })
			return
		end
		local lookup = {}
		local id, why, detail = rex.ui.pick({
			title = "Inbox",
			placeholder = "Filter agents that need you",
			items = items_for(entries, lookup),
		})
		if id == nil then
			if why == "cancelled" then
				return
			end
			error("inbox: " .. tostring(why) .. (detail and (": " .. detail) or ""), 0)
		end
		local entry = lookup[id]
		if entry.kind ~= "ask" then
			entry.cwd = rex_inbox.block_cwd(entry.source_session, entry.source_block)
		end
		rex_inbox.show_entry(ctx, entry, settings.bounds)
	end
end

local function dismiss_runner(settings)
	return function()
		local all, inbox = load_entries(settings)
		local entries = {}
		for _, entry in ipairs(all) do
			if entry.kind ~= "ask" then
				entries[#entries + 1] = entry
			end
		end
		if #entries == 0 then
			return
		end
		local lookup = {}
		local chosen, why = rex.ui.pick({
			title = "Dismiss from inbox",
			placeholder = "Tick the entries to dismiss",
			multiple = true,
			confirm = "Dismiss",
			items = items_for(entries, lookup),
		})
		if chosen == nil then
			if why == "cancelled" then
				return
			end
			error("inbox: " .. tostring(why), 0)
		end
		if type(chosen) ~= "table" then
			return
		end
		for _, key in ipairs(chosen) do
			rex_inbox.close_entry_tab(inbox, lookup[key].inbox_window)
		end
	end
end

function M.setup(opts)
	local settings = settings_mod.load(opts)
	local started, err = pcall(rex_inbox.start_watcher, settings)
	if not started then
		rex.log("error", "inbox: could not start watcher: " .. tostring(err))
	end
	rex.action({
		name = "inbox_pick",
		title = "Open Inbox",
		description = "Pick an agent that needs your attention and float it over this tab.",
		keywords = "inbox agent attention opencode picker",
		run = pick_runner(settings),
	})
	rex.action({
		name = "inbox_dismiss",
		title = "Inbox: Dismiss Entries",
		description = "Remove entries from the inbox without answering the agents.",
		keywords = "inbox dismiss clear",
		run = dismiss_runner(settings),
	})
	rex.action({
		name = "inbox_restart",
		title = "Inbox: Restart Watcher",
		description = "Stop the inbox watcher and start a fresh one.",
		keywords = "inbox watcher restart",
		run = function()
			rex_inbox.stop_watcher(settings)
			rex.exec({ "/bin/sleep", "1" })
			rex_inbox.start_watcher(settings)
		end,
	})
	if settings.key then
		rex.bind(settings.key, "inbox_pick")
	end
	return "inbox_pick"
end

return M
