# pkgs

A mini-nixpkgs: derivations nixpkgs lacks, or carries too far behind upstream, exposed as packages and overlays.

## Language

### Go toolchains

**Release line**:
One Go major release and every point release on it, such as 1.27, matching a `go_1_NN` attribute in nixpkgs.
_Avoid_: Go version, minor version

**Point release**:
A Go release that fixes bugs or security issues on an existing release line, such as 1.27.5. Go's own release policy calls these "minor releases".
_Avoid_: Minor release, patch release

**Toolchain**:
The Go compiler and standard library that `go` on PATH runs, as distinct from the builders (`buildGoModule` and friends) that compile packaged Go programs.
_Avoid_: Go, compiler
