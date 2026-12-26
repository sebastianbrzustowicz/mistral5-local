#!/usr/bin/env bash
set -euo pipefail

# Setup script for Mistral 5 Nano 95B-A7B Uncensored GSQ-RCO IQ2_S + DMTP5 (Strata + OpenCode + mistral5 command)
SCRIPT_DIR="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
cd "$SCRIPT_DIR"

STRATA_RELEASE="v0.2.44"
STRATA_VER="0.1.96"
CONTROL_URL="https://github.com/Niko1221/Strata/releases/download/${STRATA_RELEASE}/strata-control-${STRATA_VER}-linux-x86_64.tar.gz"
ENGINE_URL="https://github.com/Niko1221/Strata/releases/download/${STRATA_RELEASE}/strata-nemochonk-${STRATA_VER}-linux-x86_64-cuda-cuda13.tar.gz"

GSQ_REPO="Abiray/NemoChonk-Nano-95B-A7B-Preview-Uncensored-GSQ-RCO-GGUF"
GSQ_FILE="NemoChonk-Nano-95B-A7B-Preview-Uncensored-GSQ-RCO-IQ2_S.gguf"
STRATA_MODEL_REPO="strata-engine/NemoChonk-Nano-95B-A7B-Preview-Strata"
DMTP5_FILE="NemoChonk-Nano-95B-A7B-DMTP5.strata"

LINK_PATH="$HOME/.local/bin/mistral5"
OPENCODE_CFG="$HOME/.config/opencode/opencode.json"

echo "==> Install directory: $SCRIPT_DIR"

# 1. Strata Control (bundled Python + OpenAI/Anthropic server)
INSTALLED_CTRL_VER="$(tr -d '[:space:]' < "$SCRIPT_DIR/runtime/control/VERSION" 2>/dev/null || true)"
if [[ "$INSTALLED_CTRL_VER" != "$STRATA_VER" || ! -x "$SCRIPT_DIR/runtime/control/python/bin/python3" || ! -f "$SCRIPT_DIR/runtime/control/serve/server.py" || "${1:-}" == "--update" ]]; then
  echo "==> Downloading Strata Control (${STRATA_RELEASE})..."
  rm -rf "$SCRIPT_DIR/runtime/control"
  mkdir -p "$SCRIPT_DIR/runtime/control"
  TMP_TAR="$(mktemp /tmp/strata-control-XXXXXX.tar.gz)"
  curl -fL --progress-bar -o "$TMP_TAR" "$CONTROL_URL"
  tar -xzf "$TMP_TAR" -C "$SCRIPT_DIR/runtime/control"
  rm -f "$TMP_TAR"
fi

# 2. Strata NemoChonk CUDA 13 Engine
INSTALLED_ENG_VER="$(tr -d '[:space:]' < "$SCRIPT_DIR/runtime/engine/VERSION" 2>/dev/null || true)"
if [[ "$INSTALLED_ENG_VER" != "$STRATA_VER" || ! -x "$SCRIPT_DIR/runtime/engine/strata-nemochonk" || "${1:-}" == "--update" ]]; then
  echo "==> Downloading Strata NemoChonk CUDA 13 engine (${STRATA_RELEASE})..."
  rm -rf "$SCRIPT_DIR/runtime/engine"
  mkdir -p "$SCRIPT_DIR/runtime/engine"
  TMP_TAR="$(mktemp /tmp/strata-nemochonk-XXXXXX.tar.gz)"
  curl -fL --progress-bar -o "$TMP_TAR" "$ENGINE_URL"
  tar -xzf "$TMP_TAR" -C "$SCRIPT_DIR/runtime/engine"
  printf '%s\n' "$STRATA_VER" > "$SCRIPT_DIR/runtime/engine/VERSION"
  rm -f "$TMP_TAR"
fi

# 3. uv (used only to download model packs from Hugging Face)
if command -v uv >/dev/null 2>&1; then
  UV_BIN="$(command -v uv)"
elif [[ -x "$SCRIPT_DIR/.tools/uv" ]]; then
  UV_BIN="$SCRIPT_DIR/.tools/uv"
else
  echo "==> Installing uv locally into .tools/..."
  mkdir -p "$SCRIPT_DIR/.tools"
  curl -LsSf https://astral.sh/uv/install.sh | env UV_INSTALL_DIR="$SCRIPT_DIR/.tools" UV_NO_MODIFY_PATH=1 sh
  UV_BIN="$SCRIPT_DIR/.tools/uv"
fi

# 4. Download Mistral 5 Nano Uncensored GSQ-RCO IQ2_S GGUF (~31.9 GiB)
mkdir -p "$SCRIPT_DIR/models"
if [[ ! -f "$SCRIPT_DIR/models/$GSQ_FILE" ]] || [[ "${1:-}" == "--download" ]]; then
  echo "==> Downloading $GSQ_FILE (~31.9 GiB) from Hugging Face..."
  "$UV_BIN" tool run --from "huggingface-hub[hf_xet]" \
    hf download "$GSQ_REPO" "$GSQ_FILE" --local-dir "$SCRIPT_DIR/models"
else
  echo "==> Model already downloaded: $SCRIPT_DIR/models/$GSQ_FILE"
fi

# 5. Download DMTP5 drafter (~1.0 GiB) + tokenizer files
if [[ ! -f "$SCRIPT_DIR/models/$DMTP5_FILE" ]] || [[ ! -f "$SCRIPT_DIR/models/tokenizer/tekken.json" ]] || [[ "${1:-}" == "--download" ]]; then
  echo "==> Downloading DMTP5 drafter and tokenizer files (~1.1 GiB)..."
  "$UV_BIN" tool run --from "huggingface-hub[hf_xet]" \
    hf download "$STRATA_MODEL_REPO" \
    --include "$DMTP5_FILE" \
    --include "tokenizer/*" \
    --local-dir "$SCRIPT_DIR/models"
else
  echo "==> DMTP5 drafter and tokenizer already downloaded"
fi

# 6. Install mistral5 launcher symlink in ~/.local/bin
echo "==> Linking mistral5 command -> $LINK_PATH"
mkdir -p "$(dirname "$LINK_PATH")"
chmod +x "$SCRIPT_DIR/mistral5.sh"
ln -sf "$SCRIPT_DIR/mistral5.sh" "$LINK_PATH"

# 7. Register or update mistral5 provider in OpenCode config
PY_BIN="$SCRIPT_DIR/runtime/control/python/bin/python3"
if [[ ! -x "$PY_BIN" ]]; then
  PY_BIN="$(command -v python3 || true)"
fi
if [[ -n "$PY_BIN" ]]; then
  mkdir -p "$(dirname "$OPENCODE_CFG")"
  "$PY_BIN" - "$OPENCODE_CFG" <<'PY'
import json, pathlib, sys
p = pathlib.Path(sys.argv[1])
data = json.loads(p.read_text(encoding="utf-8")) if p.exists() else {"$schema": "https://opencode.ai/config.json"}
providers = data.setdefault("provider", {})
model_name = "Mistral 5 Nano 95B-A7B Uncensored GSQ-RCO IQ2_S (Strata)"
if "mistral5" not in providers:
    providers["mistral5"] = {
        "npm": "@ai-sdk/openai-compatible",
        "name": "Strata (local · Mistral 5 Nano)",
        "options": {"baseURL": "http://127.0.0.1:8081/v1"},
        "models": {
            "mistral5": {
                "name": model_name,
                "limit": {"context": 65536, "output": 32768},
                "modalities": {"input": ["text"], "output": ["text"]},
            }
        },
    }
    p.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    print(f"==> Added mistral5/mistral5 provider to {p}")
else:
    m = providers["mistral5"].setdefault("models", {}).setdefault("mistral5", {})
    if m.get("name") != model_name:
        m["name"] = model_name
        p.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
        print(f"==> Updated mistral5/mistral5 display name in {p}")
    else:
        print(f"==> Provider mistral5 is already configured in {p}")
PY
fi

echo ""
echo "Done! Run 'mistral5' from any directory."
