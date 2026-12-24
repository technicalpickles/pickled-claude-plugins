#!/usr/bin/env bash
# Build a throwaway second-brain setup for driving sb-run, so a run never touches your real vault or config.
#   second-brain-scratch.sh path|npx [--sb-dir DIR]
#     path  sb is on PATH (a shim in the scratch dir); the run dir has no node_modules, so npx can't be the route
#     npx   no sb on PATH; @techpickles/sb is installed in the run dir so `npx @techpickles/sb` resolves locally
#     --sb-dir DIR  a built sb checkout (npm run build) to use instead of the registry package. Needed while the
#                   published sb lacks SB_CONFIG_PATH.
# Prints shell-safe SCRATCH, WORK, VAULT and SETTINGS lines, so `eval "$(second-brain-scratch.sh path)"` works.
# Pass `--work "$WORK"` and `--settings "$SETTINGS"` to headless.sh. Remove it afterwards with: rm -rf "$SCRATCH"
set -eu

mode=${1:-}; [ "$mode" = path ] || [ "$mode" = npx ] || { sed -n 2,9p "$0" >&2; exit 2; }
shift; SB_DIR=""
while [ $# -gt 0 ]; do
  case "$1" in
    --sb-dir) SB_DIR=$2; shift 2 ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
done

if [ "$mode" = npx ] && command -v sb > /dev/null 2>&1; then
  echo "FAIL sb is on PATH ($(command -v sb)); the npx case needs it absent" >&2; exit 1
fi

T=$(mktemp -d "${TMPDIR:-/tmp}/verify-sb.XXXXXX")
WORK=$T/work; VAULT=$T/vault
mkdir -p "$WORK" "$VAULT/.obsidian" "$VAULT/Inbox" "$T/bin" "$T/pkg"
(cd "$WORK" && git init -q .)
printf '{"newFileFolderPath": "Inbox"}\n' > "$VAULT/.obsidian/app.json"
printf -- '## Vaults\n\n- scratch: %s\n\nDefault: scratch\n' "$VAULT" > "$T/second-brain.md"

spec=@techpickles/sb
if [ -n "$SB_DIR" ]; then
  tgz=$(cd "$SB_DIR" && npm pack --silent --pack-destination "$T" 2> /dev/null | tail -1)
  spec="$T/$tgz"
fi
install_dir=$T/pkg; [ "$mode" = npx ] && install_dir=$WORK
(cd "$install_dir" && npm init -y > /dev/null 2>&1 && npm install --silent --no-audit --no-fund "$spec" > "$T/install.out" 2>&1) \
  || { echo "FAIL npm install $spec (see $T/install.out)" >&2; exit 1; }

if [ "$mode" = path ]; then
  printf '#!/usr/bin/env bash\nexec "%s/node_modules/.bin/sb" "$@"\n' "$T/pkg" > "$T/bin/sb"
  chmod +x "$T/bin/sb"
fi

SETTINGS=$(python3 -I -c 'import json,os,sys
t,mode=sys.argv[1],sys.argv[2]
env={"SB_CONFIG_PATH": t+"/second-brain.md"}
if mode=="path": env["PATH"]=t+"/bin:"+os.environ["PATH"]
print(json.dumps({"env": env}))' "$T" "$mode")

echo "SCRATCH=$T"
echo "WORK=$WORK"
echo "VAULT=$VAULT"
echo "SETTINGS='$SETTINGS'"
