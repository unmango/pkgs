{
  callPackage,
  fetchFromGitHub,
  lib,
  llvmPackages_22,
  makeWrapper,
  nix-update-script,
  rustPlatform,
  stdenv,
}:
let
  version = "0.78.6";
in
rustPlatform.buildRustPackage {
  pname = "gossamer";
  inherit version;

  src = fetchFromGitHub {
    owner = "danpozmanter";
    repo = "gossamer";
    rev = "v${version}";
    hash = "sha256-Zfb7Tj4BIUQk0b8GYGINAkQZqWb0H1WR/8spyzLAffU=";
  };

  cargoHash = "sha256-JfYgNahIhkJ3qN2tmG59okT+azX4YdHRbzc+JRUmSlY=";

  # build.rs for gossamer-cli spawns a nested `cargo build -p gossamer-runtime`
  # to produce the staticlib. In Nix's sandbox the nested invocation succeeds
  # but produces no file (vendor/env mismatch in subprocess). Pre-building here
  # so the file exists at the expected path when build.rs tries to copy it.
  # On macOS, build.rs suffixes that path with the deployment target.
  #
  # nixpkgs' cargo setup hook links zstd-sys against the system libzstd, which
  # puts `-lzstd` on every `gos build` link line. Bundling it keeps the runtime
  # staticlib self-contained, as upstream does for bzip2.
  #
  # From cargo 1.100, OUT_DIR sits one level deeper, so build.rs resolves its
  # target directory to target/<triple>/release; the link serves that layout too.
  preBuild = ''
    unset ZSTD_SYS_USE_PKG_CONFIG
    staticlib=runtime-staticlib${lib.optionalString stdenv.hostPlatform.isDarwin "-macos$MACOSX_DEPLOYMENT_TARGET"}
    cargo build -p gossamer-runtime \
      --target-dir target/$staticlib \
      --release \
      --offline
    mkdir -p target/${stdenv.hostPlatform.rust.cargoShortTarget}/release
    ln -s ../../$staticlib target/${stdenv.hostPlatform.rust.cargoShortTarget}/release/$staticlib
  '';

  nativeBuildInputs = [ makeWrapper ];

  # Tests invoke `gos build` which requires LLVM opt at runtime.
  doCheck = false;

  # `gos build` shells out to `opt`/`llc` at runtime, not just build time.
  postInstall = ''
    wrapProgram $out/bin/gos --prefix PATH : ${lib.makeBinPath [ llvmPackages_22.llvm ]}
  '';

  passthru.updateScript = nix-update-script { };
  passthru.editorSupport = callPackage ./editor-support.nix { };

  meta = with lib; {
    description = "The Gossamer programming language compiler";
    homepage = "https://github.com/danpozmanter/gossamer";
    license = licenses.asl20;
    maintainers = with maintainers; [ UnstoppableMango ];
    mainProgram = "gos";
  };
}
