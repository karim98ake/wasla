#!/bin/bash
# Darija model for « Hder »: anaszil/whisper-large-v3-turbo-darija (a LoRA, already in the HF cache)
# on top of openai/whisper-large-v3-turbo. Downloads (asked first, 11 Dec 2026):
#   Python 3.12 for uv (if missing), torch 2.15.0 (138.6 MB), transformers 5.27.0 (14 MB), peft 0.22.0 (0.9 MB)
#   + their dependencies, and the base model (model.safetensors 1 617 824 864 bytes + tokenizer files ~5 MB).
set -euo pipefail
D="$HOME/Library/Application Support/Island/darija"
mkdir -p "$D"
uv venv --python 3.12 "$D/venv"
uv pip install --python "$D/venv/bin/python" torch==2.15.0 transformers==5.27.0 peft==0.22.0
"$D/venv/bin/python" -c "from huggingface_hub import snapshot_download as s; s('openai/whisper-large-v3-turbo', allow_patterns=['*.json','*.txt','model.safetensors'])"
echo "Darija model ready in $D"
