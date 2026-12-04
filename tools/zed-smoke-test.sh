#!/usr/bin/env bash
# End-to-end test of the extension in a real Zed, run off-screen (Linux).
#
# Starts an isolated Zed (its own config, data and logs, under Xvfb with
# Mesa's software Vulkan) with this repository installed as a dev extension,
# opens test/test.lp, and checks Zed's LSP trace for:
#   1. the language server started as `lambdapi lsp --standard-lsp`,
#   2. diagnostics published, none of them errors,
#   3. hover on `Set` (sent with xdotool) answered with its type, TYPE,
#   4. go-to-definition on `first` in `rule first ...` answered with the line
#      of `symbol first ...`.
# Screenshots of each step and Zed's log are kept in OUTDIR.
#
# Needs: zed, Xvfb, xdotool, ffmpeg, Mesa's lavapipe Vulkan driver, lambdapi
# on PATH, and the extension built in place (extension.wasm and
# grammars/lambdapi.wasm), e.g. by `make zed-build`.
#
# Usage: tools/zed-smoke-test.sh [OUTDIR]

set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
out=${1:-$(mktemp -d)}
mkdir -p "$out"
out=$(cd "$out" && pwd)
test_dir=$root/test
test_file=$test_dir/test.lp
data=$out/zed-data
log=$data/logs/Zed.log
timeout=${ZED_SMOKE_TIMEOUT:-180}

fail() { echo "FAIL: $*" >&2; echo "Zed log: $log; screenshots: $out" >&2; exit 1; }
pass() { echo "ok   $*"; }

for tool in zed Xvfb xdotool ffmpeg lambdapi; do
  command -v "$tool" >/dev/null || fail "$tool not found on PATH"
done
[ -f "$root/extension.wasm" ] && [ -f "$root/grammars/lambdapi.wasm" ] ||
  fail "extension not built in place; run make zed-build"
lvp=$(ls /usr/share/vulkan/icd.d/lvp_icd*.json 2>/dev/null | head -1 || true)
[ -n "$lvp" ] || fail "Mesa lavapipe Vulkan driver not found (mesa-vulkan-drivers)"

# Positions in test.lp, found from its content (1-based line and column).
pos_of() { # pos_of LINE_REGEX WORD -> "line col"
  awk -v re="$1" -v w="$2" '$0 ~ re { print NR, index($0, w); exit }' "$test_file"
}
read -r set_line set_col < <(pos_of '^constant symbol my_set : Set;' 'Set')
read -r use_line use_col < <(pos_of '^rule first ' 'first')
read -r def_line _ < <(pos_of '^symbol first ' 'first')
[ -n "${set_line:-}" ] && [ -n "${use_line:-}" ] && [ -n "${def_line:-}" ] ||
  fail "test.lp no longer has the lines this test looks for"

# Isolated Zed: the dev extension is a symlink in the data dir, and the
# settings trust the project (else the language server does not start) and
# keep Zed from installing other extensions.
rm -rf "$data"
mkdir -p "$data/extensions/installed" "$data/config"
ln -s "$root" "$data/extensions/installed/lambdapi"
cat > "$data/config/settings.json" <<'EOF'
{
  "session": { "trust_all_worktrees": true },
  "auto_install_extensions": { "html": false },
  "disable_ai": true,
  "telemetry": { "diagnostics": false, "metrics": false },
  "auto_update": false,
  "show_whats_new": false,
  "buffer_font_size": 15,
  "ui_font_size": 15
}
EOF

display=
for n in $(seq 90 130); do
  [ -e "/tmp/.X11-unix/X$n" ] || [ -e "/tmp/.X$n-lock" ] || { display=:$n; break; }
done
[ -n "$display" ] || fail "no free X display"

pids=()
cleanup() {
  for pid in "${pids[@]}"; do kill "$pid" 2>/dev/null || true; done
  pkill -f -- "--user-data-dir $data" 2>/dev/null || true
}
trap cleanup EXIT

Xvfb "$display" -screen 0 1600x1000x24 -nolisten tcp >"$out/xvfb.log" 2>&1 &
pids+=($!)
for _ in $(seq 1 50); do [ -e "/tmp/.X11-unix/X${display#:}" ] && break; sleep 0.1; done

(
  cd "$test_dir"
  exec env -u WAYLAND_DISPLAY DISPLAY="$display" VK_DRIVER_FILES="$lvp" \
    ZED_ALLOW_EMULATED_GPU=1 RUST_LOG=info,lsp=trace \
    zed --foreground --user-data-dir "$data" "$test_dir" \
    "$test_file:$set_line:$((set_col + 1))"
) >"$out/zed.out" 2>&1 &
pids+=($!)

wait_for() { # wait_for PATTERN DESCRIPTION
  local i
  for i in $(seq 1 "$timeout"); do
    grep -q -- "$1" "$log" 2>/dev/null && return 0
    if grep -q 'failed to load language Lambdapi' "$log" 2>/dev/null; then
      fail "$(grep -A2 'failed to load language Lambdapi' "$log" | head -3)"
    fi
    sleep 1
  done
  fail "timed out waiting for $2"
}
shot() { ffmpeg -loglevel error -y -f x11grab -video_size 1600x1000 \
  -i "$display" -frames:v 1 "$out/$1.png"; }
# JSON of the last LSP response to METHOD in Zed's trace.
response() {
  python3 - "$log" "$1" <<'EOF'
import json, re, sys
text = open(sys.argv[1], encoding="utf-8", errors="replace").read()
ids = re.findall(r'"id":(\d+),"method":"%s"' % re.escape(sys.argv[2]), text)
if not ids:
    sys.exit(1)
m = re.search(r'incoming message: (\{\n  "jsonrpc": "2.0",\n  "id": %s,.*?\n\})\n'
              % ids[-1], text, re.S)
if not m:
    sys.exit(1)
print(json.dumps(json.loads(m.group(1)).get("result")))
EOF
}
# All diagnostics of the last publishDiagnostics notification.
diagnostics() {
  python3 - "$log" <<'EOF'
import json, re, sys
text = open(sys.argv[1], encoding="utf-8", errors="replace").read()
msgs = re.findall(r'incoming message: (\{\n  "jsonrpc": "2.0",\n  "method": '
                  r'"textDocument/publishDiagnostics",.*?\n\})\n', text, re.S)
if not msgs:
    sys.exit(1)
print(json.dumps(json.loads(msgs[-1])["params"]["diagnostics"]))
EOF
}

wait_for 'starting language server process' "the language server to start"
grep 'starting language server process' "$log" | grep -q 'args: \["lsp", "--standard-lsp"\]' ||
  fail "unexpected server command: $(grep 'starting language server process' "$log")"
pass "language server started: lambdapi lsp --standard-lsp"

wait_for '"textDocument/publishDiagnostics"' "diagnostics"
sleep 2
errors=$(diagnostics | python3 -c 'import json,sys; print(sum(d.get("severity")==1 for d in json.load(sys.stdin)))')
[ "$errors" = 0 ] || fail "$errors error diagnostic(s) on test.lp"
pass "diagnostics published for test.lp, no errors"
shot 1-opened

if grep -E ' ERROR ' "$log" | grep -i -E 'lambdapi|extension|grammar|query|language' |
   grep -v -i 'language_model' >"$out/errors.txt"; then
  fail "errors in Zed's log: $(head -3 "$out/errors.txt")"
fi
pass "no extension, grammar or query errors in Zed's log"

export DISPLAY=$display
window=$(xdotool search --sync --onlyvisible --class zed | head -1)
xdotool windowfocus --sync "$window" 2>/dev/null || true
xdotool mousemove 1590 990  # keep the pointer off the text

# Hover (editor: hover) on Set.
xdotool key --delay 150 Escape ctrl+k ctrl+i
wait_for '"method":"textDocument/hover"' "a hover request"
sleep 2
hover=$(response textDocument/hover) || fail "no hover response"
echo "$hover" | grep -q 'TYPE' || fail "hover on Set: $hover"
pass "hover on Set: $hover"
shot 2-hover

# Go to line (ctrl-g) of `rule first`, then go to definition (F12).
xdotool key --delay 150 Escape ctrl+g
sleep 1
xdotool type --delay 50 "$use_line:$((use_col + 1))"
xdotool key Return
sleep 1
xdotool key F12
wait_for '"method":"textDocument/definition"' "a definition request"
sleep 2
definition=$(response textDocument/definition) || fail "no definition response"
got=$(echo "$definition" | python3 -c 'import json,sys; r=json.load(sys.stdin); r=r[0] if isinstance(r,list) else r; print(r["range"]["start"]["line"]+1)')
[ "$got" = "$def_line" ] || fail "definition of first: line $got, expected $def_line"
pass "go to definition of first: line $got"
shot 3-definition

echo "Zed smoke test passed. Screenshots and log: $out"
