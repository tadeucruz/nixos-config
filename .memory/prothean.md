# Prothean

- DELL laptop (iGPU amdgpu + dGPU NVIDIA, Prime offload), CUDA, gaming profile.
- SSH: `ssh prothean` (user `tadeucruz`).

## Hardware (2026-12-05)

- NixOS 27.05 (Axolotl), kernel 7.3.7.
- CPU: AMD Ryzen 7 6800H, 8C/16T.
- RAM: 14 GiB + 7.4 GiB zram swap (~8.7 GiB disponível em idle).
- dGPU: NVIDIA RTX 3060 Laptop, **6 GB** (`10DE:2560`), driver 620.73.04, CC 8.6.
- iGPU: Radeon 680M (`1002:1681`), usada pelo desktop via Prime offload.
- Disk: 931.5G Netac NVMe 1TB.
- llama.cpp: 1.1.1 (nixpkgs-unstable), CUDA backend.

## Power (2026-11-08)

- Symptom: suspended on idle even with lid settings; slept from 22h16 (07/11 15:34 → 08/11 13:50).
- Cause: `powerdevilrc` missing `AutoSuspendAction` in profiles → Plasma default suspends on idle; old fix (`stay-awake-ac.nix`) only covered lid on AC.
- Fix: `hosts/prothean/stay-awake.nix` — logind ignores lid (all sources) and `IdleAction`; PowerDevil (AC/battery/lowBattery) with `autoSuspend.action = "nothing"` and lid only turns off screen.
- Commit: `9dadb07` (`make check` OK). Critical battery action stays at default (data protection).
- `local-ai`: `qwen4` (UD-IQ1_S) por padrão; `ornith-1.5` = Ornith-1.5-9B Q4_K_M.
