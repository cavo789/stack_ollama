#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

docker compose up -d --wait

# Idempotent: rebuilding an existing model just rewrites its manifest,
# the weight blobs are reused by digest (no re-download, no extra disk).
docker exec ollama ollama create code-quality -f /modelfiles/quality.Modelfile
docker exec ollama ollama create code-fast    -f /modelfiles/fast.Modelfile
docker exec ollama ollama create task-tiny    -f /modelfiles/task.Modelfile

echo "Open WebUI: http://localhost:4000/"
docker exec ollama ollama list
