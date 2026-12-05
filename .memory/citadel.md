# Citadel

- Desktop (ASRock). NixOS 27.05 (Axolotl), kernel 7.4.0-rc5.
- SSH: `ssh citadel` (user `tadeucruz`).
- CPU: AMD Ryzen 7 7800X3D, 8C/8T (SMT off), até 5.05 GHz.
- RAM: 30 GiB + 15 GiB zram swap.
- GPU: ASRock Radeon RX 7900 XT (Navi 31, `1002:744C`, subsys `1849:5308`),
  **20 GB VRAM** (21,458,059,264 B), PCIe 16 GT/s. ROCm.
- Disks: 3x 1.8T NVMe (Samsung 990 PRO 2TB, Kingston SFYRD2000G,
  Samsung 990 PRO 2TB).
- llama.cpp: 1.1.0 (build 12774, commit 1715275), ROCm backend.
