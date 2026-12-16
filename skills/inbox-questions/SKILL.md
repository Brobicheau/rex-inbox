---
name: inbox-questions
description: Use when you need to ask the user a question, a choice, or a decision and you are running inside Rex (the REX_BLOCK environment variable is set) with the Rex inbox plugin installed (the inbox-ask command exists). Replaces the built-in question tool, whose dialog only shows in the pane you run in. The question opens as its own tab in the inbox session and appears in the inbox picker.
---

# Ask questions through the Rex inbox

Your built-in question tool only shows its dialog in the pane you run in, so the user never sees it unless they are watching that pane. Inside the Rex inbox, ask with `inbox-ask` instead. It opens the question in Plannotator as its own tab in the `inbox` session, lists it in the inbox picker, and returns the answer to you.

## When this applies

Use it when both are true:

- `echo "$REX_BLOCK"` prints a value.
- `command -v inbox-ask` finds the command.

If either is missing, use the built-in question tool as usual.

## How to ask

1. Write the question to a markdown file in a temporary directory.
2. Run `inbox-ask <file> "<title>"` with the bash tool and the largest timeout it allows. It blocks until the user answers, which can take a long time.
3. Read the JSON it prints and act on the answer.

```sh
dir="$(mktemp -d)"
cat >"$dir/question.md" <<'QUESTION'
# Which database should the demo app use?

The app stores about 10k rows and runs on one machine.

- Postgres
- SQLite

Recommended: SQLite
QUESTION
inbox-ask "$dir/question.md" "DEMO-42 Which database?"
```

**Title.** Put the ticket number first when the work has one (read it from the git branch, for example `DEMO-42-fix-login`), then a few words naming the question. The title is the name of the tab and the row in the inbox picker.

**Question file.**

- One question per file. Ask several questions as several runs.
- Start with a `#` heading that states the question.
- Add only the context the user needs to decide.
- List the options as bullets, one option per line, with the option name first.
- End with `Recommended: <option>` when you have a view. Always say which option you would pick, because the user may approve without choosing.

## Reading the answer

`inbox-ask` prints one JSON object on stdout:

| `decision` | Meaning | What you do |
| --- | --- | --- |
| `annotated` | The user answered. `feedback` holds their annotations. | Read `feedback`. Each annotation quotes the option text they marked and may carry a comment. Treat a marked option as their choice, and treat a comment as an instruction. |
| `approved` | The user accepted without choosing. | Go with your `Recommended:` option. |
| `dismissed` | The user closed the page without answering. | Do not guess. Say so and ask once in the chat. |

If the command fails, exits with a non-zero status, or prints nothing, say what happened and ask in the chat instead. Never invent an answer.

## What not to do

- Do not use the built-in question tool for questions to the user while this applies.
- Do not run `inbox-ask` in the background or without waiting for it. The answer arrives only when it exits.
- Do not ask permission questions this way. Permission prompts come from the host, not from you.
- Do not leave the question file where it would be committed.
