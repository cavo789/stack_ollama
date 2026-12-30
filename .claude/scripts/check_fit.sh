#!/usr/bin/env bash
# Would these registry models fit the GPU? Answered from the registry manifest
# alone — nothing is downloaded. Use it to shortlist candidates before paying
# for a multi-GB pull.
#
# Usage: .claude/scripts/check_fit.sh [--budget GiB] name:tag...
#
# Estimate = weight layers (model + vision projector) + OVERHEAD_GIB for the
# q8_0 KV cache at num_ctx 16384 and compute buffers. OVERHEAD_GIB comes from
# measurements on this machine (code-fast: 17.3 GiB of weights, 18.2 GiB
# loaded). It is a SHORTLIST filter, not a verdict: MoE and hybrid-attention
# models vary a lot — bench.sh's GPU % is the real answer.
#
# Default budget 22.4 GiB = what Ollama can use of the 24 GB card (CLAUDE.md).

set -euo pipefail

REGISTRY="https://registry.ollama.ai/v2"
OVERHEAD_GIB=1.5
budget=22.4

if [[ "${1:-}" == "--budget" ]]; then
    budget="$2"
    shift 2
fi

if [[ $# -eq 0 ]]; then
    sed -n '2,15p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
    exit 2
fi

printf "%-42s %9s %9s %9s  %s\n" "MODEL" "WEIGHTS" "ESTIMATE" "QUANT" "VERDICT (budget ${budget} GiB)"

for ref in "$@"; do
    name="${ref%%:*}"
    tag="${ref#*:}"
    [[ "${tag}" == "${ref}" ]] && tag="latest"
    # Official models live under library/; community ones are already user/name.
    [[ "${name}" == */* ]] || name="library/${name}"

    if ! manifest=$(curl -sS --fail -H 'Accept: application/vnd.docker.distribution.manifest.v2+json' \
        "${REGISTRY}/${name}/manifests/${tag}" 2>/dev/null); then
        printf "%-42s %9s %9s %9s  %s\n" "${ref}" "-" "-" "-" "❔ not on the registry (cloud-only or typo?)"
        continue
    fi

    weights=$(jq '[.layers[] | select(.mediaType | test("image\\.(model|projector)$")) | .size] | add // 0' <<<"${manifest}")
    config_digest=$(jq -r '.config.digest' <<<"${manifest}")
    quant=$(curl -sSL --fail "${REGISTRY}/${name}/blobs/${config_digest}" 2>/dev/null | jq -r '.file_type // "?"') || quant="?"

    read -r weights_gib estimate verdict < <(awk -v w="${weights}" -v o="${OVERHEAD_GIB}" -v b="${budget}" 'BEGIN {
        wg = w / 1073741824; e = wg + o
        v = (e <= b - 1) ? "fits" : (e <= b + 0.5) ? "borderline" : "too-big"
        printf "%.1f %.1f %s\n", wg, e, v
    }')

    case "${verdict}" in
        fits) label="✅ fits alone on GPU" ;;
        borderline) label="⚠️  borderline — bench it, expect partial offload" ;;
        *) label="❌ spills to system RAM" ;;
    esac
    [[ "${weights}" -eq 0 ]] && label="❔ no GGUF weights (MLX-only or cloud-only tag)"

    printf "%-42s %8sG %8sG %9s  %s\n" "${ref}" "${weights_gib}" "${estimate}" "${quant}" "${label}"
done
