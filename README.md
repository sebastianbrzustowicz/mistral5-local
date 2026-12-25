# Mistral 5 Nano 95B-A7B (Local · Strata + OpenCode)

Run **Mistral 5 Nano 95B-A7B (`Strata Compact`, 3.21 bpw)** locally with the **DMTP5** speculative drafter, `64K` context, and `reasoning_effort: max` using [Strata](https://github.com/Niko1221/Strata) and **OpenCode** with a single `mistral5` command.

## Requirements

- Linux x86-64 + NVIDIA RTX GPU (**12 GB+ VRAM**, driver R580+ / CUDA 13)
- **32 GB+ RAM** (close heavy browsers/apps for best speed; ~25 GiB used)
- ~38 GB free disk space on SSD
- [OpenCode](https://opencode.ai) (for the coding agent)

## Install

```bash
git clone https://github.com/sebastianbrzustowicz/mistral5-local.git
cd mistral5-local
./install.sh
```

The script automatically:
1. downloads **Strata Control** and the **Strata NemoChonk CUDA 13 engine** (`v0.2.42`) into `runtime/`,
2. downloads `NemoChonk-Nano-95B-A7B-Compact.strata` (~35.5 GiB), the `DMTP5` drafter (~1.0 GiB), and tokenizer files into `models/`,
3. links the `mistral5` command to `~/.local/bin/mistral5`,
4. registers the `mistral5/mistral5` provider (`http://127.0.0.1:8081/v1`) in `~/.config/opencode/opencode.json`.

## Start

From any project directory:

```bash
mistral5
```

Starts the Strata server on port `8081`, opens **OpenCode** with `mistral5/mistral5`, and automatically stops the server on exit to free VRAM and RAM.

Other options:
- `mistral5 --keep` — keep the Strata server running in the background after closing OpenCode
- `mistral5 mini` — launch OpenCode in *mini* mode (`-m mistral5/mistral5`)
- `mistral5 run "task"` — run a one-shot prompt from the terminal
- `mistral5 web` — start only the server + Web UI (`http://127.0.0.1:8081/`)
- `mistral5 status` / `mistral5 stop` — check or stop a background server

## Endpoints (while running)

- **Web UI:** `http://127.0.0.1:8081/`
- **OpenAI API:** `http://127.0.0.1:8081/v1` (model: `mistral5`)
- **Anthropic API:** `http://127.0.0.1:8081`
