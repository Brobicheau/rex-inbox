#!/usr/bin/env bash
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
config_dir="${REX_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/rex}"
link="$config_dir/inbox"
target="$repo/lua/inbox"
init="$config_dir/init.lua"
begin="-- >>> rex-inbox >>>"
end="-- <<< rex-inbox <<<"
snippet="$begin
require(\"inbox.init\").setup({})
$end"
reload=1
bin_dir="${INBOX_BIN_DIR:-$HOME/.local/bin}"
skills_dir="${INBOX_SKILLS_DIR:-$HOME/.agents/skills}"
bin_src="$repo/bin/inbox-ask"
skill_src="$repo/skills/inbox-questions"
bin_link="$bin_dir/inbox-ask"
skill_link="$skills_dir/inbox-questions"

usage() {
	cat <<USAGE
Usage: scripts/install.sh [--uninstall | --status] [--no-reload]

Links lua/inbox into the Rex config directory and loads it from init.lua.

  --uninstall   remove the link and the init.lua block
  --status      report what is installed
  --no-reload   do not run 'rex config reload'

Also links bin/inbox-ask into ~/.local/bin and skills/inbox-questions into
~/.agents/skills, so agents can ask questions through the inbox.

Environment:
  REX_CONFIG_DIR     Rex config directory (default: \$XDG_CONFIG_HOME/rex or ~/.config/rex)
  INBOX_BIN_DIR      where inbox-ask is linked (default: ~/.local/bin)
  INBOX_SKILLS_DIR   where the skill is linked (default: ~/.agents/skills)
USAGE
}

has_block() {
	[ -f "$init" ] && grep -qF -- "$begin" "$init"
}

link_state() {
	if [ -L "$link" ]; then
		if [ "$(readlink "$link")" = "$target" ]; then
			echo "linked"
		else
			echo "other-link"
		fi
	elif [ -e "$link" ]; then
		echo "occupied"
	else
		echo "missing"
	fi
}

reload_rex() {
	if [ "$reload" -eq 0 ]; then
		return
	fi
	if command -v rex >/dev/null 2>&1; then
		rex config reload >/dev/null && echo "reloaded Rex config"
	else
		echo "rex not on PATH; run 'rex config reload' yourself"
	fi
}

remove_block() {
	local tmp
	tmp="$(mktemp)"
	awk -v b="$begin" -v e="$end" '
		$0 == b { skip = 1; next }
		$0 == e { skip = 0; next }
		!skip { print }
	' "$init" >"$tmp"
	cat "$tmp" >"$init"
	rm -f "$tmp"
}

stop_watcher() {
	local pidfile="${XDG_STATE_HOME:-$HOME/.local/state}/rex/inbox-watcher.pid" pid
	[ -f "$pidfile" ] || return 0
	pid="$(cat "$pidfile")"
	case "$(ps -p "$pid" -o command= 2>/dev/null)" in
	*inbox/watch.lua*) kill "$pid" && echo "stopped watcher $pid" ;;
	esac
	rm -f "$pidfile"
}

path_state() {
	local link="$1" source="$2"
	if [ -L "$link" ]; then
		if [ "$(readlink "$link")" = "$source" ]; then
			echo "linked"
		else
			echo "other-link"
		fi
	elif [ -e "$link" ]; then
		echo "occupied"
	else
		echo "missing"
	fi
}

link_path() {
	local link="$1" source="$2" name="$3"
	case "$(path_state "$link" "$source")" in
	occupied)
		echo "$link exists and is not a symlink; move it away first" >&2
		exit 1
		;;
	other-link)
		echo "$link points to $(readlink "$link"); replacing"
		rm "$link"
		ln -s "$source" "$link"
		;;
	missing)
		mkdir -p "$(dirname "$link")"
		ln -s "$source" "$link"
		echo "linked $name: $link -> $source"
		;;
	linked)
		echo "$name already linked"
		;;
	esac
}

unlink_path() {
	local link="$1" source="$2" name="$3"
	if [ "$(path_state "$link" "$source")" = "linked" ]; then
		rm "$link"
		echo "removed $name link $link"
	fi
}

status() {
	echo "command: $(path_state "$bin_link" "$bin_src") ($bin_link)"
	echo "skill:  $(path_state "$skill_link" "$skill_src") ($skill_link)"
	echo "repo:   $repo"
	echo "config: $config_dir"
	echo "link:   $(link_state)"
	if has_block; then echo "init:   block present"; else echo "init:   block absent"; fi
}

install() {
	if [ ! -d "$target" ]; then
		echo "missing $target" >&2
		exit 1
	fi
	mkdir -p "$config_dir"
	case "$(link_state)" in
	occupied)
		echo "$link exists and is not a symlink; move it away first" >&2
		exit 1
		;;
	other-link)
		echo "$link points to $(readlink "$link"); replacing"
		rm "$link"
		ln -s "$target" "$link"
		;;
	missing)
		ln -s "$target" "$link"
		echo "linked $link -> $target"
		;;
	linked)
		echo "already linked"
		;;
	esac
	link_path "$bin_link" "$bin_src" "inbox-ask"
	link_path "$skill_link" "$skill_src" "inbox-questions skill"
	touch "$init"
	if has_block; then
		echo "init.lua already loads the inbox"
	else
		if [ -s "$init" ] && [ -n "$(tail -c1 "$init")" ]; then
			printf '\n' >>"$init"
		fi
		printf '\n%s\n' "$snippet" >>"$init"
		echo "added the inbox block to $init"
	fi
	if command -v rex >/dev/null 2>&1; then
		rex config check >/dev/null || {
			echo "rex config check failed; see the output above" >&2
			exit 1
		}
	fi
	reload_rex
	echo "done. alt+i opens the inbox picker"
}

uninstall() {
	if has_block; then
		remove_block
		echo "removed the inbox block from $init"
	fi
	if [ "$(link_state)" = "linked" ]; then
		rm "$link"
		echo "removed $link"
	fi
	unlink_path "$bin_link" "$bin_src" "inbox-ask"
	unlink_path "$skill_link" "$skill_src" "inbox-questions skill"
	stop_watcher
	reload_rex
}

mode=install
for arg in "$@"; do
	case "$arg" in
	--uninstall) mode=uninstall ;;
	--status) mode=status ;;
	--no-reload) reload=0 ;;
	-h | --help)
		usage
		exit 0
		;;
	*)
		usage >&2
		exit 2
		;;
	esac
done

case "$mode" in
install) install ;;
uninstall) uninstall ;;
status) status ;;
esac
