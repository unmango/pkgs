# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Commands

```bash
nix develop          # enter dev shell (or use direnv)
make                 # build all packages
make check           # nix flake check (lint + eval)
make fmt             # format (nixfmt, prettier, shfmt, statix, deadnix)
make generate        # regenerate README package table and badge
nix build .#<name>   # build a single package
```

After changing `go.mod` in any Go package, run `make deps` (or `nix run .#<name>.update-deps pkgs/<name>/gomod2nix.toml` for a single package) to regenerate `gomod2nix.toml`.
`make deps` iterates the Makefile's hardcoded `GO_PKGS` list, so a new gomod2nix package must be added there too, or it is silently skipped.

## Architecture

`flake-parts`-based flake. All packages are `perSystem` outputs, exposed via `packages.<system>.<name>` and re-exported in `overlayAttrs` for `overlays.default`.

Unfree vendor binaries are the exception: they live in `pkgs/default.nix`'s `unfreePackages` attrset, which feeds `legacyPackages.<system>.<name>` and `overlayAttrs` but not `packages`. CI builds every package and pushes it to the public cachix cache, which would redistribute the vendor's binary. See `claude-desktop` and `coderabbit`.

**`pkgs/default.nix`** — central wiring: builds a custom `callPackage` that injects `buildGoApplication` (from gomod2nix) and `nix2container`, then calls each package derivation. This is the file to edit when adding a new package.

**`pkgs/<name>/default.nix`** — individual derivation. Packages set `passthru.updateScript = nix-update-script { }` for `nix-update` support, except the ones `scripts/update.sh` lists as `manual_only`.

**`pkgs/images/`** — container images built with `nix2container.buildImage`. Images are not standalone packages; they attach to an existing nixpkgs package via `overrideAttrs` + `passthru.image` (see `hercules-ci-agent` and `github-runner` in `pkgs/default.nix`).

**`lib/salesforce/`** — `mkSfPlugin` builds an oclif plugin from its registry tarball into `$out/lib/node_modules/<npmName>`; `sfWithPlugins` backs `salesforce-cli.withPlugins`, which relinks the CLI with those plugins as core plugins. oclif loads a core plugin only when it appears in both `oclif.plugins` and `dependencies` of the CLI's `package.json`, and node resolves a module's dependencies from its realpath, so the CLI's own files are copied while its `node_modules` stay symlinks. A plugin that shells out to another program declares it in `runtimeInputs`; `withPlugins` puts those on the CLI wrapper's PATH.

**`pkgs/unified/`** — the `unifiedPackages` scope (`lib.makeScope`) of unified.js packages (remark, rehype, retext, MDX and their plugins), exposed as `legacyPackages.<system>.unifiedPackages` and through `overlays.default`; its members are also flattened into `packages` so CI builds them. Each upstream repo is fetched once from source with a vendored `package-lock.json` (upstream sets `package-lock=false`). A monorepo also carries a `workspaces.json` written by `workspaces.sh`, and `buildUnifiedWorkspace` turns each member into its own derivation with a custom `installPhase`, because `npmInstallHook` names the output after the root `package.json` and leaves workspace symlinks dangling; sibling links point at the siblings' store paths. `npmDepsFetcherVersion = 2` is required, since `npm prune` reads packuments offline. A scoped member is keyed without its `@` and slash (`@mdx-js/mdx` is `mdx-js-mdx`), and `manifest` swaps in a root `package.json` naming only some members, which mdx uses to skip upstream's website lockfile. retext and MDX ship no CLI, so the scope has none for them: this repo packages tools that exist. A plugin exposes `passthru.unifiedPlugin`, the absolute path of its entry file, which `remark-cli.withPlugins` bakes into the wrapper as `--use <entry>` flags; ESM refuses directory imports, so the file must be named. Flags rather than `--rc-path`, because `--rc-path` turns off discovery of a project's own `.remarkrc`/`remarkConfig`. `scripts/update.sh` lists the set as `manual_only`.

**`pkgs/graphify/`** — carries `tdl.patch` and `nix.patch`, extractors for TDL (UnstoppableMango/tdl) and Nix that are not upstream, each written as the upstream pull request would be.
The Nix extractor lives outside its patch as plain files, which `postPatch` copies into the source: `nix.py` to `graphify/extractors/nix.py`, `tests/test_nix.py`, and `tests/fixtures/nix/` (excluded from treefmt, since the fixtures are extractor input). `nix.patch` holds only the edits registering `.nix` in graphify's own files, and applies on top of `tdl.patch`, since both extend the same extension tables.
`postPatch` adds both extensions to `CODE_EXTENSIONS`, a single line upstream often extends.
Their tests run in `checkPhase` and skip without the grammar, which graphify does not install by default (this repo never pins tdl, and nixpkgs' `tree-sitter-nix` is left out to match); `passthru.withGrammars` rebuilds graphify with extra grammar packages, a list or a function of `python3.pkgs`, and runs them with the grammar it is given.
If a patch fails to apply to two graphify releases in a row, remove it (with its plain files for the Nix one, and `withGrammars` with the last one) rather than editing graphify's core files to fit.

**`pkgs/python-packages/`** — a python package-set extension (`final: prev:`) of libraries CumulusCI needs that nixpkgs lacks.
`pkgs/default.nix` applies it twice: to a pinned `python313` (CumulusCI requires <3.14) and to `overlayAttrs.pythonPackagesExtensions`, so overlay consumers get them on every interpreter.

**`overlays/go.nix`** — `overlays.go`, kept out of `overlays.default`: it sets each `go_1_NN` that has a `pkgs/go_1_NN/` pin to that pin when it is newer than nixpkgs', and points every `buildGoNNNModule` back at nixpkgs' Go, so only the toolchain changes and packaged Go programs keep their cache.nixos.org hits (`checks.overlay-go`).
The pins are `packages` but not `basePackages`, so CI caches them without the README table or `overlays.default` picking them up.
`scripts/update.sh` reads their latest point release from proxy.golang.org, since go.dev and golang/go give nix-update nothing to read; drop a line's pin when nixpkgs drops the line.

**`lib/go/`** — `mkUpdateDeps src` builds the `update-deps` script that `passthru` exposes as `.#<name>.update-deps`.

**`lib/maintainers.nix`** — extends `pkgs.lib.maintainers` with the local `UnstoppableMango` entry. Referenced in every `meta.maintainers` block.

**`lib/packages.nix`** — pure Nix function that generates the README table from `config.packages`. Called via `legacyPackages.packagesTable`; the actual README markers are updated by `scripts/gen-packages-table.sh`.

## Package patterns

| Language        | Builder                                  | Extra files                            |
| --------------- | ---------------------------------------- | -------------------------------------- |
| Go              | `buildGoApplication` (gomod2nix)         | `gomod2nix.toml` per package           |
| Node            | `buildNpmPackage`                        | `package-lock.json` when vendored      |
| .NET            | `buildDotnetModule`                      | `deps.json` per package                |
| Python          | `python3Packages.buildPythonApplication` | —                                      |
| Rust            | `rustPlatform.buildRustPackage`          | `cargoHash` in derivation              |
| OCaml           | `ocamlPackages.buildDunePackage`         | —                                      |
| Container image | `nix2container.buildImage`               | `manifest.json` for pulled base images |
| oclif plugin    | `mkSfPlugin` (`lib/salesforce`)          | —                                      |

`gitlab-operator` uses `buildGoModule` with a `vendorHash` instead of gomod2nix; see the comment in its derivation.

## Adding a package

The `add-package` skill in `.claude/skills/` walks this end to end; `code-review` covers reviewing one.

1. Create `pkgs/<name>/default.nix` following an existing derivation of the same language.
2. Add the package to `pkgs/default.nix` — the `basePackages` attrset, which feeds both `packages` and `overlayAttrs`. An unfree vendor binary goes in `unfreePackages` instead, which reaches `overlayAttrs` and `legacyPackages` on its own.
3. Run `make generate` to update the README table and badge.
4. For gomod2nix Go packages: add the name to `GO_PKGS` in the Makefile, then run `make deps` to produce `gomod2nix.toml`.

## Update automation

`.github/workflows/package-updates.yml` calls `unmango/ci`'s `package-updates.yml` every Friday evening, Chicago time, which runs `scripts/update.sh` in two modes:

1. `--list` prints every wired-up package, skipping the script's `manual_only` map, packages absent from `pkgs/default.nix`, and `unstable-` pins.
1. `--bump <name>` runs `nix-update --flake <name> --override-filename pkgs/<name>/default.nix`. `--flake` is required (there's no top-level `default.nix` to import) and `--override-filename` names the file to rewrite directly. A GitHub release younger than `MIN_RELEASE_AGE_DAYS` (3) is dropped until a later run. It then regenerates `gomod2nix.toml` through the package's `update-deps`, since gomod2nix is opaque to nix-update, builds the package, and prints `<name>: <old> -> <new>` last; it exits 3 when the build fails.

The reusable workflow commits each bump on `update/<name>` as the `package-updates` App, opens or retitles one PR per package with auto-merge on, labels an unbuildable one `renovate:needs-human`, and rewrites the pinned "Package update failures" issue.
Run a bump locally with `nix develop -c ./scripts/update.sh --bump <name>`.

## CI

`.github/workflows/ci.yml` calls `unmango/ci`'s `collection-ci.yml`, which builds only the checks and packages whose `.drv` changed, on x86_64-linux and aarch64-linux, and pushes packages built on `main` to the `unstoppablemango` cachix cache. A weekly scheduled run builds everything. A separate `codegen` job runs `make generate` and fails if the README diff is non-empty, so keep the generated table committed. `required`, the check `main` requires, needs both.

Renovate keeps `flake.lock` and leaves `pkgs/**` alone, since the lockfiles there are vendored from upstream and belong to the package updates.

## Gotchas

- `make build` runs `nix build .#all`, `legacyPackages.<system>.all`, a `linkFarm` of every package, kept out of `packages` because CI would build it on any package's change. A placeholder/unfetchable hash fails CI's build. Keep in-progress packages out of `pkgs/default.nix`'s `packages`/`overlayAttrs` until real hashes exist.
- `packages` and the unfree entries of `legacyPackages` both filter on `meta.available`, which is false for an unfree package unless `flake.nix`'s `config.allowUnfreePredicate` names it. An unfree package missing from that list disappears from the flake outputs with no error.
- `overlayAttrs` maps `skopeo` to `skopeo-nix2container`, so overlay consumers get the `nix:` transport without asking for it.
- `overlayAttrs`' attribute names must not depend on `pkgs`: easyOverlay evaluates `pkgs/default.nix` with the overlay's final package set, so a name computed from `pkgs` (such as `unifiedDerivations`) is infinite recursion for consumers. `overlayAttrs` takes `basePackages`, and `checks.overlay` guards this.
- `nix fmt` also runs `actionlint`, and `.claude/skills/**` is excluded from treefmt.
- A `pkgs/<name>/default.nix` existing doesn't mean it's wired up — packages blocked on an upstream fix are deliberately left out of `pkgs/default.nix`'s `packages` attrset (see the `smarter-device-manager` comment there).
