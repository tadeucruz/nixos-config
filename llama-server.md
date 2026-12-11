# llama-server

`llama-server` comes from `home/programs/llama-cpp.nix`. `LLAMA_ARG_HOST=0.0.0.0`
and `LLAMA_ARG_PORT=9931` are set there, so the port is implicit and peers reach
the server over the tailnet. Always pass `--jinja` for tool calling and
`--alias` so clients (pi/opencode) resolve the model id.

Weights land in `~/.cache/llama.cpp` (`-hf` downloads on first run).

## local-ai

`local-ai <model>` (from `home/programs/llama-cpp.nix`) picks the quant, context
and flags for the current hostname, kills a stale `llama-server`, and runs in the
foreground. Single-user, so it always uses `-np 1` and `-c` is the full
per-request context.

| Host | `qwen3.8` | `qwen4` | `qwen3.5` | effort / think budget |
| --- | --- | --- | --- | --- |
| citadel | `UD-Q4_K_XL`, 500k | `UD-IQ2_XXS`, 500k | `MTP-Q5_K_M`, 500k | `medium` / 3072 (`qwen4`: template default, 3072) |
| normandy | `UD-Q3_K_XL`, 500k | `UD-IQ2_XS`, 500k | `MTP-IQ4_XS`, 500k | `medium` / 2048 (`qwen4`: template default, 2048) |
| prothean | `UD-Q2_K_XL`, 500k | `UD-IQ1_S`, 500k | `MTP-IQ2_M`, 500k | `low` / 512 |

`qwen4` refuses to start below llama.cpp 1.1.1 (missing `qwen4` pre-tokenizer).

### Reasoning effort

The template defaults to `reasoning_effort='xhigh'` when nothing sets it, and
xhigh injects "think carefully… consider plausible alternatives" into the system
prompt. On a dense 27B at ~13 tok/s (normandy) that is minutes of CoT before the
first token of the answer, and in agent loops it never converges. `local-ai`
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

```bash
llama-server -hf unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XS \
  --load-mode mmap --lazy-mode on \
  --spec-type draft-mtp --spec-draft-n-max 2 \
  -c 500000 --jinja -fa on --cache-type-k q8_0 --cache-type-v q8_0 \
  --alias unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XS \
  --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0.0
```

`UD-IQ3_XXS` (17.2 GB) só com `sudo sysctl iogpu.wired_limit_mb=20480`.

### prothean (RTX 3060, 6 GB + 14 GB RAM)

Só `UD-IQ1_S` (9.8 GB) cabe, e sem folga: qualidade cai pra 89.6% contra 95.3%
do BF16 e quants 1-bit tendem a loopar. Serve pra validar, não como driver.

```bash
llama-server -hf unsloth/Qwen4-35B-A3B-GGUF:UD-IQ1_S \
  --load-mode mmap --lazy-mode on -ot per_layer_token_embd=CPU \
  --spec-type draft-mtp --spec-draft-n-max 2 \
  -c 500000 --jinja -fa on --cache-type-k q8_0 --cache-type-v q8_0 \
  --fit on --fit-ctx 500000 --fit-target 512 \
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

## Qwen3.8-27B

Dense 27B, 256K de contexto (1M via YaRN), com visão. Roda no llama.cpp 1.1.0
(arquitetura `qwen35`), então não depende do 1.1.1 que o Qwen4 exige.

Requisitos (RAM+VRAM): 1-bit 7-8 GB, 2-bit 9-11, 3-bit 12-14, 4-bit 16-19,
6-bit 23-26, 8-bit 31 GB.

### citadel (RX 7900 XT, 20 GB) — medido

`UD-Q4_K_XL`, `-c 500000`, **~17 tok/s** de decode (medido em 64k; o KV de
500k é maior, então espere menos folga de VRAM). Sem espaço pra MTP.

```bash
llama-server -hf unsloth/Qwen3.8-27B-GGUF:UD-Q4_K_XL \
  -np 1 \
  -c 500000 --jinja -fa on --cache-type-k q8_0 --cache-type-v q8_0 \
  --alias unsloth/Qwen3.8-27B-GGUF:UD-Q4_K_XL \
  --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0.0 \
  --reasoning-effort medium --reasoning-budget 3072 --no-reasoning-preserve
```

### prothean (RTX 3060, 6 GB + 14 GB RAM) — medido

`UD-Q2_K_XL`, **~4.2 tok/s** (medido em 16k; a 500k o `--fit` manda mais
camadas pra RAM). Serve pra teste, não pra trabalho — o Qwen4 no mesmo host é
mais rápido (3B ativos).

O `--fit-target 512` reserva só 512 MB pro driver, então o `--fit` empurra o
máximo de camadas pra VRAM e o resto fica na RAM. Effort
`low`/budget 512 porque a 4 tok/s cada mil tokens de CoT custa 4 minutos.

```bash
llama-server -hf unsloth/Qwen3.8-27B-GGUF:UD-Q2_K_XL \
  -np 1 \
  -c 500000 --jinja -fa on --cache-type-k q8_0 --cache-type-v q8_0 \
  --fit on --fit-ctx 500000 --fit-target 512 \
  --alias unsloth/Qwen3.8-27B-GGUF:UD-Q2_K_XL \
  --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0.0 \
  --reasoning-effort low --reasoning-budget 512 --no-reasoning-preserve
```

### normandy (M4 Pro, 24 GB unified) — não testado

Metal enxerga 17.8 GB e o 4-bit (16-19 GB) fica no limite, então comece pelo
3-bit (12-14 GB).

```bash
llama-server -hf unsloth/Qwen3.8-27B-GGUF:UD-Q3_K_XL \
  -np 1 \
  -c 500000 --jinja -fa on --cache-type-k q8_0 --cache-type-v q8_0 \
  --alias unsloth/Qwen3.8-27B-GGUF:UD-Q3_K_XL \
  --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0.0 \
  --reasoning-effort medium --reasoning-budget 2048 --no-reasoning-preserve
```

### Qwen3.8 notes

- **`-np 1` importa**: o default é 4 slots e o llama.cpp divide o `-c` entre
  eles — sem isso `-c 500000` entrega 16k por requisição.
- MTP (`--spec-type draft-mtp --spec-draft-n-max 2`) dá ~1.3x decode mas pede
  1-2 GB de folga; no citadel só com o contexto reduzido.
- Sampling: thinking `temp=1.0 top_p=0.95 top_k=20 min_p=0`; non-thinking
  `temp=0.7 top_p=0.80 presence_penalty=1.5`.
- Reasoning effort via `--reasoning-effort` (`xhigh` default, `medium`, `low`);
  ver [Reasoning effort](#reasoning-effort).
- Qwen4 é melhor em coding agentic (DeepSWE 61.8 vs 42.2) e mais rápido; Qwen3.8
  ganha em contexto e visão, e roda em qualquer host.

## Qwen3.5-9B (Defiant Fable, DavidAU)

`DavidAU/Qwen3.5-9B-The-Defiant-Fable-Uncensored-Heretic-NEO-IMATRIX-MAX-MTP-GGUF`.
Dense 9B, 256K de contexto, arch `qwen35` com `nextn_predict_layers = 1` (MTP
embutido) — roda no llama.cpp 1.1.0, sem bump de versão.

Os nomes dos arquivos não seguem o padrão `<repo>:<quant>` que `-hf` resolve, então
o `local-ai` passa `--hf-repo` + `--hf-file`, e o `--alias` (que tem que casar com
os clientes) vira `<repo>:MTP-<quant>`.

- KV cache: 4 kv-heads × 256 dim × 33 camadas em q8_0 ≈ 72 KB/token, ou seja
  ~0,59 GB em 8k de contexto.
- `--spec-type draft-mtp --spec-draft-n-max 2`: ganho real só se a aceitação
  passar de 50%, e degrada com temp > 1 (o autor recomenda temp ≤ 1).
- Prothean: `MTP-IQ2_M` (4,94 GB) + KV de 8k cabe inteiro na 3060 com
  `--fit-target 512` e `--no-mmproj` (o mmproj de 0,92 GB gastaria VRAM à toa).

### prothean (RTX 3060, 6 GB)

```bash
llama-server --hf-repo DavidAU/Qwen3.5-9B-The-Defiant-Fable-Uncensored-Heretic-NEO-IMATRIX-MAX-MTP-GGUF \
  --hf-file Qwen3.5-9B-The-Defiant-Fable-Uncnr-Heretic-NEO-MAX-MTP-IQ2_M.gguf \
  -np 1 -c 500000 --jinja -fa on --cache-type-k q8_0 --cache-type-v q8_0 \
  --fit on --fit-ctx 500000 --fit-target 512 --no-mmproj \
  --spec-type draft-mtp --spec-draft-n-max 2 \
  --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0.0 \
  --reasoning-effort low --reasoning-budget 512 --no-reasoning-preserve \
  --alias DavidAU/Qwen3.5-9B-The-Defiant-Fable-Uncensored-Heretic-NEO-IMATRIX-MAX-MTP-GGUF:MTP-IQ2_M
```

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
