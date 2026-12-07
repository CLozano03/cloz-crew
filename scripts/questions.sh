#!/usr/bin/env bash
# questions.sh -> prints pending human questions queued by workers as one batch; orchestrator renders them
# with ask_user_question, then writes answers to $SDD_DIR/answers.md and moves files to $SDD_DIR/questions/done/.
. "$(dirname "$(readlink -f "$0")")/lib.sh"; d="$SDD_DIR/questions"
shopt -s nullglob; f=("$d"/*.md); [ ${#f[@]} = 0 ] && { echo "none"; exit 0; }
for q in "${f[@]}"; do echo "## $(basename "$q" .md)"; cat "$q"; done
