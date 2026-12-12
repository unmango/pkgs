{
  perSystem =
    {
      inputs',
      pkgs,
      lib,
      ...
    }:
    let
      inherit (pkgs) ocamlPackages;

      tools = {
        inherit (inputs'.nix2container.packages) nix2container;
        inherit (inputs'.gomod2nix.legacyPackages) buildGoApplication;
        inherit (pkgs.callPackage ../lib/go { }) mkUpdateDeps;
        inherit (pkgs.callPackage ../lib/salesforce { }) mkSfPlugin sfWithPlugins;
      };

      callPackage = lib.callPackageWith (tools // pkgs);

      # A lib.makeScope set, so consumers extend it with overrideScope.
      unifiedPackages = pkgs.callPackage ./unified { };

      # Libraries missing from nixpkgs that CumulusCI needs.
      pythonOverrides = import ./python-packages;

      # CumulusCI requires python <3.14, so it can't ride the default interpreter.
      python313 = pkgs.python313.override {
        self = python313;
        packageOverrides = pythonOverrides;
      };

      # Its attribute names are fixed, which overlayAttrs needs: easyOverlay
      # evaluates this module with the overlay's final pkgs, so names derived
      # from `pkgs` (like unifiedDerivations) recurse infinitely there.
      basePackages = {
        aspire-cli = callPackage ./aspire-cli { };
        awxkit = callPackage ./awxkit { };
        bizhawk = callPackage ./bizhawk { };
        chart-releaser = callPackage ./chart-releaser { };
        context-mapper-cli = callPackage ./context-mapper-cli { };
        cumulusci = callPackage ./cumulusci { python313Packages = python313.pkgs; };
        gitlab-operator = callPackage ./gitlab-operator { };
        gitlab-operator-v2 =
          let
            pkg = callPackage ./gitlab-operator-v2 { };
          in
          pkg.overrideAttrs (old: {
            passthru = (old.passthru or { }) // {
              image = callPackage ./images/gitlab-operator-v2 { gitlab-operator-v2 = pkg; };
            };
          });
        graphify = callPackage ./graphify { };
        gremlins = callPackage ./gremlins { };
        java-jdtls-mcp-server = callPackage ./java-jdtls-mcp-server { };
        jdtls-mcp = callPackage ./jdtls-mcp { };
        kube-vip = callPackage ./kube-vip { };
        kubectl-get-all = callPackage ./kubectl-get-all { };
        kubectl-get-resources = callPackage ./kubectl-get-resources { };
        kubectl-slice = callPackage ./kubectl-slice { };
        kubernetes-mcp-server = callPackage ./kubernetes-mcp-server { };
        likec4 = callPackage ./likec4 { };
        likec4-lsp = callPackage ./likec4-lsp { };
        lsmcp = callPackage ./lsmcp { };
        lsp4j-mcp = callPackage ./lsp4j-mcp { };
        nix2container-bin = callPackage ./nix2container-bin {
          inherit (inputs'.nix2container.packages) nix2container-bin;
        };
        oc-mirror = callPackage ./oc-mirror { };
        openapi-typescript = callPackage ./openapi-typescript { };
        opencommit = callPackage ./opencommit { };
        pbrt = callPackage ./pbrt { };
        ocaml-protoc = ocamlPackages.callPackage ./ocaml-protoc { };
        ocaml-protoc-plugin = callPackage ./ocaml-protoc-plugin { };
        openshift-installer = callPackage ./openshift-installer { };
        podman-mcp-server = callPackage ./podman-mcp-server { };
        rust-analyzer-mcp = callPackage ./rust-analyzer-mcp { };
        salesforce-cli = callPackage ./salesforce-cli { };
        sf-plugin-code-analyzer = callPackage ./sf-plugin-code-analyzer { };
        sfdx-git-delta = callPackage ./sfdx-git-delta { };
        skopeo-nix2container = callPackage ./skopeo-nix2container {
          inherit (inputs'.nix2container.packages) skopeo-nix2container;
        };
        # smarter-device-manager: awaiting UnstoppableMango/smarter-device-manager fork with go.mod fix
        slackdump = callPackage ./slackdump { };
        terraform-plugin-codegen-framework = callPackage ./terraform-plugin-codegen-framework { };
        terraform-plugin-codegen-openapi = callPackage ./terraform-plugin-codegen-openapi { };
        terraform-provider-pfsense = callPackage ./terraform-provider-pfsense { };
        watchparty = callPackage ./watchparty { };

        hercules-ci-agent = pkgs.hercules-ci-agent.overrideAttrs (old: {
          passthru = (old.passthru or { }) // {
            image = callPackage ./images/hercules-ci-agent { };
          };
        });
        gossamer = callPackage ./gossamer { };

        github-runner = pkgs.github-runner.overrideAttrs (old: {
          passthru = (old.passthru or { }) // {
            image = callPackage ./images/github-runner { };
          };
        });
      };

      # Every derivation in the unified scope is flattened in, so CI builds and
      # caches the whole set without a hand-kept list.
      unifiedDerivations = lib.filterAttrs (_: lib.isDerivation) unifiedPackages;

      # Out of basePackages, so overlays.default never swaps a consumer's Go.
      goPackages = {
        go_1_26 = callPackage ./go_1_26 { };
        go_1_27 = callPackage ./go_1_27 { };
      };

      packages = unifiedDerivations // basePackages // goPackages;

      # Unfree, prebuilt vendor binaries. Held out of `packages` because CI
      # builds every package and pushes it to the public cache, which would
      # redistribute the vendor's binary.
      # Reachable as legacyPackages.<system>.<name> and through overlays.default.
      unfreePackages = {
        claude-desktop = callPackage ./claude-desktop { };
        # Not in nixpkgs, so callPackage can't fill claude-desktop in itself.
        claude-desktop-fhs = callPackage ./claude-desktop/fhs.nix {
          inherit (unfreePackages) claude-desktop;
        };
        coderabbit = callPackage ./coderabbit { };
        # Its services are passthru attributes (unifi-os-server.core, .network, ...).
        unifi-os-server = callPackage ./unifi-os-server { };
      };

      available = lib.filterAttrs (_: pkg: pkg.meta.available or true);
    in
    {
      packages = available packages;

      legacyPackages = available unfreePackages // {
        inherit unifiedPackages;
        # Not a package, or CI would rebuild it on every bump.
        all = pkgs.linkFarm "mangopkgs" (available packages);
        # The unified set is one row: its members are mostly lint rules, which
        # would swamp the table.
        packagesTable = import ../lib/packages.nix (
          basePackages
          // unfreePackages
          // {
            unifiedPackages.meta.description = "unified.js (remark, rehype, retext, MDX) and its plugins, built from source";
          }
        );
      };

      overlayAttrs =
        basePackages
        // unfreePackages
        // {
          # A drop-in skopeo that also understands nix2container's `nix:`
          # transport, so overlay consumers get it without opting in per-call.
          skopeo = basePackages.skopeo-nix2container;

          inherit unifiedPackages;

          pythonPackagesExtensions = pkgs.pythonPackagesExtensions ++ [ pythonOverrides ];
        };
    };
}
