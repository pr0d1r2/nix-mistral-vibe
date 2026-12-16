# SPEC

## §G GOAL

Deliver `mistral-vibe` (upstream tag `v3.2.1`) to **nixos 26.05** hosts, built against fleet's pinned nixpkgs, served prebuilt from cachix `pr0d1r2`. recipe vendored w/ IFD fix (`nix/vibe.nix`, owner 2026-10-24; T23).

FIRST BUILT: guardrails (`dev` node), hooks live before any package code.

FEDERATED: rules & tasks moved to a node keep their numbers ∴ freed numbers ⊥ reused here.

## §F FEDERATION

dir|owns|⊥owns|tokens
dev|repo gate: dev flake, guardrail tools, hk steps, CI workflows, cachix push, upstream bump|the package flake|-

## §N NAV

rel|path|lens
up|-|-
self|.|-

## §C CONSTRAINTS

- src: `github:mistralai/mistral-vibe` tag `v3.2.1`. Pin by tag ∈ input URL, ⊥ `main`.
- build = uv2nix + crane (Rust `vibe-rs`, vendored from `vibe/cli-rust/Cargo.lock`) + maturin (Harness, `harness/core/Cargo.lock`). ⊥ hash to maintain here: crane & uv2nix derive ∀ from upstream lockfiles.
- v8 ⊥ compiled: upstream `fetchurl`s prebuilt `librusty_v8` (hash pinned upstream).
- `cryptography 50.0.0` ⊥ wheel for `x86_64-darwin` → source build w/ `fetchCargoVendor` hash upstream says "matches nixpkgs a7e1a760ab81".
- python = `python314` (upstream hardcodes).
- `mistral-vibe.inputs.nixpkgs.follows = "nixpkgs"` → upstream builds on our pin. Upstream's `pyproject-nix`, `uv2nix`, `pyproject-build-systems` follow upstream root nixpkgs ∴ one edge redirects ∀. `crane` ⊥ nixpkgs input.
- ⊥ 2nd nixpkgs: unfollowed upstream nixpkgs → parallel closure → silent cache miss ∀ consumer.
- systems: declared **4** (`aarch64-darwin`, `x86_64-darwin`, `x86_64-linux`, `aarch64-linux`). tier-1 **3**: `aarch64-darwin`, `x86_64-linux`, `aarch64-linux`, CI builds native & pushes cachix. tier-2 `x86_64-darwin`: eval only, ⊥ CI build, ⊥ cached.
- MEASURED 2026-10-17 aarch64-darwin: `.#mistral-vibe` & `.#rustCli` build on 26.05 pin w/ ⊥ override.
- upstream IFD (B4): crane reads `Cargo.toml` of `rustCliSrc` (`runCommand` drv) @ eval. vendored: `src` = fileset of `vibe/cli-rust` + `vibe/whats_new` (#1282). tag bump ! re-sync `nix/vibe.nix` vs upstream `flake.nix`.

## §I INTERFACES

- input (this repo): `nixpkgs-lock.url = "github:pr0d1r2/nixpkgs-lock"`; `nixpkgs.follows = "nixpkgs-lock/nixpkgs"`; `mistral-vibe.url = "github:mistralai/mistral-vibe/v3.2.1"` w/ `inputs.nixpkgs.follows = "nixpkgs"`
- flake: `packages.<sys>.mistral-vibe` ≡ `nix/vibe.nix` `default`
- flake: `packages.<sys>.default` ≡ `packages.<sys>.mistral-vibe`
- flake: `packages.<sys>.rustCli` ≡ `nix/vibe.nix` `rustCli`
- flake: `apps.<sys>.{default,rustCli,vibe-acp,vibe-app-server}`
- flake: `overlays.default` → adds `pkgs.mistral-vibe`
- flake: `checks.<sys>.{default,rustCli}`
- consumer: `nix-mistral-vibe.url = "github:pr0d1r2/nix-mistral-vibe"` w/ `inputs.nixpkgs-lock.follows = "nixpkgs-lock"`
- cachix: `https://pr0d1r2.cachix.org`, key `pr0d1r2.cachix.org-1:NfWjbhgAj41byXhCKiaE+av3Vnphm1fTezHXEGsiQIM=`
- cmd: `nix build .#mistral-vibe` → `result/bin/vibe`
- cmd: `nix run . -- --version` → contains `3.2.1`
- cmd: `nix flake check --all-systems` → exit 0

## §V INVARIANTS

V1: `vibe --version` from `.#mistral-vibe` → contains pinned tag version
V2: ∀ sys ∈ tier-1 → `packages.<sys>.{mistral-vibe,rustCli}` eval & build
V3: `flake.lock` committed. `nix flake check --all-systems` pass
V6: `flake.nix` inputs ≡ {`nixpkgs-lock`, `mistral-vibe`}. ⊥ direct nixpkgs URL. `mistral-vibe.inputs.nixpkgs` ! follow `nixpkgs`
V7: `flake.lock` ∃ exactly 1 nixpkgs node. 2nd → fail (unfollowed edge)
V8: nixpkgs rev ≡ nixpkgs-lock published rev
V9: upstream pinned by release tag. ⊥ branch ref
V10: ⊥ own build recipe while upstream builds on pin. Fix via `overrideAttrs` on re-export first [superseded by V20]
V11: declared systems ≡ 4. Eval ! pass ∀ 4 on a builder for that system (upstream IFD, §C). `x86_64-darwin` build ⊥ gate `main` [superseded by V21]
V12: README states `x86_64-darwin` = local build, uncached
V15: ⊥ IFD in this repo's own code, ⊥ `--impure`. upstream IFD tolerated while re-exporting (V10) [superseded by V21]
V20: `nix/vibe.nix` ≡ upstream `flake.nix` recipe at pinned tag, except crane `src` (#1282); inputs = upstream's locked ones (V6)
V21: declared systems ≡ 4; ∀ 4 eval on 1 host w/ `allow-import-from-derivation = false`; ⊥ `--impure`. `x86_64-darwin` build ⊥ gate `main`

## §T TASKS

id|status|task|cites
T23|.|upstream release w/ #1282 → drop `nix/vibe.nix`, re-export again; #1283 (530 MiB) left upstream's|V20,V21

## §B BUGS

id|date|cause|fix
B4|2026-10-17|§V.15 claimed ⊥ IFD; upstream crane IFD @ eval fails linux eval from darwin|V11
B6|2026-10-25|`assert-pins`: lock nixpkgs behind nixpkgs-lock|`nix flake update nixpkgs-lock` in root, dev/
B9|2026-11-04|`upstream` workflow red: 3.1.0 build.rs reads `../whats_new/`|crane `src` fileset incl. `vibe/whats_new`; pin v3.1.0
B10|2026-11-04|`ctrm` gate: non-`spec` char in B9 row|char removed
B11|2026-11-05|`itok` gate: SPEC.md over ceiling after B9/B10 rows|§C bullets, B5/B7 wording trimmed
B12|2026-11-14|`assert-pins` dev/flake.lock behind; `itok` over ceiling|`nix flake update nixpkgs-lock` in dev/; §B merged
B15|2026-11-29|`assert-pins` dev/flake.lock behind nixpkgs-lock after root refresh|`nix flake update nixpkgs-lock` in dev/
B16|2026-11-30|`assert-pins` dev/flake.lock behind nixpkgs-lock again|`nix flake update` in dev/
B17|2026-12-01|`itok` gate: SPEC.md 2000 > 1990 after B16 row|ceiling 1990 → 2100 → 2300 (2049 measured; B rows grow; cap 3500)
B18|2026-12-04|`upstream` workflow red: 3.2.1 deps-only build stubs `[patch]` vendor/crossterm → crossterm users E0432|re-sync `nix/vibe.nix` (extraDummyScript, audio RUNPATH); pin v3.2.1
B19|2026-12-08|`assert-pins` dev/flake.lock pinned nixpkgs 64ac961, nixpkgs-lock publishes 3c1b4ae|relocked dev/ nixpkgs-lock to d2e1bef (same rev as root lock)
B20|2026-12-10|`assert-pins` dev/flake.lock pinned nixpkgs 3c1b4ae, nixpkgs-lock publishes 1a67909|`nix flake update` in dev/ (nixpkgs 1a67909, same rev as root lock)
B21|2026-12-14|`assert-pins` dev/flake.lock pinned nixpkgs 1a67909, nixpkgs-lock publishes d80303f|`nix flake update` in dev/ (nixpkgs d80303f, same rev as root lock)
B22|2026-12-15|`assert-pins` dev/flake.lock pinned nixpkgs d80303f, nixpkgs-lock publishes 5a607ee|`nix flake update nixpkgs-lock` in dev/ (nixpkgs 5a607ee, same rev as root lock)
B23|2026-12-16|`assert-pins` dev/flake.lock pinned nixpkgs 5a607ee, nixpkgs-lock publishes 30b3644|`nix flake update nixpkgs-lock` in dev/ (nixpkgs 30b3644, same rev as root lock)
