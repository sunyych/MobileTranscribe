# Desktop helpers

## summarize_md.py

This script walks Markdown exports (the same files you sync into Obsidian) and writes a sibling `*.summary.md` file next to each source note.

- **Without options**: produces a short plain-text excerpt from the body (no extra Python packages).
- **With Ollama**: pass `--ollama-url http://127.0.0.1:11434/api/generate` and ensure a model is pulled locally (`ollama pull llama3.2`).

Example:

```bash
python3 tools/summarize_md.py --glob "~/Documents/Obsidian/Inbox/*.md"
```

With a local model:

```bash
python3 tools/summarize_md.py \
  --glob "~/Documents/Obsidian/Inbox/*.md" \
  --ollama-url http://127.0.0.1:11434/api/generate \
  --model llama3.2
```

The script only uses the Python standard library for HTTP unless you customize it.
