# overlays.go: newer Go point releases than nixpkgs carries, for the toolchain
# only. Each buildGoNNNModule stays on nixpkgs' Go, so packaged Go programs
# keep their cache.nixos.org hits.
final: prev:
let
  inherit (prev) lib;
  lines = lib.filter (lib.hasPrefix "go_1_") (lib.attrNames (builtins.readDir ../pkgs));

  toolchain =
    line:
    let
      # prev.callPackage resolves arguments from final, which is this overlay.
      pinned = prev.callPackage ../pkgs/${line} { ${line} = prev.${line}; };
    in
    # A pin older than nixpkgs never downgrades it.
    if lib.versionOlder prev.${line}.version pinned.version then
      pinned.overrideAttrs (old: {
        passthru = old.passthru // {
          nixpkgs = prev.${line};
        };
      })
    else
      prev.${line};

  # go_1_27 -> buildGo127Module
  builder = line: "buildGo${lib.replaceStrings [ "go_" "_" ] [ "" "" ] line}Module";
in
lib.genAttrs lines toolchain
// lib.genAttrs' lines (
  line:
  lib.nameValuePair (builder line) (
    prev.${builder line}.override {
      go = final.buildPackages.${line}.nixpkgs or final.buildPackages.${line};
    }
  )
)
