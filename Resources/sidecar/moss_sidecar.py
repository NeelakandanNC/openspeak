"""MOSS-Audio-4B-Thinking sidecar.

Loads the model once at startup and serves transcribe_translate requests
over the JSON-RPC stdio protocol defined in rpc.py.

Usage:
    python moss_sidecar.py --model-dir <path> [--log-file <path>]

The Swift parent spawns one of these and keeps it alive for the lifetime
of the Sat.app process. The single in-flight invariant is enforced on
the Swift side; this script does not attempt to parallelise inference.
"""
from __future__ import annotations

import argparse
import json
import logging
import os
import re
import sys
import time
from pathlib import Path
from typing import Any, Dict, Optional

from rpc import RpcError, RpcServer, emit_event

LOG = logging.getLogger("moss.sidecar")

# Match the JSON object produced by the MOSS prompt. Allows arbitrary
# leading/trailing whitespace, optional <think>...</think> block, and
# code fences that some Qwen-family models insist on adding.
_JSON_OBJECT_RE = re.compile(r"\{.*\}", re.DOTALL)
_THINK_RE = re.compile(r"<think>(.*?)</think>", re.DOTALL)


class MOSSEngine:
    """Wraps the MOSS-Audio MLX model.

    The MOSS repo ships an inference.py + scripts/ directory inside the
    weights folder. We add that folder to sys.path so we can call its
    helpers directly rather than re-implementing the mel pipeline.
    """

    def __init__(self, model_dir: Path) -> None:
        self.model_dir = model_dir
        self._loaded = False
        self._infer_fn = None  # populated in load()

    def load(self) -> Dict[str, Any]:
        if self._loaded:
            return {"ready": True, "cached": True}

        t0 = time.perf_counter()
        # Make the model's bundled scripts/ importable so we can reuse
        # the official MOSS audio mel pipeline and the model loader.
        scripts_dir = self.model_dir / "scripts"
        if scripts_dir.is_dir():
            sys.path.insert(0, str(scripts_dir))

        # Lazy imports — bringing MLX up front would slow `--help` etc.
        import mlx.core as mx  # noqa: F401  # surface install errors early
        try:
            from inference import build_pipeline  # type: ignore
        except ImportError:
            # Fallback to the conventional moss module names if the repo
            # has been re-organised.
            from moss_audio import build_pipeline  # type: ignore

        self._infer_fn = build_pipeline(model_dir=str(self.model_dir))
        self._loaded = True
        latency = (time.perf_counter() - t0) * 1000
        LOG.info("MOSS loaded in %.0f ms", latency)
        return {"ready": True, "cached": False, "load_ms": int(latency)}

    def transcribe_translate(
        self,
        wav_path: str,
        target_lang: str = "en",
        max_tokens: int = 1024,
    ) -> Dict[str, Any]:
        if not self._loaded:
            raise RpcError(-32002, "model not loaded; call load first")
        if not os.path.isfile(wav_path):
            raise RpcError(-32602, f"wav file does not exist: {wav_path}")

        prompt = _build_prompt(target_lang)
        t0 = time.perf_counter()
        raw = self._infer_fn(
            audio_path=wav_path,
            prompt=prompt,
            max_tokens=max_tokens,
            repetition_penalty=1.02,
        )
        latency_ms = int((time.perf_counter() - t0) * 1000)

        thinking, content = _split_thinking(raw)
        parsed = _extract_json(content)

        return {
            "source_lang": parsed.get("source_lang", "auto"),
            "transcript": parsed.get("transcript", "").strip(),
            "english": parsed.get("english", "").strip(),
            "thinking": thinking.strip(),
            "raw": raw,
            "latency_ms": latency_ms,
        }


# ----- prompt + parsing helpers --------------------------------------------

_PROMPT_TEMPLATE = (
    "Listen carefully to the audio. First, transcribe exactly what the "
    "speaker said in the ORIGINAL language. Then translate the "
    "transcription into clear, grammatically correct, properly spelled "
    "{target_name}. Preserve meaning, tone, named entities, and numbers. "
    "Respond with a single JSON object on one line with exactly these "
    'keys: "source_lang" (BCP-47 code or "auto"), "transcript" (string '
    'in the original language), "english" (string in {target_name}). '
    "Do not wrap the JSON in code fences. Do not add commentary outside "
    "the JSON."
)

_LANG_NAMES = {
    "en": "English",
    "zh": "Chinese",
    "ko": "Korean",
    "ja": "Japanese",
    "es": "Spanish",
    "fr": "French",
    "de": "German",
}


def _build_prompt(target_lang: str) -> str:
    target_name = _LANG_NAMES.get(target_lang.lower(), "English")
    return _PROMPT_TEMPLATE.format(target_name=target_name)


def _split_thinking(raw: str) -> tuple[str, str]:
    m = _THINK_RE.search(raw)
    if not m:
        return "", raw
    thinking = m.group(1)
    content = raw[: m.start()] + raw[m.end():]
    return thinking, content


def _extract_json(text: str) -> Dict[str, Any]:
    # Try the whole string first, then the first {...} block.
    candidates = [text.strip()]
    m = _JSON_OBJECT_RE.search(text)
    if m:
        candidates.append(m.group(0))
    for candidate in candidates:
        try:
            doc = json.loads(candidate)
            if isinstance(doc, dict):
                return doc
        except json.JSONDecodeError:
            continue
    # Last-ditch: treat the whole content as the English translation
    # so the user still sees something usable.
    return {"source_lang": "auto", "transcript": text.strip(), "english": text.strip()}


# ----- entry point ----------------------------------------------------------

def main() -> int:
    parser = argparse.ArgumentParser(description="Sat MOSS sidecar")
    parser.add_argument(
        "--model-dir",
        required=True,
        type=Path,
        help="Path to MOSS-Audio-4B-Thinking-MLX-4bit weights directory",
    )
    parser.add_argument(
        "--log-file",
        type=Path,
        default=None,
        help="Append sidecar logs here (stderr is also used)",
    )
    args = parser.parse_args()

    handlers = [logging.StreamHandler(sys.stderr)]
    if args.log_file is not None:
        args.log_file.parent.mkdir(parents=True, exist_ok=True)
        handlers.append(logging.FileHandler(args.log_file))
    logging.basicConfig(
        level=logging.INFO,
        format="%(asctime)s [%(levelname)s] %(name)s: %(message)s",
        handlers=handlers,
    )

    if not args.model_dir.is_dir():
        LOG.error("model directory not found: %s", args.model_dir)
        return 2

    engine = MOSSEngine(args.model_dir)
    server = RpcServer()

    def handle_health(_: Dict[str, Any]) -> Dict[str, Any]:
        return {
            "ok": True,
            "loaded": engine._loaded,
            "pid": os.getpid(),
            "model_dir": str(engine.model_dir),
        }

    def handle_load(_: Dict[str, Any]) -> Dict[str, Any]:
        return engine.load()

    def handle_transcribe(params: Dict[str, Any]) -> Dict[str, Any]:
        wav_path = params.get("wav_path")
        if not wav_path:
            raise RpcError(-32602, "missing required param: wav_path")
        return engine.transcribe_translate(
            wav_path=wav_path,
            target_lang=str(params.get("target_lang", "en")),
            max_tokens=int(params.get("max_tokens", 1024)),
        )

    def handle_shutdown(_: Dict[str, Any]) -> Dict[str, Any]:
        server.shutdown()
        return {"ok": True}

    server.register("health", handle_health)
    server.register("load", handle_load)
    server.register("transcribe_translate", handle_transcribe)
    server.register("shutdown", handle_shutdown)

    # Tell the parent we are alive before the (expensive) load call.
    emit_event("sidecar.ready", {"pid": os.getpid()})
    LOG.info("sidecar serving on stdio (pid=%d)", os.getpid())

    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
