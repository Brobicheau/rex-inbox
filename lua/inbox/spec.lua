local source = debug.getinfo(1, "S").source:gsub("^@", "")
local lua_dir = source:gsub("/inbox/spec%.lua$", "")
package.path = lua_dir .. "/?.lua;" .. package.path

local model = require("inbox.model")
local settings_mod = require("inbox.settings")

local stats = { passed = 0 }
local failed = {}

local function dump(value)
	if type(value) ~= "table" then
		return tostring(value)
	end
	local keys = {}
	for key in pairs(value) do
		keys[#keys + 1] = key
	end
	table.sort(keys, function(a, b)
		return tostring(a) < tostring(b)
	end)
	local parts = {}
	for _, key in ipairs(keys) do
		parts[#parts + 1] = tostring(key) .. "=" .. dump(value[key])
	end
	return "{" .. table.concat(parts, ",") .. "}"
end

local function eq(actual, expected, name)
	if dump(actual) == dump(expected) then
		stats.passed = stats.passed + 1
	else
		failed[#failed + 1] = name .. "\n    expected " .. dump(expected) .. "\n    actual   " .. dump(actual)
	end
end

local function raises(fn, needle, name)
	local ok, err = pcall(fn)
	if not ok and tostring(err):find(needle, 1, true) then
		stats.passed = stats.passed + 1
	else
		failed[#failed + 1] = name .. "\n    expected an error containing " .. needle .. ", got " .. tostring(err)
	end
end

eq(model.classify({ state = "idle" }), nil, "idle does not count")
eq(model.classify({ state = "working" }), nil, "working does not count")
eq(model.classify({ state = "mystery" }), nil, "unknown state does not count")
eq(model.classify(nil), nil, "nil record does not count")
eq(model.classify({ state = "blocked", kind = "permission" }), "permission", "blocked permission")
eq(model.classify({ state = "blocked", kind = "question" }), "question", "blocked question")
eq(model.classify({ state = "blocked", kind = "auth" }), "auth", "blocked auth")
eq(model.classify({ state = "blocked" }), "question", "blocked without kind is a question")
eq(model.classify({ state = "blocked", kind = "other" }), "question", "blocked with unknown kind is a question")
eq(model.classify({ state = "done" }), "done", "done counts")
eq(model.classify({ state = "error" }), "error", "error counts")

local root = { state = "working", app = "opencode", effective_app = "opencode" }
local child = {
	id = "ses_abc123",
	state = "blocked",
	kind = "permission",
	app = "opencode",
	effective_app = "opencode",
	msg = "run git push",
}
local picked, status, oc = model.pick_record({ root, child })
eq(picked, child, "pick_record takes the counted record")
eq(status, "permission", "pick_record reports its status")
eq(oc, "ses_abc123", "pick_record reports the opencode session")

local plain = { state = "blocked", kind = "question", app = "pi", effective_app = "pi", msg = "which db?" }
local _, plain_status, plain_oc = model.pick_record({ plain })
eq(plain_status, "question", "root record of a non-opencode agent")
eq(plain_oc, nil, "non-opencode agent has no opencode session")
eq(model.pick_record({ root }), nil, "nothing counts while working")
eq(model.pick_record({}), nil, "no records")

local urgent = { state = "blocked", kind = "permission", id = "ses_urgent1", effective_app = "opencode" }
local finished = { state = "done", effective_app = "opencode" }
local best = model.pick_record({ finished, urgent })
eq(best, urgent, "most urgent record wins")

local no_id = { state = "blocked", kind = "question", effective_app = "opencode" }
local with_id = { state = "blocked", kind = "question", effective_app = "opencode", id = "ses_xyz789" }
eq(select(3, model.pick_record({ no_id, with_id })), "ses_xyz789", "opencode id record preferred at equal urgency")
eq(
	select(3, model.pick_record({ { state = "blocked", kind = "question", effective_app = "pi", id = "ses_abc" } })),
	nil,
	"ses_ id from another app is ignored"
)

eq(model.key("ses_abc123", "block:1"), "oc:ses_abc123", "opencode key")
eq(model.key(nil, "block:1"), "blk:block:1", "block key")

eq(model.ticket("bryan/PROJ-123-fix", nil), "PROJ-123", "ticket from branch")
eq(model.ticket("main", "Fix AB-9 now"), "AB-9", "ticket falls back to title")
eq(model.ticket("feature/ABC-12", "XYZ-1 other"), "ABC-12", "branch wins over title")
eq(model.ticket("main", nil), nil, "no ticket")
eq(model.ticket("proj-123", nil), nil, "lowercase is not a ticket")
eq(model.ticket("releases/v1-2-3", nil), nil, "versions are not tickets")
eq(model.ticket("fooPROJ-123", nil), nil, "ticket needs a word boundary")
eq(model.ticket(nil, nil), nil, "nil inputs")

eq(
	model.title("PROJ-123", "permission", { msg = "run git push" }),
	"PROJ-123 Permission: run git push",
	"title with ticket"
)
eq(model.title(nil, "question", { msg = "which db?" }), "Question: which db?", "title without ticket")
eq(model.title(nil, "done", {}), "Done", "title without message")
eq(model.title(nil, "error", { msg = "  lots   of\tspace  " }), "Error: lots of space", "whitespace collapses")
eq(model.title(nil, "auth", { title = "login" }), "Auth: login", "record title stands in for a missing message")
local long = model.title("PROJ-123", "permission", { msg = string.rep("x", 400) })
eq(#long <= 128, true, "title fits the Rex label limit")
eq(long:sub(1, 20), "PROJ-123 Permission:", "truncated title keeps its prefix")
local wide = model.title(nil, "question", { msg = string.rep("\195\169", 200) })
eq(#wide <= 128, true, "multibyte title fits the label limit")
eq(wide:sub(-3), "\226\128\166", "multibyte title ends on an ellipsis")
local body = wide:sub(1, #wide - 3)
local _, leads = body:gsub("[\195-\244]", "")
local _, continuations = body:gsub("[\128-\191]", "")
eq(leads, continuations, "truncation never splits a character")
eq(leads > 0, true, "multibyte title keeps its characters")

local entries = {
	{ key = "a", status = "done", position = 1 },
	{ key = "b", status = "permission", position = 3 },
	{ key = "c", status = "permission", position = 2 },
	{ key = "d", status = "error", position = 4 },
	{ key = "e", status = "question", position = 5 },
	{ key = "f", status = "auth", position = 6 },
}
local order = {}
for _, entry in ipairs(model.sort(entries)) do
	order[#order + 1] = entry.key
end
eq(order, { "c", "b", "e", "f", "d", "a" }, "sort by urgency then tab position")
eq(entries[1].key, "a", "sort leaves its input alone")

local label = model.encode_label("oc:ses_abc123", "block:01a27f9f-d3ac")
eq(label, "inbox:oc:ses_abc123@block:01a27f9f-d3ac", "label encoding")
eq(
	model.decode_label(label),
	{ key = "oc:ses_abc123", source_block = "block:01a27f9f-d3ac" },
	"opencode label round trip"
)
local blk_label = model.encode_label("blk:block:abc", "block:abc")
eq(model.decode_label(blk_label), { key = "blk:block:abc", source_block = "block:abc" }, "block label round trip")
eq(model.decode_label("inbox:float:oc:ses_abc123"), nil, "float label is not an entry label")
eq(model.decode_label("shell"), nil, "plain label")
eq(model.decode_label(""), nil, "empty label")
eq(model.decode_label(nil), nil, "nil label")
eq(model.decode_label("inbox:garbage@block:1"), nil, "bad key")
eq(model.decode_label("inbox:oc:ses_abc@nope"), nil, "bad source block")
eq(
	#model.encode_label("oc:ses_" .. string.rep("a", 30), "block:01a27f9f-d3ac-7bdf-a64e-0aaba00f26df") <= 128,
	true,
	"label fits the Rex limit"
)

eq(model.float_label("oc:ses_abc"), "inbox:float:oc:ses_abc", "float label")
eq(model.float_key("inbox:float:oc:ses_abc"), "oc:ses_abc", "float key")
eq(model.float_key("inbox:oc:ses_abc@block:1"), nil, "entry label has no float key")
eq(model.float_key(nil), nil, "nil float key")
eq(model.is_inbox_label("inbox:float:x"), true, "float label is an inbox label")
eq(model.is_inbox_label("inbox:oc:ses_a@block:1"), true, "entry label is an inbox label")
eq(model.is_inbox_label("shell"), false, "shell is not an inbox label")

eq(model.resolves("permission", nil, false), true, "blocked entry resolves when the agent stops needing you")
eq(model.resolves("permission", "permission", false), false, "blocked entry stays while blocked")
eq(model.resolves("done", nil, false), true, "done entry resolves when the agent moves on")
eq(model.resolves("done", "done", true), true, "done entry resolves when its float closes")
eq(model.resolves("error", "error", true), true, "error entry resolves when its float closes")
eq(model.resolves("permission", "permission", true), false, "blocked entry survives its float closing")

eq(model.answers_in_source("permission"), true, "permission is answered in the source pane")
eq(model.answers_in_source("question"), true, "question is answered in the source pane")
eq(model.answers_in_source("auth"), true, "auth is answered in the source pane")
eq(model.answers_in_source("done"), false, "done is reviewed in a float")
eq(model.answers_in_source("error"), false, "error is reviewed in a float")

eq(model.is_list_label("inbox:list"), true, "list label")
eq(model.is_list_label("inbox:oc:ses_a@block:1"), false, "entry label is not the list")
eq(model.decode_label("inbox:list"), nil, "list label is not an entry label")
eq(model.is_inbox_label("inbox:list"), true, "list label is an inbox label")

eq(model.parse_time("2026-12-16T10:35:31.096268-05:00"), 1797435331, "parse offset time")
eq(model.parse_time("2026-12-16T15:35:31Z"), 1797435331, "parse UTC time")
eq(model.parse_time("2026-12-16T15:35:31+00:00"), 1797435331, "parse zero offset")
eq(model.parse_time("nope"), nil, "parse garbage")
eq(model.parse_time(nil), nil, "parse nil")
eq(model.parse_time("2026-12-16T15:35:31"), nil, "parse time without a zone")

eq(model.age(5), "5s", "age seconds")
eq(model.age(59.9), "59s", "age under a minute")
eq(model.age(60), "1m", "age minute")
eq(model.age(3599), "59m", "age under an hour")
eq(model.age(7200), "2h", "age hours")
eq(model.age(172800), "2d", "age days")
eq(model.age(-5), "0s", "negative age clamps")
eq(model.age(nil), "", "no age")

local rows = model.list_rows({
	{ key = "a", status = "done", position = 2, title = "Done: finished", repo = "api", since = 1000 },
	{ key = "b", status = "permission", position = 3, title = "Permission: push", repo = "web", since = 1000 },
}, {
	{ window_id = "window:1", title = "Which database?", position = 4 },
})
local order = {}
for _, row in ipairs(rows) do
	order[#order + 1] = row.key
end
eq(order, { "b", "ask:window:1", "a" }, "questions sort with entries by urgency")
eq(rows[2].repo, "Plannotator", "ask rows name Plannotator")

local lines = model.format_list(rows, 1060, 80)
eq(lines[1], "Inbox  3 waiting", "list header counts rows")
eq(lines[2], "", "list header gap")
eq(lines[3]:sub(1, 2), "! ", "permission marker")
eq(lines[4]:sub(1, 2), "? ", "question marker")
eq(lines[5]:sub(1, 2), "+ ", "done marker")
eq(lines[3]:sub(-2), "1m", "age shown on the right")
eq(#lines[3], #lines[5], "rows are aligned")
eq(model.format_list({}, 0, 80), { "Inbox", "", "Nothing needs your attention." }, "empty list")
local narrow = model.format_list({ { status = "done", title = string.rep("x", 300), repo = "r", since = 0 } }, 10, 60)
eq(#narrow[3] <= 60 + 4, true, "long title is cut to the width")
eq(narrow[3]:find("\226\128\166", 1, true) ~= nil, true, "cut title ends with an ellipsis")
local wide =
	model.format_list({ { status = "done", title = string.rep("\195\169", 300), repo = "r", since = 0 } }, 10, 60)
eq(wide[3]:sub(1, 2), "+ ", "multibyte title formats")

eq(
	model.sort({
		{ key = "ask:w", status = "question", position = 3, kind = "ask" },
		{ key = "oc:s", status = "permission", position = 2, kind = "agent" },
		{ key = "blk:b", status = "done", position = 1, kind = "agent" },
	})[2].key,
	"ask:w",
	"a question tab sorts between permissions and finished agents"
)

local defaults = settings_mod.load()
eq(defaults.session_label, "inbox", "default session label")
eq(defaults.key, "alt+i", "default key")
eq(settings_mod.load({ key = false }).key, false, "key can be disabled")
eq(settings_mod.load({ session_label = "x" }).session_label, "x", "session label override")
raises(function()
	settings_mod.load({ nope = 1 })
end, "unknown option", "unknown option rejected")
raises(function()
	settings_mod.load({ bounds = { 0, 0, 2, 1 } })
end, "fractions", "bounds outside the window rejected")
raises(function()
	settings_mod.load({ bounds = { 0, 0, 1 } })
end, "four numbers", "short bounds rejected")
raises(function()
	settings_mod.load({ session_label = "" })
end, "empty", "empty session label rejected")
raises(function()
	settings_mod.load({ key = 5 })
end, "must be a string", "non-string key rejected")

local total = stats.passed + #failed
if #failed > 0 then
	local report = table.concat(failed, "\n  ")
	if rex and rex.stop then
		print("FAILED " .. #failed .. " of " .. total .. "\n  " .. report)
		rex.stop(1)
	end
	error("FAILED " .. #failed .. " of " .. total .. "\n  " .. report, 0)
end
print("ok: " .. stats.passed .. " checks passed")
if rex and rex.stop then
	rex.stop(0)
end
