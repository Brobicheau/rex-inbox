---@meta
-- Type stubs for the Rex Lua API, for lua-language-server. Never loaded by Rex.
-- Source: https://www.superlogical.com/rex/docs/reference/lua.md and `rex api describe <method>`.

------------------------------------------------------------------------
-- Shared shapes
------------------------------------------------------------------------

---@alias RexBounds number[]|{x: number, y: number, w: number, h: number} [x, y, w, h] as fractions of the window

---@class RexContext
---@field session_id string?
---@field block_id string?
---@field client_id string?
---@field origin string? e.g. "timer"
---@field server string?

---@class RexBindingInfo
---@field key string
---@field mode string?
---@field action string?
---@field fn function?
---@field args table?
---@field source string

---@class RexModeInfo
---@field name string
---@field exclusive boolean
---@field source string

------------------------------------------------------------------------
-- Layout
------------------------------------------------------------------------

---@class RexTerminalOptions
---@field command string[]? Program and arguments. Without it an interactive shell starts.
---@field shell string? Shell to use; "none" starts `command` directly.
---@field cwd string? Working directory.
---@field initial_input string? Text typed into the terminal once it starts.
---@field exit {on_completion: boolean}? `{ on_completion = false }` keeps the terminal open after exit.

---@class RexBlockSpec
---@field flavor string e.g. "com.superlogical.terminal.shell"
---@field label string?
---@field title string?
---@field options RexTerminalOptions|table?

---Opaque layout node built by `rex.layout.*`.
---@class RexLayout

---@class RexLayoutApi
local layout = {}

---One block.
---@param spec RexBlockSpec
---@return RexLayout
function layout.block(spec) end

---Two layouts side by side. `ratio` is the share given to `a` (0 to 1).
---@param ratio number
---@param a RexLayout
---@param b RexLayout
---@return RexLayout
function layout.horizontal(ratio, a, b) end

---Two layouts stacked. `ratio` is the share given to `a` (0 to 1).
---@param ratio number
---@param a RexLayout
---@param b RexLayout
---@return RexLayout
function layout.vertical(ratio, a, b) end

------------------------------------------------------------------------
-- session.view result
------------------------------------------------------------------------

---@class RexViewBlock
---@field block_id string?
---@field creator_name string e.g. "com.superlogical.terminal"
---@field flavor string
---@field host_id string
---@field label string
---@field owner string?

---@class RexViewSplit
---@field direction "horizontal"|"vertical"
---@field ratio number
---@field split_id string?
---@field before RexViewLayoutNode
---@field after RexViewLayoutNode

---@class RexViewLayoutNode
---@field block_id string? Set only when `split` isn't.
---@field rect number[]
---@field split RexViewSplit?

---@class RexViewLayer
---@field layer_id string?
---@field kind "tiled"|"floating"
---@field state "minimized"? Left out for a normal layer.
---@field bounds number[]
---@field blocks RexViewBlock[]?
---@field layout RexViewLayoutNode?

---@class RexViewWindow
---@field window_id string?
---@field label string
---@field focused_block_id string?
---@field zoomed_block_id string?
---@field layers RexViewLayer[]?

---@class RexView
---@field session_id string?
---@field label string
---@field revision integer
---@field active_window_id string?
---@field windows RexViewWindow[]?

------------------------------------------------------------------------
-- session.* requests and results
------------------------------------------------------------------------

---@class RexSessionArgs
---@field session_id string? Filled in when left out.

---@class RexRevision
---@field revision integer

---@class RexBlockIdArgs: RexSessionArgs
---@field block_id string

---@class RexNewWindowArgs: RexSessionArgs
---@field layout RexLayout
---@field window_label string?
---@field focus boolean? Defaults to true.

---@class RexNewWindowResult: RexRevision
---@field window_id string
---@field block_ids string[]

---@class RexNewSplitArgs: RexSessionArgs
---@field direction "horizontal"|"vertical"
---@field side "before"|"after"
---@field layout RexLayout
---@field anchor_id string? Block or split to split. Don't send with window_id.
---@field window_id string? Splits that window's focused block. Don't send with anchor_id.
---@field ratio number? Share the before part gets (0 to 1). Defaults to 0.5.
---@field focus boolean?

---@class RexNewSplitResult: RexRevision
---@field anchor_id string
---@field block_ids string[]
---@field split_ids string[]

---@class RexNewLayerArgs: RexSessionArgs
---@field layout RexLayout
---@field window_id string? Defaults to the active window.
---@field bounds RexBounds?
---@field focus boolean?

---@class RexNewLayerResult: RexRevision
---@field layer_id string
---@field block_ids string[]

---@class RexSetLayerStateArgs: RexSessionArgs
---@field layer_id string
---@field state "normal"|"minimized"
---@field focus boolean? Also raise and focus the layer. Needs state = "normal".

---@class RexCloseLayerArgs: RexSessionArgs
---@field layer_id string

---@class RexCloseWindowArgs: RexSessionArgs
---@field window_id string

---@class RexSetBlockLabelArgs: RexSessionArgs
---@field block_id string
---@field label string? Up to 128 characters. Empty restores the default.

---@class RexDescribeBlockResult
---@field block table Includes `window_id`.
---@field api table Methods, events and actions the block provides.

---@class RexSessionApi
local session = {}

---@param args RexSessionArgs
---@return RexView? view, string? err
function session.view(args) end

---@param args RexSessionArgs
---@return table? result, string? err
function session.list_blocks(args) end

---@param args RexSessionArgs
---@return table? result, string? err
function session.list_clients(args) end

---@param args RexBlockIdArgs
---@return RexDescribeBlockResult? result, string? err
function session.describe_block(args) end

---@param args RexNewWindowArgs
---@return RexNewWindowResult? result, string? err
function session.new_window(args) end

---@param args RexNewSplitArgs
---@return RexNewSplitResult? result, string? err
function session.new_split(args) end

---@param args RexNewLayerArgs
---@return RexNewLayerResult? result, string? err
function session.new_layer(args) end

---@param args table
---@return table? result, string? err
function session.new_block(args) end

---@param args RexCloseWindowArgs
---@return RexRevision? result, string? err
function session.close_window(args) end

---@param args RexCloseLayerArgs
---@return RexRevision? result, string? err
function session.close_layer(args) end

---@param args table
---@return RexRevision? result, string? err
function session.move_block(args) end

---@param args table
---@return RexRevision? result, string? err
function session.swap_blocks(args) end

---@param args RexBlockIdArgs
---@return RexRevision? result, string? err
function session.detach_block(args) end

---@param args RexBlockIdArgs
---@return RexRevision? result, string? err
function session.float_block(args) end

---@param args table
---@return RexRevision? result, string? err
function session.zoom_block(args) end

---@param args table
---@return RexRevision? result, string? err
function session.resize_pane(args) end

---@param args table
---@return RexRevision? result, string? err
function session.resize_layer(args) end

---@param args table
---@return RexRevision? result, string? err
function session.raise_layer(args) end

---@param args table
---@return RexRevision? result, string? err
function session.lower_layer(args) end

---@param args table
---@return RexRevision? result, string? err
function session.move_window(args) end

---@param args RexBlockIdArgs
---@return RexRevision? result, string? err
function session.focus_block(args) end

---@param args RexCloseWindowArgs
---@return RexRevision? result, string? err
function session.focus_window(args) end

---@param args table
---@return RexRevision? result, string? err
function session.focus_direction(args) end

---@param args RexSessionArgs
---@return RexRevision? result, string? err
function session.focus_next_pane(args) end

---@param args RexSessionArgs
---@return RexRevision? result, string? err
function session.focus_previous_pane(args) end

---@param args RexSessionArgs
---@return RexRevision? result, string? err
function session.focus_next_window(args) end

---@param args RexSessionArgs
---@return RexRevision? result, string? err
function session.focus_previous_window(args) end

---@param args RexSessionArgs|{label: string}
---@return RexRevision? result, string? err
function session.set_label(args) end

---@param args RexSessionArgs|{window_id: string, label: string}
---@return RexRevision? result, string? err
function session.set_window_label(args) end

---@param args RexSetBlockLabelArgs
---@return RexRevision? result, string? err
function session.set_block_label(args) end

---@param args RexSetLayerStateArgs
---@return RexRevision? result, string? err
function session.set_layer_state(args) end

---Script only: change which session a script hears events from.
---@param args table
---@return table? result, string? err
function session.attach(args) end

---Script only.
---@param args table
---@return table? result, string? err
function session.detach(args) end

---@param args RexSessionArgs
---@return table? result, string? err
function session.help(args) end

------------------------------------------------------------------------
-- rex.block
------------------------------------------------------------------------

---@class RexTerminalPwd
---@field pwd string?

---@class RexTerminalProcess
---@field foreground {cwd: string?, [string]: any}?
---@field [string] any

---@class RexBlockApi
local block = {}

---Call a method on a block. `block_id` is filled in from the current block when left out.
---@overload fun(creator: "com.superlogical.terminal", method: "pwd", args?: table): RexTerminalPwd?, string?
---@overload fun(creator: "com.superlogical.terminal", method: "process", args?: table): RexTerminalProcess?, string?
---@overload fun(creator: "com.superlogical.terminal", method: "title", args?: table): {title: string}?, string?
---@param creator string Full creator name, e.g. "com.superlogical.terminal"
---@param method string
---@param args? table
---@return table? result, string? err
function block.call(creator, method, args) end

------------------------------------------------------------------------
-- rex.exec / rex.json / timers
------------------------------------------------------------------------

---@class RexExecOpts
---@field cwd string?
---@field env table<string, string|false>?
---@field clear_env boolean?
---@field stdin string|boolean?
---@field timeout number? Seconds until SIGTERM.
---@field stdout boolean|fun(chunk: string)?
---@field stderr boolean|fun(chunk: string)?
---@field text boolean?
---@field detach boolean? (exec.start only)

---@class RexExecResult
---@field code integer -1 if a signal ended the command.
---@field signal string?
---@field stdout string
---@field stderr string
---@field timed_out boolean
---@field ok boolean

---@class RexExecHandle
---@field pid integer
local handle = {}

---@param seconds? number
---@return RexExecResult? result, string? err
function handle:wait(seconds) end

---@param data string
---@return boolean? ok, string? err
function handle:write(data) end

function handle:close_stdin() end

---@param signal? string|integer
function handle:kill(signal) end

---@return boolean
function handle:running() end

---Callable: `rex.exec(argv, opts)` returns `result, err` (result is nil only when the command never ran).
---@class RexExec
---@overload fun(argv: string[], opts?: RexExecOpts): RexExecResult?, string?
local exec = {}

---@param argv string[]
---@param opts? RexExecOpts
---@return RexExecHandle? handle, string? err
function exec.start(argv, opts) end

---@class RexTimer
local timer = {}

function timer:cancel() end

---@return boolean
function timer:active() end

---@class RexJsonApi
local json = {}

---@param value any
---@param opts? {indent: boolean?}
---@return string? text, string? err
function json.encode(value, opts) end

---@param text string
---@return any? value, string? err
function json.decode(text) end

------------------------------------------------------------------------
-- Actions
------------------------------------------------------------------------

---@class RexActionSpec
---@field name string Lowercase letters, digits and underscores.
---@field title string Shown in the command palette.
---@field run fun(ctx: RexContext, args: table<string, any>): any
---@field description string?
---@field category string? Defaults to "Actions".
---@field keywords string?
---@field args table<string, string>|table? Types: string, number, integer, boolean, object, array, any. Trailing `?` marks optional.
---@field repeats boolean?

---@class RexHostSpec
---@field label string
---@field endpoints string[]?
---@field endpoint string?
---@field id string?
---@field icon string?

------------------------------------------------------------------------
-- rex.ui (inside an action's `run`, called directly; not via pcall or rex.invoke)
------------------------------------------------------------------------

---@alias RexUiIcon "document"|"folder"|"branch"|"terminal"|"code"|"server"|"database"|"package"|"globe"|"link"|"person"|"tag"|"clock"|"star"|"gear"|"plus"

---@alias RexUiReason "cancelled"|"timeout"|"no_client"|"unsupported"|"busy"|"failed"

---@class RexUiInputSpec
---@field title string
---@field placeholder string?
---@field value string?
---@field confirm string? Label of the row that submits.
---@field timeout number? Seconds to wait; default 300, at most 3600.

---@class RexUiPickItem
---@field id string Returned when chosen; unique within the list.
---@field title string? Defaults to `id`.
---@field subtitle string?
---@field icon RexUiIcon?
---@field detail string? Short text at the far end of the row.
---@field selected boolean? Starts ticked; only with `multiple`.

---@class RexUiPickSpec: RexUiInputSpec
---@field items (RexUiPickItem|string)[] At most 2,000.
---@field multiple boolean? Result is a list of ids, in the order of `items`.
---@field allow_other boolean? Typed text comes back as `{ text = "..." }`. Not with `multiple`.

---@class RexUi
local ui = {}

---@param spec RexUiInputSpec
---@return string? text, RexUiReason? reason, string? detail
function ui.input(spec) end

---@param spec RexUiPickSpec
---@return string|string[]|{text: string}? choice, RexUiReason? reason, string? detail
function ui.pick(spec) end

------------------------------------------------------------------------
-- The rex global
------------------------------------------------------------------------

---@class RexRemote
---@field session RexSessionApi
---@field block RexBlockApi
local remote = {}

---@param method string
---@param args? table
---@return table? result, string? err
function remote.call(method, args) end

---@class Rex: RexRemote
---@field layout RexLayoutApi
---@field exec RexExec
---@field json RexJsonApi
---@field args table<string, any> Script only (`rex do`).
---@field session_id string Script only.
---@field block_id string? Script only.
---@field client {queue: fun(name: string, args?: table)} `queue` asks the client to perform one of its own actions, e.g. "pane.zoom".
---@field ui RexUi
rex = {}

---Bind a key to an action name.
---@overload fun(key: string, fn: fun(ctx: RexContext, ev: {keybinding: string, prefix: string[]?}): boolean?)
---@param key string
---@param action string
---@param args? table
function rex.bind(key, action, args) end

---@overload fun(key: string, target?: string|function): integer
---@overload fun(spec: {mode: string}): integer
---@param binding string|table
---@param target? string|function
---@return integer removed
function rex.unbind(binding, target) end

---@param name string
---@param options? {exclusive: boolean?}
function rex.mode(name, options) end

---@param filter? {key: string?, mode: string?, action: string?}
---@return RexBindingInfo[]
function rex.bindings(filter) end

---@return RexModeInfo[]
function rex.modes() end

---@param spec RexActionSpec
function rex.action(spec) end

---@param name string
---@param args? table
---@return any? result, string? err
function rex.invoke(name, args) end


---@param spec RexHostSpec
function rex.host(spec) end

---@return string[]
function rex.servers() end

---@param label string
---@return RexRemote
function rex.server(label) end

---Script only. Calls `fn(ctx, ev)` each time `event` happens.
---@param event string
---@param fn fun(ctx: RexContext, ev: table)
function rex.on(event, fn) end

---Script only. Blocks until `event` happens.
---@param event string
---@param filter? table|fun(ev: table, ctx: RexContext): boolean
---@param timeout? number
---@return table? ev, RexContext|string? ctx_or_err
function rex.wait(event, filter, timeout) end

---Script only.
---@param seconds number
function rex.sleep(seconds) end

---Script only. Ends the script; `rex do` exits with `code`.
---@param code? integer
function rex.stop(code) end

---Script only.
---@param seconds number
---@param fn fun(ctx: RexContext)
---@return RexTimer
function rex.after(seconds, fn) end

---Script only.
---@param seconds number
---@param fn fun(ctx: RexContext)
---@return RexTimer
function rex.every(seconds, fn) end

---@overload fun(message: string)
---@param level "debug"|"info"|"warn"|"error"
---@param message string
function rex.log(level, message) end
