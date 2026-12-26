#!/usr/bin/env bash
set -euo pipefail

STRATA_DIR="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
PYTHON_BIN="$STRATA_DIR/runtime/control/python/bin/python3"
SERVER_PY="$STRATA_DIR/runtime/control/serve/server.py"
TEMPLATE_CFG="$STRATA_DIR/strata_config.template.json"
RUN_CFG="$STRATA_DIR/.strata_run.json"
SERVER_LOG="$STRATA_DIR/strata.log"
PIDFILE="$STRATA_DIR/.strata.pid"
PORT=8081
SERVER_URL="http://127.0.0.1:${PORT}"
OPENCODE_BIN="${OPENCODE_BIN:-$HOME/.opencode/bin/opencode}"

if [[ ! -x "$OPENCODE_BIN" ]]; then
  OPENCODE_BIN="$(command -v opencode || true)"
fi

is_healthy() {
  curl -fsS --max-time 2 "$SERVER_URL/health" 2>/dev/null || true
}

is_loaded() {
  is_healthy | grep -q '"loaded": *true'
}

render_config() {
  "$PYTHON_BIN" - "$TEMPLATE_CFG" "$RUN_CFG" "$STRATA_DIR" <<'PY'
import pathlib, sys
tpl = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
pathlib.Path(sys.argv[2]).write_text(tpl.replace("__ROOT__", sys.argv[3]), encoding="utf-8")
PY
}

stop_strata() {
  local stopped=0
  if [[ -f "$PIDFILE" ]]; then
    local pid
    pid="$(cat "$PIDFILE" 2>/dev/null || true)"
    if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
      kill -TERM "$pid" 2>/dev/null || true
      for _ in $(seq 1 20); do
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.25
      done
      kill -TERM -"$pid" 2>/dev/null || true
      sleep 0.5
      kill -KILL -"$pid" 2>/dev/null || kill -KILL "$pid" 2>/dev/null || true
      stopped=1
    fi
    rm -f "$PIDFILE"
  fi
  if pgrep -f "$STRATA_DIR/runtime/control/serve/server.py" >/dev/null 2>&1 || \
     pgrep -f "$STRATA_DIR/runtime/engine/strata-nemochonk" >/dev/null 2>&1; then
    pkill -f "$STRATA_DIR/runtime/control/serve/server.py" 2>/dev/null || true
    pkill -f "$STRATA_DIR/runtime/engine/strata-nemochonk" 2>/dev/null || true
    stopped=1
  fi
  if [[ "$stopped" -eq 1 ]]; then
    echo "Stopped Strata server (VRAM and RAM freed)."
  else
    echo "Strata server is not running."
  fi
}

show_status() {
  local h
  h="$(is_healthy)"
  if [[ -z "$h" ]]; then
    echo "Strata (Mistral 5 Nano): stopped"
  elif echo "$h" | grep -q '"loaded": *true'; then
    echo "Strata (Mistral 5 Nano): running and loaded ($SERVER_URL)"
  else
    echo "Strata (Mistral 5 Nano): starting/loading ($h)"
  fi
}

show_help() {
  cat <<EOF
Usage: mistral5 [options] [command]

  mistral5 [dir|flags]      Start Strata (if not running) + full-screen OpenCode TUI,
                            then stop Strata on exit to free VRAM/RAM.
  mistral5 --keep [...]     Same as above, but leave Strata running in background.
  mistral5 mini [flags]     Launch OpenCode in mini mode (-m mistral5/mistral5).
  mistral5 run "prompt"     Run a one-shot prompt via opencode run.
  mistral5 web              Start Strata in the background and print Web UI URL.
  mistral5 status           Show Strata server status.
  mistral5 stop             Stop a running background Strata server.
  mistral5 -h | --help      Show this help message.
EOF
}

KEEP_ALIVE=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --keep)
      KEEP_ALIVE=1
      shift
      ;;
    -h|--help)
      show_help
      exit 0
      ;;
    status)
      show_status
      exit 0
      ;;
    stop)
      stop_strata
      exit 0
      ;;
    *)
      break
      ;;
  esac
done

STARTED_BY_US=0
SERVER_PID=""

cleanup() {
  if [[ "$STARTED_BY_US" -eq 1 && "$KEEP_ALIVE" -eq 0 && -n "$SERVER_PID" ]]; then
    echo ""
    echo "Stopping Strata server..."
    kill -TERM "$SERVER_PID" 2>/dev/null || true
    for _ in $(seq 1 20); do
      kill -0 "$SERVER_PID" 2>/dev/null || break
      sleep 0.25
    done
    kill -TERM -"$SERVER_PID" 2>/dev/null || true
    sleep 0.5
    kill -KILL -"$SERVER_PID" 2>/dev/null || kill -KILL "$SERVER_PID" 2>/dev/null || true
    rm -f "$PIDFILE"
  fi
}
trap cleanup EXIT INT TERM

ensure_strata() {
  if is_loaded; then
    echo "Strata is already running ($SERVER_URL) — attaching."
    return 0
  fi

  if [[ -z "$(is_healthy)" ]]; then
    if command -v nvidia-smi >/dev/null 2>&1; then
      local vram_used
      vram_used="$(nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits 2>/dev/null | head -n1 | tr -d '[:space:]' || true)"
      if [[ "$vram_used" =~ ^[0-9]+$ && "$vram_used" -gt 2000 ]]; then
        echo "Warning: GPU already has ${vram_used} MiB VRAM in use (stop other local LLM servers if loading fails)."
      fi
    fi
    render_config
    echo "Starting Strata server (Mistral 5 Nano 95B-A7B Uncensored GSQ-RCO IQ2_S + DMTP5)..."
    (
      cd "$STRATA_DIR/runtime/control"
      export LD_LIBRARY_PATH="$STRATA_DIR/runtime/engine:${LD_LIBRARY_PATH:-}"
      export NCX_SPEC_SAMPLED=1
      setsid "$PYTHON_BIN" -X utf8 -I -B "$SERVER_PY" \
        --engine strata --config "$RUN_CFG" \
        --host 127.0.0.1 --port "$PORT" \
        --no-api-key --offline \
        </dev/null >"$SERVER_LOG" 2>&1 &
      echo $! >"$PIDFILE"
    )
    SERVER_PID="$(cat "$PIDFILE")"
    STARTED_BY_US=1
  else
    echo "Strata is currently loading..."
  fi

  printf "Loading model"
  for _ in $(seq 1 240); do
    if is_loaded; then
      echo " — ready! ($SERVER_URL)"
      return 0
    fi
    if [[ "$STARTED_BY_US" -eq 1 ]] && ! kill -0 "$SERVER_PID" 2>/dev/null; then
      echo " — FAILED!"
      echo "Strata exited unexpectedly. Last log lines ($SERVER_LOG):"
      tail -n 30 "$SERVER_LOG" 2>/dev/null || true
      exit 1
    fi
    printf "."
    sleep 1
  done

  echo " — timed out!"
  tail -n 30 "$SERVER_LOG" 2>/dev/null || true
  exit 1
}

if [[ "${1:-}" == "web" ]]; then
  KEEP_ALIVE=1
  ensure_strata
  echo "Web UI: $SERVER_URL/"
  echo "To stop later: mistral5 stop"
  exit 0
fi

if [[ -z "$OPENCODE_BIN" || ! -x "$OPENCODE_BIN" ]]; then
  echo "OpenCode binary not found ($OPENCODE_BIN)." >&2
  exit 1
fi

ensure_strata

case "${1:-}" in
  mini)
    shift
    "$OPENCODE_BIN" mini -m mistral5/mistral5 "$@"
    ;;
  run)
    shift
    "$OPENCODE_BIN" run -m mistral5/mistral5 "$@"
    ;;
  *)
    OPENCODE_CONFIG_CONTENT='{"model":"mistral5/mistral5"}' "$OPENCODE_BIN" --standalone "$@"
    ;;
esac
