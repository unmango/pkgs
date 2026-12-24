{
  description = "Mini-nixpkgs of dubious quality";

  nixConfig = {
    allow-import-from-derivation = false;
    extra-substituters = [
      "https://mangopkgs.cachix.org"
    ];
    extra-trusted-public-keys = [
      "mangopkgs.cachix.org-1:uJ5FgSbOg1uiXLcL0gBh1lO+y3KVuthy6UeOFYR1fLk="
    ];
  };

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs?ref=nixos-unstable";
    systems.url = "github:UnstoppableMango/nix-systems";

    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };

    gomod2nix = {
      # url = "github:nix-community/gomod2nix";
      url = "github:UnstoppableMango/gomod2nix?ref=main";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-utils.inputs.systems.follows = "systems";
    };

    nix2container = {
      url = "github:nlewo/nix2container";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{ flake-parts, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = import inputs.systems;

      imports = with inputs; [
        systems.flakeModule
        treefmt-nix.flakeModule
        flake-parts.flakeModules.easyOverlay
        ./pkgs
      ];

      flake.overlays.go = import ./overlays/go.nix;

      perSystem =
        {
          config,
          pkgs,
          system,
          ...
        }:
        {
          _module.args.pkgs = import inputs.nixpkgs {
            inherit system;
            config = {
              # `meta.available` is false for an unfree package unless it is
              # allowed here. Both `packages` and the `legacyPackages` entries
              # that carry the unfree derivations filter on that, so an unfree
              # package missing from this list is silently dropped from the
              # flake outputs.
              allowUnfreePredicate =
                pkg:
                builtins.elem (inputs.nixpkgs.lib.getName pkg) [
                  "claude-desktop"
                  "coderabbit"
                  "unifi-os-server"
                  "unifi-os-server-core"
                  "unifi-os-server-network"
                  "unifi-os-server-ucs-agent"
                  "unifi-os-server-uid-agent"
                  "unifi-os-server-ulp-go"
                  "unifi-os-server-unifi-directory"
                  "unifi-os-server-unifi-identity-update"
                ];
            };
            overlays = [
              inputs.gomod2nix.overlays.default
              (_: prev: {
                lib = prev.lib.extend (
                  _: lprev: {
                    maintainers = lprev.maintainers // (import ./lib/maintainers.nix);
                  }
                );
              })
            ];
          };

          # A passthru, which CI builds only as a check.
          checks.likec4-env = config.packages.likec4.env;

          # Applies overlays.default to plain nixpkgs, the way a consumer does.
          # Fails with infinite recursion if overlayAttrs' names depend on `pkgs`.
          checks.overlay =
            let
              consumer = import inputs.nixpkgs {
                inherit system;
                overlays = [ inputs.self.overlays.default ];
              };
            in
            pkgs.writeText "overlay-eval" consumer.gossamer.name;

          # overlays.go swaps the toolchain and leaves the builders on nixpkgs' Go.
          checks.overlay-go =
            let
              consumer = import inputs.nixpkgs {
                inherit system;
                overlays = [ inputs.self.overlays.go ];
              };
              pin = config.packages.go_1_27.version;
              newest = if pkgs.lib.versionOlder pkgs.go.version pin then pin else pkgs.go.version;
            in
            assert consumer.go.version == newest;
            # Packaged Go programs, built by buildGoModule, stay as they were.
            assert consumer.gopls.drvPath == pkgs.gopls.drvPath;
            pkgs.writeText "overlay-go-eval" consumer.go.version;

          devShells.default = pkgs.mkShellNoCC {
            packages = with pkgs; [
              gh
              gnumake
              gomod2nix
              jq
              nix-update
              nixfmt
            ];
          };

          treefmt.programs = {
            actionlint.enable = true;
            deadnix.enable = true;
            nixfmt.enable = true;
            prettier.enable = true;
            shfmt.enable = true;
            shfmt.indent_size = 2;
            statix.enable = true;
          };

          # graphify's Nix test fixtures are inputs to its extractor, so deadnix and
          # statix must not rewrite them.
          treefmt.settings.global.excludes = [
            ".claude/skills/**"
            "pkgs/graphify/tests/fixtures/**"
          ];
        };
    };
}
