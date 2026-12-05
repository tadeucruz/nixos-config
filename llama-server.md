# llama-server

`llama-server` comes from `home/programs/llama-cpp.nix`. `LLAMA_ARG_HOST=0.0.0.0`
and `LLAMA_ARG_PORT=9931` are set there, so the port is implicit and peers reach
the server over the tailnet. Always pass `--jinja` for tool calling and
`--alias` so clients (pi/opencode) resolve the model id.

Weights land in `~/.cache/llama.cpp` (`-hf` downloads on first run).

Model facts: 32 layers, only 8 full-attention (4 KV heads, head_dim 256), KV
costs ~32 KB/token — context is cheap, weights are not.

### normandy (MacBook, M4 Pro, 24 GB)

BF16 (18.4 GB) does not fit: no room for macOS plus KV. Use Q8_0 (9.8 GB) or
Q4_K_M (5.8 GB). Raise the Metal wired limit only if Q8 + large context runs out
of memory (resets on reboot).

```bash
# daily driver
llama-server -hf ornith-ai/Ornith-1.5-9B-GGUF:Q4_K_M \
  -c 65536 --jinja -fa on --cache-type-k q8_0 --cache-type-v q8_0 \
  --alias ornith-ai/Ornith-1.5-9B-GGUF:Q4_K_M \
  --temp 0.6 --top-p 0.95 --top-k 20 --presence-penalty 0.0

# higher quality, smaller context
llama-server -hf ornith-ai/Ornith-1.5-9B-GGUF:Q8_0 \
  -c 32768 --jinja -fa on --cache-type-k q8_0 --cache-type-v q8_0 \
  --alias ornith-ai/Ornith-1.5-9B-GGUF:Q8_0 \
  --temp 0.6 --top-p 0.95 --top-k 20 --presence-penalty 0.0

# only if Q8 + 32k still fails
sudo sysctl iogpu.wired_limit_mb=20480
```

### citadel (AMD, ROCm)

```bash
llama-server -hf ornith-ai/Ornith-1.5-9B-GGUF:Q8_0 \
  -c 131072 --jinja -fa on --cache-type-k q8_0 --cache-type-v q8_0 \
  --alias ornith-ai/Ornith-1.5-9B-GGUF:Q8_0 \
  --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0.0 --presence-penalty 1.5
```

### prothean (NVIDIA, CUDA)

```bash
llama-server -hf ornith-ai/Ornith-1.5-9B-GGUF:Q4_K_M \
  -c 65536 --jinja -fa on \
  --alias ornith-ai/Ornith-1.5-9B-GGUF:Q4_K_M \
  --temp 0.6 --top-p 0.95 --top-k 20 --presence-penalty 0.0
```

### Notes

- This build's `--flash-attn` takes a value (`on|off|auto`, default `auto`), so
  `-fa on` — bare `--flash-attn` swallows the next flag.
- Sampling: general tasks `temp=1.0 presence_penalty=1.5`; precise coding
  `temp=0.6 presence_penalty=0`.
- `-c 262144` is the trained maximum, not a practical default: 262144 pushes KV
  to ~8 GB and is only realistic on citadel with quantized cache.
- Vision: add `--mmproj` with `mmproj-Ornith-1.5-9B-BF16.gguf` (~0.9 GB VRAM).
- `--reasoning-format deepseek` puts the `<think|>` trace in
  `message.reasoning_content` (default is `auto`, same effect). Without it the
  tokens land in `content` and pi shows the whole CoT as the answer.
- pi hides thinking behind its own toggle: it sends
  `chat_template_kwargs.enable_thinking`, which the model's template honors, so
  the server flag is only a default.
- `--alias` must equal the `id` in `home/programs/pi/models.json`
  (`ornith-ai/Ornith-1.5-9B-GGUF:<QUANT>`), otherwise pi lists a model the
  server does not advertise.

## Qwen4-35B-A3B

MoE 35B total / 3B ativos, contexto nativo 1M, Apache 2.0. Requer llama.cpp
**>= 1.1.1**: a 1.1.0 conhece a arquitetura `qwen4exp` mas não o pre-tokenizer
`qwen4`, e falha com `unknown pre-tokenizer type: 'qwen4'`. O bump entrou no
master do nixpkgs em 2026-12-04; o `nixos-unstable` ainda estava em 1.1.0 em
2026-12-01, então `nix flake update nixpkgs` resolve quando o canal alcançar —
sem override de hash no repo.

O engram (20B de n-gram, último shard do GGUF) fica no SSD:
`--load-mode mmap --lazy-mode on -ot per_layer_token_embd=CPU` mantém só os
pesos ativos na VRAM/RAM. O MTP vem embutido em todos os quants, então
`--spec-type draft-mtp --spec-draft-n-max 2` (~1.3x decode) não precisa de
arquivo draft separado.

### citadel (RX 7900 XT, 20 GB)

`UD-IQ3_XXS`: 17.2 GB de pesos, download 28.7 GB.

```bash
llama-server -hf unsloth/Qwen4-35B-A3B-GGUF:UD-IQ3_XXS \
  --load-mode mmap --lazy-mode on -ot per_layer_token_embd=CPU \
  --spec-type draft-mtp --spec-draft-n-max 2 \
  -c 32768 --jinja -fa on --cache-type-k q8_0 --cache-type-v q8_0 \
  --fit on --fit-ctx 32768 \
  --alias unsloth/Qwen4-35B-A3B-GGUF:UD-IQ3_XXS \
  --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0.0
```

### normandy (M4 Pro, 24 GB unified)

Metal só enxerga 17.8 GB por default, então `UD-IQ4_XS` (20.5 GB) não cabe.
`UD-IQ2_XS`: 13.0 GB, download 24.5 GB. Sem `-ot ...=CPU` — memória unificada,
não economiza nada.

```bash
llama-server -hf unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XS \
  --load-mode mmap --lazy-mode on \
  --spec-type draft-mtp --spec-draft-n-max 2 \
  -c 32768 --jinja -fa on --cache-type-k q8_0 --cache-type-v q8_0 \
  --alias unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XS \
  --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0.0
```

`UD-IQ3_XXS` (17.2 GB) só com `sudo sysctl iogpu.wired_limit_mb=20480` e
contexto menor (`-c 16384`).

### prothean (RTX 3060, 6 GB + 14 GB RAM)

Só `UD-IQ1_S` (9.8 GB) cabe, e sem folga: qualidade cai pra 89.6% contra 95.3%
do BF16 e quants 1-bit tendem a loopar. Serve pra validar, não como driver.

```bash
llama-server -hf unsloth/Qwen4-35B-A3B-GGUF:UD-IQ1_S \
  --load-mode mmap --lazy-mode on -ot per_layer_token_embd=CPU \
  --spec-type draft-mtp --spec-draft-n-max 2 \
  -c 8192 --jinja -fa on --cache-type-k q8_0 --cache-type-v q8_0 \
  --fit on --fit-ctx 8192 --fit-target 512 \
  --alias unsloth/Qwen4-35B-A3B-GGUF:UD-IQ1_S \
  --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0.01 --presence-penalty 1.5
```

### Qwen4 notes

- Sampling: thinking `temp=1.0 top_p=0.95 top_k=20 min_p=0`; non-thinking
  `temp=0.7 top_p=0.80 presence_penalty=1.5`.
- Quants pequenos (`UD-IQ1_*`, `UD-IQ2_XXS`) loopam: `--min-p 0.01
  --presence-penalty 1.5`.
- `--fit on` deixa o llama.cpp ajustar layers/contexto à VRAM; `--fit-ctx` é o
  mínimo de contexto aceitável.
- Trocar a precisão do engram: `--ple <engram.gguf>` (pasta `engram/` do repo
  HF); Q8_0 reduz ~6% de KLD sobre o IQ4_NL padrão.
- `--alias` precisa casar com o `id` em `home/programs/pi/models.json` e
  `home/programs/opencode.nix`.
