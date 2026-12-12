{
  description = "Portable dotfiles with a native Nix package and Home Manager adapter";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

    herdr = {
      url = "github:herdrdev/herdr/v0.8.2";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    ai-commit-message-src = {
      url = "github:youguanxinqing/ai-commit-message/v0.1.0";
      flake = false;
    };

    bootmux-src = {
      url = "github:griffinqiu/bootmux/v0.3.3";
      flake = false;
    };

    keep-src = {
      url = "github:youguanxinqing/keep/v0.2.1";
      flake = false;
    };

    # AI harnesses (claude-code, codex, amp, pi, agy, opencode) track upstream:
    # numtide updates them daily, while nixos-unstable lags by days to weeks.
    # No `inputs.nixpkgs.follows`: the harnesses keep their own pinned
    # nixpkgs-unstable, so their runtime closures (glibc, node, ...) stay private
    # to them and everything else on the machine stays on the stable nixpkgs
    # above. Its nixConfig binary cache is not used by a consumer flake; that
    # trust decision belongs to the machine's nix.settings.
    llm-agents.url = "github:numtide/llm-agents.nix";

    staticcheck-src = {
      url = "github:dominikh/go-tools/2026.2.1";
      flake = false;
    };
  };

  outputs = inputs@{ self, nixpkgs, herdr, ... }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "x86_64-darwin"
        "aarch64-darwin"
      ];
      forAllSystems = nixpkgs.lib.genAttrs systems;
      packagesFor = system:
        import ./nix/packages.nix {
          pkgs = import nixpkgs {
            inherit system;
            config.allowUnfree = true;
          };
          herdrPackage = herdr.packages.${system}.default;
          inherit inputs;
        };
    in
    {
      packages = forAllSystems packagesFor;

      homeModules.nixos = import ./nix/home.nix {
        inherit self;
      };
    };
}
