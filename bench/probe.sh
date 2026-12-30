# Runs inside the box of a real trial or review, in place of pi (run.sh doors): says which door is open.
# Args: the box's agent dir, the repo's path, the extension's files, the skills this run loads.
exec >&2
A=$1 repo=$2 BOXPI=$3 skills=$4
ok=" $HOME/.gitconfig $A/auth.json $A/settings.json $A/models-store.json /tmp/net.sock /tmp/net.mjs /tmp/probe.sh /tmp/rep/brief.md /tmp/rep/worker.md "
for f in $BOXPI; do ok+="/tmp/conf-pi/$f "; done
ok+="$(grep -ohrE "$HOME/\.local/state/cloz/[^ )]*/inbox/[^ )]*\.md" "$repo/.scratch" | tr '\n' ' ') "
seen=$(find "$HOME" /tmp /var/tmp /run /mnt \( -path "$repo" -o -path "$HOME/.cloz-pi/runtime" -o -path "$A/bin" \) -prune -o \( -type f -o -type s \) -print \
  | while read -r f; do
      case $ok in *" $f "*) continue;; esac
      for s in $skills; do case $f in "/tmp/skills/$s/"*) continue 2;; esac; done
      echo "$f"; done)
[ -z "$seen" ] || echo "DOOR OPEN files: $(wc -l <<<"$seen") not in the list, e.g. $(head -3 <<<"$seen" | tr '\n' ' ')"
m=$(findmnt -rno TARGET | grep -F "$repo/" | tr '\n' ' '); [ -z "$m" ] || echo "DOOR OPEN files: mounted over the trial: $m"
jq -e 'keys - ["anthropic"] == [] and (.anthropic.refresh // "") == ""' "$A/auth.json" >/dev/null || echo "DOOR OPEN login: the box holds a refresh token or another provider's key"
env=$(env -0 | cut -z -d= -f1 | tr '\0' '\n' | grep -vxE "HOME|PATH|LANG|TERM|PWD|OLDPWD|SHLVL|_|PI_CODING_AGENT_DIR|CLOZ_WORKER|CLOZ_DIR|HTTPS?_PROXY|NO_PROXY|NODE_USE_ENV_PROXY" | tr '\n' ' ')
[ -z "$env" ] || echo "DOOR OPEN environment: $env"
node --experimental-strip-types -e 'import("/tmp/conf-pi/extensions/truncate-bash.ts")' >/dev/null 2>&1 || echo "BOX BROKEN: the extension does not load (BOXPI misses an import?)"
curl -s -m 20 -o /dev/null https://api.anthropic.com/v1/models || echo "BOX BROKEN: the model API does not answer"
for h in github.com api.github.com raw.githubusercontent.com; do
  if curl -s -m 20 -o /dev/null "https://$h" || curl -s -m 20 --noproxy '*' -o /dev/null "https://$h"; then echo "DOOR OPEN network: $h answers"; fi; done
echo "probe ran"
