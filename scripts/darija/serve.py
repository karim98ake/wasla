"""Island · Darija transcriber. Loads whisper-large-v3-turbo + the anaszil Darija LoRA once, then reads
one WAV path per line on stdin and answers one JSON line {"path", "text"} on stdout."""
import json
import sys
import wave

import numpy as np
import torch
from peft import PeftModel
from transformers import WhisperForConditionalGeneration, WhisperProcessor

BASE = "openai/whisper-large-v3-turbo"
LORA = "anaszil/whisper-large-v3-turbo-darija"
dev = "mps" if torch.backends.mps.is_available() else "cpu"
proc = WhisperProcessor.from_pretrained(BASE)
base = WhisperForConditionalGeneration.from_pretrained(BASE, dtype=torch.float16)
model = PeftModel.from_pretrained(base, LORA).merge_and_unload().to(dev).eval()
print(json.dumps({"ready": True, "device": dev}), flush=True)

for line in sys.stdin:
    path = line.strip()
    if not path:
        continue
    try:
        with wave.open(path, "rb") as w:
            audio = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).astype(np.float32) / 32768.0
        feats = proc(audio, sampling_rate=16000, return_tensors="pt").input_features.to(dev, torch.float16)
        with torch.no_grad():
            ids = model.generate(feats, language="ar", task="transcribe", max_new_tokens=440)
        text = proc.batch_decode(ids, skip_special_tokens=True)[0].strip()
        print(json.dumps({"path": path, "text": text}, ensure_ascii=False), flush=True)
    except Exception as e:  # one bad piece never stops the server
        print(json.dumps({"path": path, "error": str(e)}), flush=True)
