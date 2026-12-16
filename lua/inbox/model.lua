local M = {}

M.ORDER = { permission = 1, question = 2, auth = 3, error = 4, done = 5 }

local LABELS = { permission = "Permission", question = "Question", auth = "Auth", error = "Error", done = "Done" }
local MAX_LABEL = 128
local ELLIPSIS = "\226\128\166"
local LABEL_PREFIX = "inbox:"
local FLOAT_PREFIX = "inbox:float:"

function M.classify(record)
	if type(record) ~= "table" then
		return nil
	end
	if record.state == "blocked" then
		local kind = record.kind
		if kind == "permission" or kind == "question" or kind == "auth" then
			return kind
		end
		return "question"
	end
	if record.state == "error" or record.state == "done" then
		return record.state
	end
	return nil
end

function M.app(record)
	return record.effective_app or record.app or "unknown"
end

local function opencode_session(record)
	if M.app(record) ~= "opencode" or type(record.id) ~= "string" then
		return nil
	end
	return record.id:match("^ses_%w+$") and record.id or nil
end

function M.pick_record(records)
	local best, best_status, best_oc, best_rank
	for _, record in ipairs(records or {}) do
		local status = M.classify(record)
		if status then
			local oc = opencode_session(record)
			local rank = M.ORDER[status] * 2 + (oc and 0 or 1)
			if best_rank == nil or rank < best_rank then
				best, best_status, best_oc, best_rank = record, status, oc, rank
			end
		end
	end
	return best, best_status, best_oc
end

function M.key(oc_session, block_id)
	if oc_session then
		return "oc:" .. oc_session
	end
	return "blk:" .. block_id
end

local function find_ticket(text)
	local from = 1
	while true do
		local first, last = text:find("%u[%u%d]+%-%d+", from)
		if first == nil then
			return nil
		end
		local before = first > 1 and text:sub(first - 1, first - 1) or ""
		local after = text:sub(last + 1, last + 1)
		if not before:match("%w") and not after:match("%d") then
			return text:sub(first, last)
		end
		from = first + 1
	end
end

function M.ticket(branch, fallback)
	return find_ticket(branch or "") or find_ticket(fallback or "")
end

M.LIST_LABEL = "inbox:list"

local function truncate(text, limit)
	if #text <= limit then
		return text
	end
	local cut = limit - #ELLIPSIS
	while cut > 0 do
		local byte = text:byte(cut + 1)
		if byte and byte >= 0x80 and byte < 0xC0 then
			cut = cut - 1
		else
			break
		end
	end
	return text:sub(1, cut) .. ELLIPSIS
end

M.truncate = truncate

function M.title(ticket, status, record)
	local text = LABELS[status] or status
	local msg = record and record.msg
	if (type(msg) ~= "string" or msg == "") and record then
		msg = record.title
	end
	if type(msg) == "string" then
		msg = msg:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
		if msg ~= "" then
			text = text .. ": " .. msg
		end
	end
	if ticket then
		text = ticket .. " " .. text
	end
	return truncate(text, MAX_LABEL)
end

function M.status_label(status)
	return LABELS[status] or status
end

function M.sort(entries)
	local sorted = {}
	for i, entry in ipairs(entries) do
		sorted[i] = entry
	end
	table.sort(sorted, function(a, b)
		local ra, rb = M.ORDER[a.status] or 99, M.ORDER[b.status] or 99
		if ra ~= rb then
			return ra < rb
		end
		if a.position ~= b.position then
			return a.position < b.position
		end
		return a.key < b.key
	end)
	return sorted
end

function M.encode_label(key, source_block)
	return LABEL_PREFIX .. key .. "@" .. source_block
end

function M.decode_label(label)
	if type(label) ~= "string" or label:sub(1, #FLOAT_PREFIX) == FLOAT_PREFIX then
		return nil
	end
	local key, source_block = label:match("^inbox:([^@]+)@(.+)$")
	if key == nil then
		return nil
	end
	if not (key:match("^oc:ses_%w+$") or key:match("^blk:block:.+$")) then
		return nil
	end
	if not source_block:match("^block:.+$") then
		return nil
	end
	return { key = key, source_block = source_block }
end

function M.float_label(key)
	return FLOAT_PREFIX .. key
end

function M.float_key(label)
	if type(label) ~= "string" then
		return nil
	end
	return label:match("^inbox:float:(.+)$")
end

function M.is_list_label(label)
	return label == M.LIST_LABEL
end

function M.is_inbox_label(label)
	return type(label) == "string" and label:sub(1, #LABEL_PREFIX) == LABEL_PREFIX
end

function M.answers_in_source(status)
	return status == "permission" or status == "question" or status == "auth"
end

function M.resolves(status, new_status, float_closed)
	if float_closed then
		return status == "done" or status == "error"
	end
	return new_status == nil
end

local function days_from_civil(year, month, day)
	if month <= 2 then
		year = year - 1
	end
	local era = math.floor(year / 400)
	local yoe = year - era * 400
	local shifted = month > 2 and month - 3 or month + 9
	local doy = math.floor((153 * shifted + 2) / 5) + day - 1
	local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
	return era * 146097 + doe - 719468
end

function M.parse_time(text)
	if type(text) ~= "string" then
		return nil
	end
	local y, mo, d, h, mi, s, rest = text:match("^(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)(.*)$")
	if y == nil then
		return nil
	end
	local offset = 0
	local sign, oh, om = rest:match("([%+%-])(%d%d):(%d%d)$")
	if sign then
		offset = (tonumber(oh) * 3600 + tonumber(om) * 60) * (sign == "-" and -1 or 1)
	elseif not rest:match("Z$") then
		return nil
	end
	local days = days_from_civil(tonumber(y), tonumber(mo), tonumber(d))
	return days * 86400 + tonumber(h) * 3600 + tonumber(mi) * 60 + tonumber(s) - offset
end

function M.age(seconds)
	if seconds == nil then
		return ""
	end
	if seconds < 0 then
		seconds = 0
	end
	if seconds < 60 then
		return math.floor(seconds) .. "s"
	end
	if seconds < 3600 then
		return math.floor(seconds / 60) .. "m"
	end
	if seconds < 86400 then
		return math.floor(seconds / 3600) .. "h"
	end
	return math.floor(seconds / 86400) .. "d"
end

local MARKERS = { permission = "!", question = "?", auth = "!", error = "x", done = "+" }
local REPO_WIDTH = 14
local AGE_WIDTH = 4
local FIXED_WIDTH = 2 + 2 + REPO_WIDTH + 2 + AGE_WIDTH
local MIN_TITLE_WIDTH = 20

function M.list_rows(entries, asks)
	local rows = {}
	for _, entry in ipairs(entries) do
		rows[#rows + 1] = {
			key = entry.key,
			status = entry.status,
			position = entry.position,
			title = entry.title,
			repo = entry.repo,
			since = entry.since,
		}
	end
	for _, ask in ipairs(asks) do
		rows[#rows + 1] = {
			key = "ask:" .. ask.window_id,
			status = "question",
			position = ask.position,
			title = ask.title,
			repo = "Plannotator",
		}
	end
	return M.sort(rows)
end

local function display_length(text)
	local _, continuation = text:gsub("[\128-\191]", "")
	return #text - continuation
end

local function pad(text, width)
	return text .. string.rep(" ", math.max(width - display_length(text), 0))
end

function M.format_list(rows, now, width)
	width = width or 100
	local title_width = math.max(width - FIXED_WIDTH, MIN_TITLE_WIDTH)
	local lines = {}
	local header = "Inbox"
	if #rows > 0 then
		header = header .. "  " .. #rows .. " waiting"
	end
	lines[#lines + 1] = header
	lines[#lines + 1] = ""
	if #rows == 0 then
		lines[#lines + 1] = "Nothing needs your attention."
		return lines
	end
	for _, row in ipairs(rows) do
		local title = truncate(row.title or "", title_width)
		local repo = truncate(row.repo or "", REPO_WIDTH)
		local age = row.since and M.age(now - row.since) or ""
		lines[#lines + 1] = (MARKERS[row.status] or " ")
			.. " "
			.. pad(title, title_width)
			.. "  "
			.. pad(repo, REPO_WIDTH)
			.. "  "
			.. string.rep(" ", AGE_WIDTH - #age)
			.. age
	end
	return lines
end

return M
