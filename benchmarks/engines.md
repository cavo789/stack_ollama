# Other engines than Ollama: Strata and Basalt

Tested 2026-12-31 on this machine (RTX PRO 4000 Blackwell 24 GB, i9-14900K, 47 GB RAM, WSL2,
driver 596.36). **Decision: stay on Ollama.** Read this before testing them again.

## In short

- **[Strata](https://github.com/Niko1221/Strata)** (0.2.48, MIT): engine and desktop app for NVIDIA, AMD,
  Intel and Mac. No gain over Ollama on Muse Glimmer: same generation speed, 4 GB more VRAM.
- **[Basalt](https://github.com/jesdga95/basalt)** (0.12.0, MIT): started from Strata's code, NVIDIA Blackwell
  only, own `.basalt` model files. About 1.6x Ollama's generation speed on the `code-quality` model.
- **Why not Basalt now:** `code-fast`, the everyday model, isn't in its model list; no Ollama API
  (OpenAI and Anthropic only); Ollama can't unload it to make room; two crashes on Qwen4. And speed
  isn't what limits the use of this GPU: the work PC can't reach it when its VPN is on.
- **Look again if** a local coding agent gets used for hours a day, or Basalt supports the `code-fast` model.

Only download Strata from its GitHub releases or `ghcr.io/niko1221/strata`. Users reported malware on
`strata-ai[.]net`, a fake site (issues #8547 and #11468).

## Results

Frozen prompts of `prompts/`, 32k context, one run per row (3 seeds for `code`). Client-side speeds, so
not comparable with `history.md`. `design~` is the raw keyword score, not reviewed by hand.

### Muse Glimmer 1.5 30B, the model behind `code-quality`

| Engine | Effort | gen tok/s | prefill tok/s | tokens | wall s | VRAM MiB | code | total |
|---|---|---|---|---|---|---|---|---|
| Ollama 0.40.26 | low | 81.0 | 1324 | 6218 | 88 | 19970 | 26/39 | 32/35 |
| Strata | low | 89.1 | 3339 | 5715 | 69 | 24004 | 20/39 | 31/35 |
| Basalt | low | 140.6 | 4924 | 5326 | 41 | 19140 | 24/39 | 30/35 |
| Ollama 0.40.26 | xhigh | 79.5 | 1327 | 38675 | 498 | 20004 | 39/39 | 33/35 |
| Strata | xhigh | 75.4 | 3604 | 36267 | 486 | 23993 | 39/39 | 34/35 |
| Basalt | xhigh | 130.6 | 4782 | 42249 | 327 | 19231 | 39/39 | 33/35 |

- Ollama and Strata ran the same main weights (Meta's INT4-Q4_K GGUF, same SHA-256). Basalt ran its NVFP4 file.
- Basalt + `task-tiny` + `mxbai-embed-large` fit together: 22307 MiB used.
- `reasoning_effort: "none"` did not stop the thinking on Strata or Basalt (one try each).

### Qwen4-35B-A3B, too big for Ollama here (61 % on GPU, 78 tok/s, review of 2026-12-05)

| Engine | Effort | gen tok/s | prefill tok/s | tokens | wall s | VRAM MiB | code | total |
|---|---|---|---|---|---|---|---|---|
| Strata, Balanced | low | 154.3 | 3893 | 63063 | 413 | 23391 | 26/39 | 32/35 |
| Basalt, NVFP4 | low | 261.5 | 7102 | 38775 | 151 | 21584 | 33/39 | 30/35 |
| Basalt + LoRA | low | 270.3 | 12776 | 31182 | 117 | 21532 | 34/39 | 32/35 |
| Strata, Balanced | high | 152.3 | 4870 | 83247 | 550 | 23468 | 27/39 | 30/35 |
| Basalt, `ple-io: ram` | high | 318.1 | 13037 | 67514 | 214 | 21280 | 32/39 | 31/35 |
| Basalt + LoRA, `ple-io: ram` | high | 317.2 | 12546 | 42828 | 137 | 21317 | 30/39 | 31/35 |

- **Quality:** below Muse Glimmer at `xhigh` on code (39/39). Gaps of 1 or 2 points on the total are noise.
- **Crashes:** Basalt stopped twice at effort `high` with the default `ple-io: direct`
  (`verify: a device wait timed out (mid chain: kind 1, line 290)`), then restarted on the next request.
  No crash in the 18 answers after switching to `ple-io: ram`. Likely, not proven, to be the fix: similar
  timeouts are reported upstream (issues #3441 and #2454), one of them with driver 621.47.
- **LoRA** ([opencode-adapted](https://huggingface.co/harness-hub/Qwen4-35B-A3B-opencode-adapted), 27 MB): 20 % fewer
  tokens at `low`, 37 % at `high`, no clear effect on quality. It is trained for OpenCode, which was not tested.

### Compared with the articles that started this

[Strata ou Basalt](https://tazmenworld.com/2026/12/30/strata-ou-basalt-ia-locale/) (RTX 5070 Ti 16 GB, Qwen4, 32K
context): Basalt 295 tok/s, Strata 175, ratio 1.7. Here at `high`: 318 and 152, ratio 2.1. Same ranking, and no quality
gap on either side. The article doesn't mention Ollama. The [LoRA article](https://tazmenworld.com/2026/12/30/optimiser-qwen-4-opencode-lora/)
measured 42 % fewer tokens inside OpenCode.

## Doing it again

The test containers, images and models were deleted. About 20 GB to download for Basalt with Muse Glimmer,
34 GB more for Qwen4. Speed was limited per connection: `aria2c -x8` was several times faster than `curl`.

**Basalt.** No published image. Put the release archive, renamed `basalt.tar.gz`, beside this Dockerfile
(check its SHA-256 on the release page):

```dockerfile
FROM nvcr.io/nvidia/cuda:13.2.1-runtime-ubuntu24.04
COPY --from=ghcr.io/astral-sh/uv:latest /uv /usr/local/bin/uv
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates python3 && rm -rf /var/lib/apt/lists/*
ADD basalt.tar.gz /tmp/x/
RUN mv /tmp/x/* /opt/basalt && cd /opt/basalt && UV_PYTHON=/usr/bin/python3 UV_PYTHON_DOWNLOADS=never uv sync --frozen && chmod -R a+rX /opt/basalt && mkdir -p /data /models && chown 1000:1000 /data
ENV HOME=/data PATH=/opt/basalt/bin:$PATH PYTHONDONTWRITEBYTECODE=1
WORKDIR /opt/basalt
USER 1000:1000
ENTRYPOINT ["basalt"]
```

The CUDA image must not be newer than the driver: `13.4.3`, used by Basalt's own Dockerfile, refuses to start with
596.36 (CUDA 13.2). Then, with [the model file](https://huggingface.co/jesdga/Muse-Glimmer-1.5-Basalt) in a volume:

```bash
docker run -d --name bench-basalt --gpus all -p 127.0.0.1:18082:8080 --ulimit memlock=-1:-1 \
  -v bench-basalt-data:/data -v bench-models:/models:ro bench-basalt \
  serve /models/Muse-Glimmer-1.5-30B-NVFP4.basalt --alias muse --kv int8 --max-context 32768 \
  --host 0.0.0.0 --api-key bench-local-only-0123456789
```

For Qwen4, use a JSON config with `"ple-io": "ram"` (it needs about 10 GB more RAM). A LoRA is a second entry with
`"base"` and `"adapter"`; keep `adapter_config.json` beside the adapter.

**Strata.** Official image, which downloads the model itself:

```bash
docker run -d --name bench-strata --gpus all -p 127.0.0.1:18081:8080 --ulimit memlock=-1:-1 --shm-size 2g \
  -v bench-strata-data:/data -e PRESET=muse -e FAMILY=glimmer -e MODEL=INT4-Q4_K -e CONTEXT=32k -e PARALLEL=1 \
  -e VISION=off -e API_KEY=bench-local-only-0123456789 ghcr.io/niko1221/strata:latest-cuda13
```

Give each model its own `PRESET`, or the second one refuses to start. For Qwen4: `FAMILY=qwen4-35b-a3b`, `MODEL=Balanced`.

**Measure.** Stop the other models (`ollama stop`), wait for `"loaded": true` on `/health`, then:

```bash
.claude/scripts/bench_openai.py basalt-muse-low http://host.docker.internal:18082 muse low 64 --key bench-local-only-0123456789
.claude/scripts/grade.sh benchmarks/runs/<date>_engines
```

Raw answers and logs of this test: `benchmarks/runs/2026-12-31_engines/` (git-ignored, this machine only).
