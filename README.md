# rex-inbox

An agentic inbox for [Rex](https://www.superlogical.com/rex). When a coding agent in any Rex session needs you, a tab for it appears in a background `inbox` session. A picker lists them by urgency, and choosing one floats that agent over your current tab. The float closes by itself once the agent no longer needs you.

## Install

```sh
mise install
mise run install
```

`mise run install` symlinks `lua/inbox` into `~/.config/rex/inbox`, adds a marked block to `~/.config/rex/init.lua`, runs `rex config check`, and reloads Rex. It is safe to run again. `mise run status` shows what is installed, and `mise run uninstall` removes the link, the block, and the watcher.

Set `REX_CONFIG_DIR` to install somewhere other than `~/.config/rex`.

## Use

| Action | How |
|---|---|
| Open the picker | `alt+i`, or "Open Inbox" in the command palette. It lists waiting agents and open question tabs; choosing a question tab switches to it |
| Dismiss entries without answering | "Inbox: Dismiss Entries" in the command palette |
| Restart the watcher | "Inbox: Restart Watcher" in the command palette |

Entries are sorted permission, question, auth, error, done, and then oldest first.

An entry exists while its agent is `blocked`, `error`, or `done`, as reported through the [Program Status protocol](https://www.superlogical.com/rex/docs/build/program-status) (OSC 7501). The entry and its float go away when the agent leaves that state: you answered it, or it started working again. A `done` or `error` entry also goes away when you close its float. Dismissing an entry stays dismissed until the agent reports a new status.

- **Blocked agents** (permission, question, auth) are answered in their own pane, because only that pane holds the live dialog. A second opencode attached to the same session shows an ordinary prompt instead. The picker switches to the agent's session and focuses its pane.
- **Finished agents** (`done`, `error`) that run opencode get a float over your current tab: a second `opencode -s <session>` attached to the same session, for reading the result. Closing it clears the entry.
- **Other agents** get an inbox tab that shows their message, and the picker always jumps to their pane.
- **Ticket numbers** (`ABC-123`) are read from the agent folder's git branch, then from the agent's reported title, and go first in the entry's title.

## The Inbox tab

The `inbox` session always has a view-only tab named **Inbox** as its first tab. It lists everything waiting on you, most urgent first, and redraws itself whenever an agent changes state, an entry appears or goes, or a question tab opens or closes:

```text
Inbox  2 waiting

! DEMO-42 Permission: Run git push?                         inbox-demo       47s
? DEMO-42 Which database?                                   Plannotator
```

`!` is a permission or auth prompt, `?` a question, `x` an error and `+` a finished agent. The right column shows how long it has waited. The watcher creates the tab, and recreates it within 30 seconds if you close it or the whole session. It is read-only: it is a `cat` process the watcher writes to.

## Asking questions

Opencode's built-in question dialog only works in the pane where the agent runs. `bin/inbox-ask` is a standalone alternative that uses `plannotator annotate`, with no Plannotator Inbox involved:

```sh
bin/inbox-ask question.md "DEMO-42 Which database?"
```

It opens the question in Plannotator inside `terminal-browser`, as its own background tab in the `inbox` session (created if it doesn't exist), and prints the decision as JSON (`{"decision":"annotated","feedback":"..."}`). The tab closes when you answer, and also if the command is interrupted. Focus stays where it was, so switch to the `inbox` session to answer.

It runs `plannotator annotate --gate --json` with `PLANNOTATOR_BROWSER` set to `bin/inbox-browser`, a launcher that opens the URL in `terminal-browser` through Rex. Outside Rex it falls back to your normal browser. Plannotator picks its own browser unless that variable is set.

## Telling agents to use it

`skills/inbox-questions/SKILL.md` is an agent skill that tells agents running inside Rex to ask questions with `inbox-ask` instead of the built-in question tool. `mise run install` links it into `~/.agents/skills` and links `bin/inbox-ask` into `~/.local/bin`, so agents can find both. It only applies when `REX_BLOCK` is set and `inbox-ask` exists, and agents fall back to the built-in tool otherwise. A skill is only a short description the model has to decide to load, so it is not enough on its own. Two more things made agents follow it:

- A short rule in `~/.config/opencode/AGENTS.md` ("Asking the user questions inside Rex") that says to use `inbox-ask` whenever `REX_BLOCK` is set and the command exists, and never the built-in question tool or `plannotator_inbox`.
- `inboxTool.opencode` set to `false` in `~/.plannotator/config.json`. Plannotator's own tool is enabled for opencode by default, and its description pulls agents toward it. Without the tool, the Plannotator Inbox is not available to agents.

The installer does not edit either file, because they are shared. Add them yourself.

## Configure

```lua
require("inbox.init").setup({
	key = "alt+i",
	session_label = "inbox",
	bounds = { 0.1, 0.1, 0.8, 0.8 },
})
```

Pass `key = false` to bind nothing. `rex_bin` and `state_dir` are also accepted.

## How it works

Rex is the only store. An inbox tab's name is the entry's title, and its block label encodes the entry's key and the agent's pane. The entry's status is always read live from the agent's pane. A float is any floating layer labeled `inbox:float:<key>`.

`rex.on` only works under `rex do`, so a small watcher process (`lua/inbox/watch.lua`) runs in the background and reacts to events from every session. Loading the config starts it, guarded by `~/.local/state/rex/inbox-watcher.pid` so that reloads never start a second one. The picker restarts it if it died. Every 30 seconds it also rescans all sessions, which repairs anything it missed. Its output goes to `~/.local/state/rex/inbox-watcher.log`.

```text
lua/inbox/
├── init.lua       setup, picker, dismiss and restart actions
├── model.lua      pure logic: classify, tickets, titles, sorting, labels
├── rex_inbox.lua  every call into Rex
├── settings.lua   option validation
├── watch.lua      the background watcher
└── spec.lua       tests
```

## Develop

```sh
mise run test    # needs a running Rex server
mise run lint
mise run fmt
mise run ci
```
