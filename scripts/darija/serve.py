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
            # ~12 tokens a second of speech is plenty; a stuck loop stops there instead of at 440
            cap = min(440, int(len(audio) / 16000 * 12) + 16)
            out = model.generate(feats, language="ar", task="transcribe", max_new_tokens=cap,
                                 return_dict_in_generate=True, output_scores=True)
            # mean probability of the words it wrote: low when the audio was not Darija at all
            s = model.compute_transition_scores(out.sequences, out.scores, normalize_logits=True)[0]
            p = float(torch.exp(s.float()).mean()) if s.numel() else 0.0
        text = proc.batch_decode(out.sequences, skip_special_tokens=True)[0].strip()
        print(json.dumps({"path": path, "text": text, "p": round(p, 3)}, ensure_ascii=False), flush=True)
    except Exception as e:  # one bad piece never stops the server
        print(json.dumps({"path": path, "error": str(e)}), flush=True)
