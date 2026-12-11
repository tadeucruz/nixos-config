# llama-server

`llama-server` comes from `home/programs/llama-cpp/default.nix`. `LLAMA_ARG_HOST=0.0.0.0`
and `LLAMA_ARG_PORT=9931` are set there, so the port is implicit and peers reach
the server over the tailnet. Always pass `--jinja` for tool calling and
`--alias` so clients (pi/opencode) resolve the model id.

Weights land in `~/.cache/llama.cpp` (`-hf` downloads on first run).

## local-ai

`local-ai <model>` (from `home/programs/llama-cpp/default.nix`) picks the quant, context
and flags for the current hostname, kills a stale `llama-server`, and runs in the
foreground. Single-user, so it always uses `-np 1` and `-c` is the full
per-request context.

| Host | `qwen4` | `ornith-1.5` | effort / think budget |
| --- | --- | --- | --- |
| citadel | `UD-IQ2_XXS`, 500k | `Q4_K_M`, 500k | `medium` / 3072 (`qwen4`: template default, 3072) |
| normandy | `UD-IQ2_XS`, 500k | `Q8_0`, 500k | `medium` / 2048 (`qwen4`: template default, 2048) |
| prothean | `UD-IQ1_S`, 500k | `Q4_K_M`, 500k | `low` / 512 |

No model argument runs `qwen4`. `qwen4` needs llama.cpp >= 1.1.1 (the `qwen4`
pre-tokenizer); every host here runs 1.1.1 or newer.

### Reasoning effort

The template defaults to `reasoning_effort='xhigh'` when nothing sets it, and
xhigh injects "think carefully… consider plausible alternatives" into the system
prompt. That is minutes of CoT before the first token of the answer on a slow
host, and in agent loops it never converges. `local-ai`
therefore passes `--reasoning-effort medium` (medium injects no instruction at
all), `--reasoning-budget <tokens>` as a hard ceiling on the think trace, and
`--no-reasoning-preserve` so the previous turns' CoT is not replayed.

Only `low`, `medium` and `xhigh` are valid for this template — `high` is remapped
to `xhigh` and anything else raises a template exception (`minimal`, `max`).

Qwen4's (compat) template is a different set: it accepts `xhigh`, `high`, `low`
and `off` only, so `medium` raises `Unexpected reasoning effort medium`. It also
raises when `enable_thinking=false` arrives with any effort other than `off`, so
no server-side default can be safe there: `local-ai` sends no
`--reasoning-effort` for `qwen4` and lets the template fall back to its own
`high`. `--reasoning-budget` still caps the think trace; `prothean` passes `low`
because its 1-bit quant needs the shorter trace to stay coherent.

pi picks per session (`/thinking`) because it sends `reasoning_effort` through
`chat_template_kwargs`; opencode's local models declare
`capabilities.reasoning.effort` and fall back to the server default.

## Notes

- This build's `--flash-attn` takes a value (`on|off|auto`, default `auto`), so
  `-fa on` — bare `--flash-attn` swallows the next flag.
- `-np 1` for single-user: the default is 4 slots and llama.cpp splits `-c`
  across them, so `-c 500000` would give 16k per request.
- `--reasoning-format deepseek` puts the think trace in
  `message.reasoning_content` (default is `auto`, same effect). Without it the
  tokens land in `content` and pi shows the whole CoT as the answer.
- pi hides thinking behind its own toggle: with `thinkingFormat: "chat-template"`
  it sends `chat_template_kwargs` (`enable_thinking`, `reasoning_effort`,
  `preserve_thinking: false`). The `qwen-chat-template` format would ignore
  effort and hardcode `preserve_thinking: true`.
- `maxTokens`/`output` stay at a quarter of the context (`8192`/`16384`/`2048`):
  prompt + completion must fit `-c`, otherwise llama.cpp shifts the context and
  drops the system prompt (and with it the effort instruction).
- `--alias` must equal the `id` in `home/programs/pi/models.json` and the model
  key in `home/programs/opencode.nix`, otherwise the clients list a model the
  server does not advertise.

## Qwen4-35B-A3B

MoE 35B total / 3B ativos, contexto nativo 1M, Apache 2.0. Requer llama.cpp
**>= 1.1.1**: a 1.1.0 conhece a arquitetura `qwen4exp` mas não o pre-tokenizer
`qwen4`, e falha com `unknown pre-tokenizer type: 'qwen4'`. O bump entrou no
master do nixpkgs em 2026-12-04; o `nixos-unstable` ainda estava em 1.1.0 em
2026-12-01, então `nix flake update nixpkgs` resolve quando o canal alcançar —
sem override de hash no repo.

O engram (20B de n-gram, último shard do GGUF) fica no SSD:
`--load-mode mmap --lazy-mode on` mantém só os pesos ativos na VRAM/RAM. O MTP
vem embutido em todos os quants, então
`--spec-type draft-mtp --spec-draft-n-max 2` (~1.3x decode) não precisa de
arquivo draft separado.

### citadel (RX 7900 XT, 20 GB)

`UD-IQ2_XXS`: 9.8 GB de experts, download 23.4 GB. É o único quant que cabe
inteiro com 500k de contexto: com KV `q4_0` (2.7 GB) os 256 experts ficam na
VRAM e o decode fica ~105 t/s; `UD-IQ2_XS` e `UD-IQ2_M` estouram e derramam
experts pra RAM (10-60 t/s).

```bash
llama-server -hf unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XXS \
  --load-mode mmap --lazy-mode on \
  --spec-type draft-mtp --spec-draft-n-max 2 \
  -c 500000 --jinja -fa on --cache-type-k q4_0 --cache-type-v q4_0 \
  --fit on --fit-ctx 500000 \
  --alias unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XXS \
  --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0.0
```

Não passe `-ot` junto com `--fit`: o `common_params_fit_impl` aborta com
`tensor_buft_overrides already set by user` e o `--fit` vira no-op silencioso
(o `--lazy-mode` já lê o engram sob demanda).

### normandy (M4 Pro, 24 GB unified)

Metal só enxerga 17.8 GB por default, então `UD-IQ4_XS` (20.5 GB) não cabe.
`UD-IQ2_XS`: 13.0 GB, download 24.5 GB. Sem `-ot ...=CPU` — memória unificada,
não economiza nada.

**Metal funciona, mas com teto de memória**: o macOS limita a memória GPU
(~17.8 GB de wired por default), então `-ngl 99` morre com
`kIOGPUCommandBufferCallbackErrorOutOfMemory` (que aparece como
`Compute error` ret -3 no decode). O ponto ótimo medido é **`-ngl 20`**
(decode 14.8 t/s vs 13.2 CPU-only; 25 já decai, 40+ estoura). MTP piora aqui:
a aceitação do draft cai pra 17% e o decode vai a 3.6 t/s.

```bash
llama-server -hf unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XS \
  --load-mode mmap --lazy-mode on --n-gpu-layers 20 --no-mmproj \
  -c 500000 --jinja -fa on --cache-type-k q8_0 --cache-type-v q8_0 \
  --alias unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XS \
  --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0.0
```

`UD-IQ3_XXS` (17.2 GB) só com `sudo sysctl iogpu.wired_limit_mb=20480`.

### prothean (RTX 3060, 6 GB + 14 GB RAM)

Só `UD-IQ1_S` (9.8 GB) cabe, e mesmo assim **só na RAM**: llama.cpp tenta alocar
o buffer completo de tensores na GPU mesmo com `--load-mode mmap`, e 6 GB não
bastam. `--n-gpu-layers 0` força CPU-only (decode ~8.5 t/s). `-ot` conflita com
`--fit` (aborta com `tensor_buft_overrides already set`), e MTP falha no init do
ctx — sem `--spec-type draft-mtp`. Serve pra validar, não como driver.

```bash
llama-server -hf unsloth/Qwen4-35B-A3B-GGUF:UD-IQ1_S \
  --load-mode mmap --lazy-mode on --n-gpu-layers 0 --no-mmproj \
  -c 500000 --jinja -fa on --cache-type-k q8_0 --cache-type-v q8_0 \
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
- `local-ai` também passa `--reasoning-effort medium --reasoning-budget <n>
  --no-reasoning-preserve` (ver [Reasoning effort](#reasoning-effort)); os
  comandos crus acima os omitem por brevidade.

## Ornith-1.5-35B-A3B (citadel)

MoE 35B total / 3B ativos, arch `qwen35moe` (llama.cpp 1.1.0 já suporta). Contexto
**nativo 262144**; YaRN (`factor 4`) estende pra ~1M, mas é estático — o fator
vale pra todo request, inclusive os curtos. O perfil do citadel aceita esse custo
pra ter 1M sempre disponível.

Arch é híbrida: `full_attention_interval=4` sobre 41 blocks, ou seja só **10
camadas têm KV**; as outras 31 são `linear_attention` com estado fixo. Por isso o
KV fica barato mesmo em 256k:

| KV | @256k | @1M |
| --- | --- | --- |
| f16 | 5.4 GB | 21.5 GB |
| q8_0 | 2.9 GB | 11.4 GB |
| q4_0 | 1.5 GB | 6.0 GB |

`Q4_K_M` (21.7 GB) não cabe nos 20 GB da 7900 XT com KV nenhum, então o perfil
roda em `--cpu-moe`: todos os experts na RAM (~490 MB por camada) e só atenção +
KV na VRAM. Sem MTP — o draft exigiria um segundo KV de 1M. Se quiser 256k sem
YaRN, `--n-cpu-moe 12` deixa ~2.8 GB de folga (8 deixavam só 0.85 GB e o
`cudaMalloc` dos compute buffers falhava).

### Números

Needle-in-haystack 4/4 a 97% da janela e 4/4 a ~900k com YaRN. Prefill medido:
**~920 tok/s a 99k**, **~286 tok/s a 900k** — o custo fica entre linear e O(n²)
justamente porque 31 das 41 camadas são recurrent. 1M cheio ≈ 60 min de prefill.

### 500k (padrão no citadel, YaRN scale 4)

Contexto nativo é 262144; `--rope-scale 4` estende pra ~1M, mas o servidor roda
500k pra caber no KV da 7900 XT.

```bash
llama-server -hf ornith-ai/Ornith-1.5-35B-A3B-GGUF:Q4_K_M \
  -np 1 -c 500000 \
  --rope-scaling yarn --rope-scale 4 --yarn-orig-ctx 262144 \
  --cpu-moe --load-mode mmap --lazy-mode on --no-mmproj \
  -fa on -ctk q8_0 -ctv q8_0 \
  --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0.0
```

Sem `--spec-type draft-mtp`: o draft teria um KV de 500k próprio. Se a alocação
do KV falhar, `-ctk q4_0 -ctv q4_0` derruba de 11.4 pra 6.0 GB.
