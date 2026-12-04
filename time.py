import json
import os
import sys
import tempfile
from pathlib import Path
from time import sleep

from faster_whisper import WhisperModel
from requests.exceptions import ConnectionError


BASE_DIR = Path(__file__).resolve().parent
AUDIO_FILE = BASE_DIR / "chapter_seven.wav"
OUTPUT_FILE = BASE_DIR / "chapter_seven_timestamps.json"
DOWNLOAD_ROOT = BASE_DIR / ".whisper-cache" / "hub"


def show_progress(label, processed=0.0, total=0.0):
    if total > 0:
        ratio = min(1.0, max(0.0, processed / total))
        percent = int(ratio * 100)
        bar = "#" * int(ratio * 30) + "-" * (30 - int(ratio * 30))
        message = f"{label}: [{bar}] {percent:3d}%"
        if processed > 0:
            message += f" ({processed:.1f}/{total:.1f}s audio)"
    else:
        message = label
    sys.stderr.write("\r" + message + " " * 12)
    sys.stderr.flush()


def save_timestamps_atomically(payload):
    temporary_path = None
    try:
        with tempfile.NamedTemporaryFile(
            mode="w",
            encoding="utf-8",
            dir=OUTPUT_FILE.parent,
            prefix=f".{OUTPUT_FILE.name}.",
            suffix=".tmp",
            delete=False,
        ) as temporary_file:
            temporary_path = Path(temporary_file.name)
            json.dump(payload, temporary_file, ensure_ascii=False, indent=2)
            temporary_file.flush()
            os.fsync(temporary_file.fileno())
        os.replace(temporary_path, OUTPUT_FILE)
    finally:
        if temporary_path is not None and temporary_path.exists():
            temporary_path.unlink()


if not AUDIO_FILE.is_file():
    raise FileNotFoundError(f"Audio file not found: {AUDIO_FILE}")

show_progress("Loading Whisper model")
retry = 0
while True:
    try:
        model = WhisperModel(
            "large-v3",
            device="cpu",
            compute_type="int8",
            download_root=str(DOWNLOAD_ROOT),
        )
        break
    except ConnectionError:
        retry += 1
        wait_seconds = min(60, retry * 10)
        show_progress(f"Model download interrupted; retry {retry} in {wait_seconds}s")
        sleep(wait_seconds)

segments, info = model.transcribe(
    str(AUDIO_FILE),
    language="en",
    word_timestamps=True,
)
duration_seconds = float(info.duration or 0)
word_timestamps = []
show_progress("Transcribing audio", total=duration_seconds)

for segment in segments:
    for word in segment.words or []:
        if word.start is None or word.end is None:
            continue
        word_timestamps.append(
            {
                "text": word.word.strip(),
                "start": round(word.start * 1000),
                "end": round(word.end * 1000),
            }
        )
    show_progress(
        "Transcribing audio",
        processed=segment.end,
        total=duration_seconds,
    )

payload = {
    "durationMs": round(duration_seconds * 1000),
    "timestamps": word_timestamps,
}
show_progress("Saving word timestamps")
save_timestamps_atomically(payload)
show_progress(f"Complete: saved {len(word_timestamps)} words to {OUTPUT_FILE.name}", 1, 1)
sys.stderr.write("\n")
