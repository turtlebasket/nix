{
  config,
  llm-agents,
  nix-skills,
  nixvim,
  satellite-nvim,
  lib,
  pkgs,
  ...
}:
let
  system = pkgs.stdenv.hostPlatform.system;
  llmAgentPackages = llm-agents.packages.${system};
  nixSkills = nix-skills.skills.${system};
  # revdiff is a TUI, not a stream pager: it only parses stdin as a multi-file
  # diff when the input is uncoloured, and it opens even when there is nothing
  # to show. Strip git's colour codes and skip empty output.
  revdiffPager = pkgs.writeShellApplication {
    name = "git-revdiff-pager";
    runtimeInputs = [
      pkgs.gnused
      pkgs.revdiff
    ];
    text = ''
      input=$(mktemp)
      trap 'rm -f "$input"' EXIT
      sed -E 's/\x1b\[[0-9;]*[mK]//g' >"$input"
      [ -s "$input" ] || exit 0
      revdiff --stdin "$@" <"$input"
    '';
  };

  agentSkillTargets = {
    universal = ".agents/skills";
    claudeCode = ".claude/skills";
    codex = ".codex/skills";
  };

  defaultAgentSkillTargets = with agentSkillTargets; [
    universal
    claudeCode
    codex
  ];

  managedAgentSkills = {
    # Discovery stub that defers to `agent-browser skills get` for content
    agent-browser.source = nixSkills.vercel-labs.agent-browser.agent-browser;
    frontend-design.source = nixSkills.anthropics.skills.frontend-design;
  };

  mkAgentSkillFiles =
    name:
    {
      source,
      targets ? defaultAgentSkillTargets,
      force ? true,
    }:
    lib.genAttrs (map (target: "${target}/${name}") targets) (_: {
      inherit source force;
    });

  agentSkillFiles = lib.foldlAttrs (
    files: name: skill:
    files // mkAgentSkillFiles name skill
  ) { } managedAgentSkills;
in
{
  imports = [
    (import ./terminal.nix {
      inherit
        config
        nixvim
        lib
        pkgs
        ;
      nixvimConfig = import ./nixvim-full.nix {
        satelliteNvimSrc = satellite-nvim;
      };
    })
  ];

  programs.zsh.initContent = lib.mkOrder 1000 ''
    source ${../../config/zsh/shared.zsh}
  '';

  programs.zsh.shellAliases.t2wt = "tmux2wt";

  programs.direnv = {
    enable = true;
    enableZshIntegration = true;

    nix-direnv.enable = true;
  };

  home.file = agentSkillFiles;

  xdg.configFile."revdiff/config".text = ''
    [Application Options]
    theme = auto
    auto-theme-dark = revdiff
    auto-theme-light = catppuccin-latte
    line-numbers = true
    word-diff = true
    vim-motion = true
    start-at-change = true
    cross-file-hunks = true
  '';

  programs.git = {
    enable = true;
    lfs.enable = true;
    # Match the forge, rather than a checkout directory. Any matching remote
    # enables this repository-wide identity, including in mixed-forge repos.
    includes =
      map
        (url: {
          condition = "hasconfig:remote.*.url:${url}";
          contents.user = {
            name = "turtlebasket";
            email = "32886427+turtlebasket@users.noreply.github.com";
          };
        })
        [
          "https://github.com/**"
          "git@github.com:*/**"
          "ssh://git@github.com/**"
          "ssh://git@github.com:22/**"
        ];
    settings = {
      pager = {
        diff = lib.getExe revdiffPager;
        show = lib.getExe revdiffPager;
      };
      credential = {
        "https://gist.github.com".helper = [
          ""
          "${pkgs.gh}/bin/gh auth git-credential"
        ];
        "https://github.com".helper = [
          ""
          "${pkgs.gh}/bin/gh auth git-credential"
        ];
      };
    };
  };

  programs.less.enable = true;

  home.packages =
    let
      personalCommands = pkgs.runCommand "personal-workstation-commands" { } ''
        install -Dm755 ${../../bin/ewt} "$out/bin/ewt"
        install -Dm755 ${../../bin/nwt} "$out/bin/nwt"
        install -Dm755 ${../../bin/ntfy-cmd} "$out/bin/ntfy-cmd"
        install -Dm755 ${../../bin/ntfy-msg} "$out/bin/ntfy-msg"
        install -Dm755 ${../../bin/ntfy-osc9} "$out/bin/ntfy-osc9"
        install -Dm755 ${../../bin/tmux2wt} "$out/bin/tmux2wt"
      '';
      nixpkgsPackages =
        (with pkgs; [
          basedpyright
          curl
          fd
          gnumake
          python3
          ripgrep
          rust-analyzer
          stdenv.cc
          svelte-language-server
          typescript-language-server
        ])
        ++ [
          personalCommands
        ];
    in
    [
      llmAgentPackages.agent-browser
      llmAgentPackages.claude-code
      llmAgentPackages.codex
      llmAgentPackages.opencode2
      llmAgentPackages.antigravity-cli
      llmAgentPackages.skills
      pkgs.revdiff
    ]
    ++ nixpkgsPackages;
}
