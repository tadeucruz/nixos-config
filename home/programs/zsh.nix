{
  pkgs,
  hostname,
  ...
}:
{
  programs.zsh = {
    enable = true;
    autosuggestion.enable = false;
    syntaxHighlighting.enable = true;

    # OSC 0 title (terminals without one keep the generic default). add-zsh-hook
    # so starship's hook isn't clobbered.
    initContent = ''
      # Welcome banner on every interactive shell (ssh login or new terminal).
      fastfetch

      autoload -Uz add-zsh-hook

      set-dir-title() {
        print -Pn '\e]0;%n@%m: %~\a'
      }

      set-cmd-title() {
        # $1 is the command line as typed; printf %s keeps it literal so
        # `%` chars in the command can't be interpreted.
        printf '\e]0;%s | %s\a' "$(print -P '%n@%m: %~')" "$1"
      }

      add-zsh-hook precmd set-dir-title
      add-zsh-hook preexec set-cmd-title
    '';

    shellAliases = {
      ls = if pkgs.stdenv.hostPlatform.isDarwin then "ls -G" else "ls --color=auto";
      ll = "ls -alh";
      # Bare `tmux` always spawns a NEW session — it never reattaches on its own.
      ta = "tmux attach 2>/dev/null || tmux new-session";
    };
  };
}
