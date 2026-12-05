{
  buildGoApplication,
  fetchFromGitHub,
  lib,
  mkUpdateDeps,
  nix-update-script,
}:
let
  version = "0.7.0";
  src = fetchFromGitHub {
    owner = "go-gremlins";
    repo = "gremlins";
    rev = "v${version}";
    hash = "sha256-6hKB2gsWwvyGJMgZIq5nOwkDvlnb/DYd7IyX1Q5u7o4=";
  };
in
buildGoApplication {
  pname = "gremlins";
  inherit version src;

  modules = ./gomod2nix.toml;
  subPackages = [ "cmd/gremlins" ];

  ldflags = [
    "-w"
    "-s"
    "-X main.version=${version}"
  ];

  passthru.update-deps = mkUpdateDeps src;
  passthru.updateScript = nix-update-script { };

  meta = with lib; {
    description = "Mutation testing for Go";
    homepage = "https://gremlins.dev";
    license = licenses.asl20;
    maintainers = with maintainers; [ UnstoppableMango ];
    mainProgram = "gremlins";
  };
}
