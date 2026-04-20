#!/usr/bin/env python3
"""
Optional desktop helper: summarize exported Obsidian Markdown files using a local
Ollama model (no dependency on the mobile app).

Requirements:
  pip install requests   # only if using --ollama-url

Examples:
  python3 tools/summarize_md.py --glob "~/Obsidian/Inbox/*.md"
  python3 tools/summarize_md.py --glob "./exports/*.md" --ollama-url http://127.0.0.1:11434/api/generate --model llama3.2
"""

from __future__ import annotations

import argparse
import glob
import json
import os
import sys
import textwrap
import urllib.request
from pathlib import Path


def read_text(path: Path) -> str:
    return path.read_text(encoding="utf-8", errors="replace")


def naive_summary(text: str, max_chars: int = 800) -> str:
    """Very small fallback when no model is configured."""
    body = text
    if body.startswith("---"):
        parts = body.split("---", 2)
        if len(parts) >= 3:
            body = parts[2].lstrip("\n")
    snippet = " ".join(body.split())
    if len(snippet) > max_chars:
        snippet = snippet[:max_chars].rstrip() + "…"
    return snippet or "(empty body)"


def ollama_summarize(url: str, model: str, text: str) -> str:
    prompt = textwrap.dedent(
        f"""\
        Summarize the following Markdown note for a busy reader.
        Return bullet points and any explicit action items you can infer.

        NOTE:
        {text[:12000]}
        """
    )
    payload = json.dumps(
        {
            "model": model,
            "prompt": prompt,
            "stream": False,
        }
    ).encode("utf-8")
    req = urllib.request.Request(
        url,
        data=payload,
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=120) as resp:
        data = json.loads(resp.read().decode("utf-8"))
    return str(data.get("response", "")).strip()


def main() -> int:
    parser = argparse.ArgumentParser(description="Summarize Markdown notes (optional Ollama).")
    parser.add_argument(
        "--glob",
        required=True,
        help="Glob for Markdown files, e.g. '~/Vault/Inbox/*.md'",
    )
    parser.add_argument(
        "--ollama-url",
        default=os.environ.get("OLLAMA_URL", ""),
        help="Ollama generate API URL, e.g. http://127.0.0.1:11434/api/generate",
    )
    parser.add_argument(
        "--model",
        default=os.environ.get("OLLAMA_MODEL", "llama3.2"),
        help="Ollama model name when --ollama-url is set",
    )
    args = parser.parse_args()

    paths = sorted(Path(p) for p in glob.glob(os.path.expanduser(args.glob)))
    md_files = [p for p in paths if p.suffix.lower() == ".md"]
    if not md_files:
        print("No Markdown files matched.", file=sys.stderr)
        return 1

    use_ollama = bool(args.ollama_url)
    for path in md_files:
        text = read_text(path)
        if use_ollama:
            try:
                summary = ollama_summarize(args.ollama_url, args.model, text)
            except Exception as exc:  # noqa: BLE001 - CLI helper
                summary = f"(ollama failed: {exc})"
        else:
            summary = naive_summary(text)
        out_path = path.with_suffix(".summary.md")
        out_path.write_text(
            "\n".join(
                [
                    "---",
                    f'summary_of: "{path.name}"',
                    "generator: mobile_transcribe.tools.summarize_md",
                    "---",
                    "",
                    summary,
                    "",
                ]
            ),
            encoding="utf-8",
        )
        print(f"wrote {out_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
