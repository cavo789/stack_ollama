#!/usr/bin/env bash
# What's outdated in the stack, without changing anything:
#   1. Ollama server version vs the latest stable GitHub release.
#   2. Every service image in compose.yaml vs its registry digest (a `:latest`
#      tag only moves when you pull, so it silently goes stale).
#   3. Every base model (FROM lines in modelfiles/ + the embedders named in
#      compose.yaml): local digest vs the registry. Registry tags get
#      republished in place (fixed templates, new quants) under the same name.
#
# Usage: .claude/scripts/check_updates.sh
# Exit status: 0 = all current, 1 = something is outdated, 2 = could not check.

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd -- "${SCRIPT_DIR}/../.." && pwd)"
OLLAMA_HOST="${OLLAMA_HOST:-http://host.docker.internal:11434}"
REGISTRY="https://registry.ollama.ai/v2/library"

outdated=0

# Registry "name:tag" → first 12 hex chars of the manifest's sha256, which is
# exactly the ID `ollama list` shows for a pulled model.
remote_id() {
    local name="${1%%:*}" tag="${1#*:}"
    [[ "${tag}" == "$1" ]] && tag="latest"
    curl -sS --fail -H 'Accept: application/vnd.docker.distribution.manifest.v2+json' \
        "${REGISTRY}/${name}/manifests/${tag}" | sha256sum | cut -c1-12
}

printf "\033[1;33m── Ollama server ──\033[0m\n"
local_version=$(curl -sS --max-time 10 "${OLLAMA_HOST}/api/version" | jq -r .version) || {
    printf "❌ Ollama not reachable at %s — start the stack with ./start.sh\n" "${OLLAMA_HOST}" >&2
    exit 2
}
latest=$(curl -sS --fail https://api.github.com/repos/ollama/ollama/releases/latest | jq -r '.tag_name | ltrimstr("v")')
if [[ "${local_version}" == "${latest}" ]]; then
    printf "  ✅ %s (latest stable)\n" "${local_version}"
else
    printf "  ⚠️  running %s, latest stable is %s\n" "${local_version}" "${latest}"
    printf "     Fix: docker compose pull && docker compose up -d --wait\n"
    outdated=1
fi

printf "\n"
# Same digest comparison update_stack.sh uses, over every service in
# compose.yaml (not a hard-coded list): one source of truth.
"${SCRIPT_DIR}/update_stack.sh" --dry-run || outdated=1

printf "\n\033[1;33m── Base models vs registry ──\033[0m\n"
local_list=$(docker exec ollama ollama list | awk 'NR > 1 { print $1, $2 }')
bases=$(
    awk '/^FROM / { print $2 }' "${REPO_DIR}"/modelfiles/*.Modelfile
    sed -nE 's/^[[:space:]]*- (RAG_EMBEDDING_MODEL|EMBEDDING_MODEL_PREF)=(.*)$/\2/p' "${REPO_DIR}/compose.yaml"
)
while read -r base; do
    [[ "${base}" == *:* ]] || base="${base}:latest"
    local_id=$(awk -v m="${base}" '$1 == m { print $2 }' <<<"${local_list}")
    remote=$(remote_id "${base}" 2>/dev/null) || remote="?"

    if [[ -z "${local_id}" ]]; then
        printf "  ❔ %-30s not pulled locally\n" "${base}"
        outdated=1
    elif [[ "${remote}" == "?" ]]; then
        printf "  ❔ %-30s registry unreachable\n" "${base}"
    elif [[ "${local_id}" == "${remote}" ]]; then
        printf "  ✅ %-30s %s\n" "${base}" "${local_id}"
    else
        printf "  ⚠️  %-30s local %s ≠ registry %s — republished upstream\n" "${base}" "${local_id}" "${remote}"
        printf "     Fix: docker exec ollama ollama pull %s && ./start.sh\n" "${base}"
        outdated=1
    fi
done < <(sort -u <<<"${bases}")

exit "${outdated}"
