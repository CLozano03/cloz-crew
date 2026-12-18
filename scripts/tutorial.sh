#!/usr/bin/env bash
# tutorial.sh setup|run|scenario|progress|clean -> sandbox + progress for the interactive tutorial (skills/cloz-tutorial).
# Deterministic on purpose: the tutor (a model) calls this and never builds the sandbox by hand. Never starts agents, never touches real state.
#   setup                 create (or recreate) the sandbox: a git repo with 3 valid tickets (01 -> 02 -> 03 chain) and an empty CLOZ_HOME
#   run <shell command>   run it inside the sandbox (cwd = repo, CLOZ_HOME = sandbox state, HERDR_ENV unset).
#   scenario <name>       mutate the sandbox so lessons can be replayed:
#                           done NN | fail NN | decision | bad-ticket | fix-ticket | reset
#   progress              print "lesson=N" and "missed=a,b" (real file, survives sessions)
#   progress set <N>      mark lesson N as the last completed one
#   progress miss <tag>   record a missed quiz topic
#   progress reset        forget progress
#   clean                 delete the sandbox (only if it carries the .cloz-tutorial marker)
# Env: CLOZ_TUTORIAL_DIR (sandbox, default ${TMPDIR:-/tmp}/cloz-tutorial-$USER), CLOZ_TUTORIAL_PROGRESS (progress file).
set -euo pipefail
T=${CLOZ_TUTORIAL_DIR:-${TMPDIR:-/tmp}/cloz-tutorial-${USER:-user}}
P=${CLOZ_TUTORIAL_PROGRESS:-$HOME/.local/state/cloz/tutorial-progress}
here=$(dirname "$(readlink -f "$0")")
need_sandbox() { [ -f "$T/.cloz-tutorial" ] || { echo "no sandbox: run 'cloz-tutorial setup' first" >&2; exit 1; }; }
inbox() { # prints the inbox dir of the sandbox project, using the same rule as every cloz script
  ( cd "$T/repo" && unset CLOZ_ORCH_DIR && CLOZ_HOME="$T/home" bash -c '. "$1/lib.sh"; echo "$CLOZ_DIR/inbox"' _ "$here" ); }
ticket_of() { local f; f=$(ls "$T"/repo/.scratch/demo/issues/"$1"-*.md 2>/dev/null | head -1); [ -n "$f" ] || { echo "no ticket $1" >&2; exit 2; }; basename "$f" .md; }

cmd=${1:-}; shift || true
case $cmd in
setup)
  case $T in /|"$HOME"|"") echo "refusing sandbox at $T" >&2; exit 2;; esac
  [ -d "$T" ] && [ ! -f "$T/.cloz-tutorial" ] && { echo "$T exists and is not a tutorial sandbox" >&2; exit 2; }
  rm -rf "$T"; mkdir -p "$T/home" "$T/repo/.scratch/demo/issues"; touch "$T/.cloz-tutorial" "$T/repo/.scratch/demo/spec.md"; printf "spec\ntickets\n" > "$T/repo/.scratch/demo/.approved"
  ( cd "$T/repo" && git init -q
    i=.scratch/demo/issues
    printf '# 01: login\n\n**Blocked by:** None (can start immediately)\n\n- [ ] el usuario entra\n' > $i/01-login.md
    printf '# 02: perfil\n\n**Blocked by:** 01\n\n- [ ] ve su perfil\n' > $i/02-perfil.md
    printf '# 03: avatar\n\n**Blocked by:** 01, 02\n\n- [ ] sube foto\n' > $i/03-avatar.md )
  echo "sandbox ready: $T (3 tickets: 01-login, 02-perfil <- 01, 03-avatar <- 01,02)";;
run)
  need_sandbox; [ $# -gt 0 ] || { echo "usage: cloz-tutorial run <command>" >&2; exit 2; }
  ( cd "$T/repo" && unset HERDR_ENV CLOZ_ANY_TICKET CLOZ_ORCH_DIR && export CLOZ_HOME="$T/home" && bash -c "$*" );;
scenario)
  need_sandbox; name=${1:-}; shift || true
  case $name in
    done) b=$(ticket_of "${1:?ticket number}"); mkdir -p "$(inbox)"
      printf 'STATUS: DONE\nCHANGED: src/%s.ts\nCHECKS: npm test -> ok\n' "$b" > "$(inbox)/$b.md"; echo "worker $b reported DONE";;
    fail) b=$(ticket_of "${1:?ticket number}"); mkdir -p "$(inbox)"
      printf 'STATUS: FAIL\nNOTES: el test de %s rompe\n' "$b" > "$(inbox)/$b.md"; echo "worker $b reported FAIL";;
    decision) ( cd "$T/repo" && unset CLOZ_ORCH_DIR && CLOZ_HOME="$T/home" "$here/decide.sh" new --from demo --title "¿Login con email o con SSO?" \
        --ctx "El ticket no lo dice." --opt "A: email" --opt "B: SSO" --rec A --urgency now );;
    bad-ticket) printf '# 04: extra\n\n- [ ] algo\n' > "$T/repo/.scratch/demo/issues/04-extra.md"; echo "created 04-extra.md WITHOUT a Blocked by line";;
    fix-ticket) rm -f "$T/repo/.scratch/demo/issues/04-extra.md"; echo "removed 04-extra.md";;
    reset) rm -rf "$T/home" && mkdir -p "$T/home"; rm -f "$T/repo/.scratch/demo/issues/04-extra.md"; echo "state reset (tickets 01-03 kept)";;
    *) echo "scenario: done NN | fail NN | decision | bad-ticket | fix-ticket | reset" >&2; exit 2;;
  esac;;
progress)
  mkdir -p "$(dirname "$P")"; touch "$P"
  get() { sed -n "s/^$1=//p" "$P" | head -1; }
  put() { { grep -v "^$1=" "$P" || true; echo "$1=$2"; } > "$P.tmp"; mv "$P.tmp" "$P"; }
  case ${1:-} in
    "") echo "lesson=$(get lesson)"; echo "missed=$(get missed)";;
    set) n=${2:?lesson number}; case $n in ''|*[!0-9]*) echo "lesson must be a number" >&2; exit 2;; esac; put lesson "$n"; echo "lesson=$n";;
    miss) t=${2:?tag}; m=$(get missed); case ",$m," in *",$t,"*) ;; *) put missed "${m:+$m,}$t";; esac; echo "missed=$(get missed)";;
    reset) : > "$P"; echo "progress reset";;
    *) echo "progress [set N|miss TAG|reset]" >&2; exit 2;;
  esac;;
clean)
  [ -f "$T/.cloz-tutorial" ] || { echo "nothing to clean ($T is not a tutorial sandbox)"; exit 0; }
  rm -rf "$T"; echo "sandbox removed";;
*) sed -n '2,17p' "$0"; exit 2;;
esac
