set shell := ["bash", "-euo", "pipefail", "-c"]

hosts        := "citadel prothean legion omega normandy"
nixos_hosts  := "citadel prothean legion omega"
darwin_hosts := "normandy"

# git-tracked *.nix is exactly the formatter's input: a dirty git tree is copied
# to the store without untracked files.
# ponytail: tr collapses newlines because just interpolates backtick output
# verbatim and a newline would split the shell command.
nix_files := `git ls-files '*.nix' | tr '\n' ' '`

default: check

# Full validation: formatting + evaluation (default)
check: fmt-check git-check eval-all
    @echo "==> all checks passed"

# Evaluate every configuration
eval-all: git-check
    #!/usr/bin/env bash
    for h in {{hosts}}; do
      just eval "$h"
    done

# Evaluate a single host (nix eval of the .drv: evaluates, builds nothing)
eval host: (known-host host) git-check
    #!/usr/bin/env bash
    case " {{darwin_hosts}} " in
      *" {{host}} "*) attr="darwinConfigurations.{{host}}.system" ;;
      *) attr="nixosConfigurations.{{host}}.config.system.build.toplevel" ;;
    esac
    echo "==> eval {{host}}"
    nix eval --raw ".#${attr}.drvPath"

# Build a single host (needs a matching builder)
build host: (known-host host) git-check
    #!/usr/bin/env bash
    if [[ " {{nixos_hosts}} " == *" {{host}} "* ]] && [ "$(uname -s)" = Darwin ]; then
      echo "note: building a NixOS host from macOS needs a linux remote builder" >&2
    fi
    case " {{darwin_hosts}} " in
      *" {{host}} "*) attr="darwinConfigurations.{{host}}.system" ;;
      *) attr="nixosConfigurations.{{host}}.config.system.build.toplevel" ;;
    esac
    echo "==> build {{host}}"
    nix build --no-link --print-out-paths ".#${attr}"

# Format every tracked .nix file
fmt:
    @echo "==> nixfmt"
    @nix fmt -- {{nix_files}}

# Fail if any tracked .nix file is unformatted
fmt-check:
    @echo "==> nixfmt --check"
    @nix fmt -- --check {{nix_files}}

# Fail if a *.nix file is untracked (fix: git add -N <file> or ALLOW_UNTRACKED=1)
git-check:
    #!/usr/bin/env bash
    untracked="$(git ls-files --others --exclude-standard -- '*.nix')"
    if [ -n "$untracked" ] && [ -z "${ALLOW_UNTRACKED:-}" ]; then
      echo "error: untracked .nix files are invisible to nix flake eval:" >&2
      echo "$untracked" | sed 's/^/  /' >&2
      echo "run 'git add -N <file>' first, or set ALLOW_UNTRACKED=1" >&2
      exit 1
    fi

# Report available dependency bumps without touching files
update-check:
    @./scripts/update.sh check

# Apply dependency bumps (flake.lock, OGC kernel, Xodus Nexus)
update:
    @./scripts/update.sh apply

# Remove nix build result symlinks
clean:
    @rm -fv result result-*

# Reject unknown host names before touching nix
known-host host:
    #!/usr/bin/env bash
    case " {{hosts}} " in
      *" {{host}} "*) exit 0 ;;
      *) echo "error: unknown host '{{host}}' (known: {{hosts}})" >&2; exit 1 ;;
    esac
