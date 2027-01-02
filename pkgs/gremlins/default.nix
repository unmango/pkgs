{
  buildGoApplication,
  fetchFromGitHub,
  lib,
  mkUpdateDeps,
  nix-update-script,
}:
let
  version = "0.10.2";
  src = fetchFromGitHub {
    owner = "go-gremlins";
    repo = "gremlins";
    rev = "v${version}";
    hash = "sha256-73AnEeIbdQ9lPUw6i3EYE/nbQ7wZcFiu5Qkr8Y4qKYY=";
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
