# Secrets (agenix)

All secrets are encrypted with [agenix](https://github.com/ryantm/agenix) to a
single shared **post-quantum** age key (`mlkem768x25519`, age >= 1.3). The public
key lives in `agenix-rules.nix`; the private key is stored in Bitwarden.

## Key locations

One path on every machine (Linux and macOS): `~/.config/age/keys.txt`. The user
owns the file (mode `0600`); agenix decrypts as root (systemd on NixOS, launchd
on macOS), so no sudo is needed to manage the key.

The `agenix` module decrypts to `/run/agenix/<name>` (owned by the target user
when needed). Home Manager only consumes values that are already decrypted at
the system level.

## Post-quantum key

The current recipient is a post-quantum hybrid key (`mlkem768x25519`, ML-KEM-768
+ X25519), generated with `age-keygen -pq` (age >= 1.3). The previous X25519-only
key is retired: anything still encrypted to it counts as compromised and must be
re-encrypted **and** its value rotated, because the old ciphertext was public.

Generate a replacement (never commit it):

```bash
nix shell nixpkgs#age -c age-keygen -pq -o ~/age-pq.key
```

An age identity file may hold several keys, one per line. During a migration a
host identity can keep both the old and the new PQ key, so the host can decrypt
old and new ciphertext until the old line is removed.

## Editing a secret

```bash
cd secrets
agenix -i ~/.config/age/keys.txt -e <file>.age
```

## Rotating a value (no old identity needed)

`agenix -e` replaces the cleartext directly when stdin is not a terminal, then
re-encrypts to the current recipients. This rotates a value without decrypting
the old file:

```bash
cd secrets
read -rsp 'new value: ' VAL; echo
printf '%s' "$VAL" | agenix -e <file>.age
unset VAL
```

For a fresh multiline file (e.g. `nix.conf`), remove it first so `agenix -e`
opens `$EDITOR` on empty content instead of trying to decrypt:

```bash
cd secrets
rm <file>.age
agenix -e <file>.age   # paste the value, save, quit
```

## Adding a secret

1. Add the file to `agenix-rules.nix`:
   ```nix
   "my-token.age".publicKeys = [ key ];
   ```
2. Create it:
   ```bash
   cd secrets
   agenix -i ~/.config/age/keys.txt -e my-token.age
   ```
3. Declare it in Nix:
   ```nix
   age.secrets.my-token = {
     file = ../../secrets/my-token.age;
     owner = username;      # only when a user must read it
     mode = "0400";
   };
   ```
4. Reference the runtime path (`config.age.secrets.my-token.path`) instead of
   reading the file during evaluation.

## Current secrets

| File | Runtime path | Notes |
| --- | --- | --- |
| `openrouter-token.age` | `/run/agenix/openrouter-token` | OpenRouter key; read at runtime by opencode via `settings.apiKey = "{file:...}"` |
| `llama-api-key.age` | `/run/agenix/llama-api-key` | Shared llama-server `--api-key-file`; pi reads it via `environment.LLAMA_API_KEY.file` (`$LLAMA_API_KEY` in `models.json`) |
| `cloudflared-token.age` | `/run/agenix/cloudflared-token` | must contain `TUNNEL_TOKEN=...` |
| `forgejo-runner-token.age` | `/run/agenix/forgejo-runner-token` | raw runner token (no `TOKEN=` prefix); `uuid` lives in `modules/services/forgejo-runner.nix` |
| `forgejo-nix-conf.age` | `/run/agenix/forgejo-nix-conf` | full `nix.conf` mounted into job containers (experimental features + GitHub `access-tokens`) |
| `wifi-balrog.age` | `/run/agenix/wifi-balrog` | `BALROG_PSK=...`; NetworkManager profile "Balrog" (WPA3/SAE) on legion + prothean |
| `wifi-gandalf.age` | `/run/agenix/wifi-gandalf` | `GANDALF_PSK=...`; NetworkManager profile "Gandalf" (WPA3/SAE) on legion + prothean |
| `omniroute-password.age` | `/run/agenix/omniroute-password` | `INITIAL_PASSWORD=...`; omniroute dashboard password on omega (headless bootstrap) |

## First deploy

The private key must exist before the first rebuild, otherwise agenix cannot
decrypt. Create it under your home (no sudo needed):

```bash
install -d -m 700 ~/.config/age
install -m 600 /dev/stdin ~/.config/age/keys.txt <<'EOF'
AGE-SECRET-KEY-...
EOF
```

Then rebuild (`nixos-rebuild switch` on NixOS, `darwin-rebuild switch` on macOS).

## Checking

`agenix -c` only validates SSH recipients, so it reports an error for native
`age1...` keys. Skip it for this repo; the age files are validated when they are
edited or decrypted.
