#!/usr/bin/env bash
# Pulls the latest image of EVERY service in compose.yaml and restarts the
# stack, with a rollback point first. The service list is read from
# `docker compose config`, never hard-coded: a service added to compose.yaml
# tomorrow is updated by this script without touching it.
#
# Usage: .claude/scripts/update_stack.sh [--dry-run]
#
#   --dry-run  Only report which images have a newer version upstream.
#
# Rollback points created before pulling (only for images that will change):
#   - each outdated image is tagged <repo>:rollback-<YYYYMMDD>
#   - each named volume of those services under 5 GiB is copied to
#     <volume>_backup-<YYYYMMDD> (app databases migrate forward on first boot
#     and can't be downgraded otherwise). Bigger volumes — Ollama's model
#     store — are skipped: models can be re-pulled.
#
# To roll back a service: retag the rollback image to the name compose.yaml
# uses, copy the backup volume back, `docker compose up -d <service>`.

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd -- "${SCRIPT_DIR}/../.." && pwd)"
BACKUP_MAX_BYTES=$((5 * 1024 * 1024 * 1024))
stamp=$(date +%Y%m%d)
dry_run=0
[[ "${1:-}" == "--dry-run" ]] && dry_run=1

ANON_DOCKER_CONFIG=$(mktemp -d)
trap 'rm -rf "${ANON_DOCKER_CONFIG}"' EXIT

compose() {
    docker compose --project-directory "${REPO_DIR}" -f "${REPO_DIR}/compose.yaml" "$@"
}

# Digest of the image a tag points to upstream (manifest list digest, the same
# value Docker records in RepoDigests after a pull).
remote_digest() {
    # Anonymous lookup (empty DOCKER_CONFIG): the images are public, and the
    # devcontainer's credential helper fails intermittently ("error getting
    # credentials"), which would otherwise read as "registry unreachable".
    # </dev/null: called inside a while-read loop, buildx would swallow its stdin.
    DOCKER_CONFIG="${ANON_DOCKER_CONFIG}" docker buildx imagetools inspect "$1" \
        --format '{{json .Manifest.Digest}}' </dev/null 2>/dev/null | tr -d '"' || true
}

local_digest() {
    docker image inspect "$1" --format '{{range .RepoDigests}}{{println .}}{{end}}' 2>/dev/null |
        head -n 1 | sed 's/.*@//'
}

config=$(compose config --format json)
project=$(jq -r '.name' <<<"${config}")
outdated_services=()

printf "\033[1;33m── Services in compose.yaml ──\033[0m\n"
while IFS=$'\t' read -r service image; do
    remote=$(remote_digest "${image}")
    current=$(local_digest "${image}")

    if [[ -z "${remote}" ]]; then
        printf "  ❔ %-14s %-45s registry unreachable\n" "${service}" "${image}"
    elif [[ "${remote}" == "${current}" ]]; then
        printf "  ✅ %-14s %-45s up to date\n" "${service}" "${image}"
    else
        printf "  ⬆️  %-14s %-45s newer image upstream\n" "${service}" "${image}"
        outdated_services+=("${service}")
    fi
done < <(jq -r '.services | to_entries[] | select(.value.image) | [.key, .value.image] | @tsv' <<<"${config}")

if [[ ${#outdated_services[@]} -eq 0 ]]; then
    printf "\nNothing to update.\n"
    exit 0
fi

if [[ ${dry_run} -eq 1 ]]; then
    printf "\n%s service(s) would be updated: %s\n" "${#outdated_services[@]}" "${outdated_services[*]}"
    exit 1
fi

printf "\n\033[1;33m── Rollback points ──\033[0m\n"
for service in "${outdated_services[@]}"; do
    image=$(jq -r --arg s "${service}" '.services[$s].image' <<<"${config}")
    if docker image inspect "${image}" >/dev/null 2>&1; then
        docker tag "${image}" "${image%:*}:rollback-${stamp}"
        printf "  🏷️  %s → %s\n" "${image}" "${image%:*}:rollback-${stamp}"
    fi

    # Named volumes only (bind mounts like ./modelfiles live in git already).
    while read -r volume; do
        [[ -n "${volume}" ]] || continue
        full="${project}_${volume}"
        size=$(docker run --rm -v "${full}:/v:ro" alpine du -sb /v </dev/null 2>/dev/null | cut -f1) || size=0
        if ((size > BACKUP_MAX_BYTES)); then
            printf "  ⏭️  %s is %s GiB — not backed up (re-pullable data)\n" "${full}" "$((size / 1024 / 1024 / 1024))"
            continue
        fi
        docker volume create "${full}_backup-${stamp}" >/dev/null
        docker run --rm -v "${full}:/from:ro" -v "${full}_backup-${stamp}:/to" alpine \
            sh -c 'cp -a /from/. /to/' </dev/null
        printf "  💾 %s → %s_backup-%s\n" "${full}" "${full}" "${stamp}"
    done < <(jq -r --arg s "${service}" \
        '.services[$s].volumes // [] | .[] | select(.type == "volume") | .source' <<<"${config}")
done

printf "\n\033[1;33m── Pull + restart ──\033[0m\n"
compose pull --quiet "${outdated_services[@]}"
compose up -d --wait

printf "\n\033[1;33m── Result ──\033[0m\n"
compose ps --format 'table {{.Service}}\t{{.Image}}\t{{.Status}}'
printf "\nOllama: %s\n" "$(docker exec ollama ollama --version | awk '{ print $NF }')"
