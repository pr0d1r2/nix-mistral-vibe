# Upstream's build recipe, vendored from mistral-vibe's own flake.nix at the
# pinned tag (V20, owner 2026-10-24). It was vendored for one change: crane
# gets a plain source path, not the `vibe-rs-src` runCommand derivation, so
# evaluating any system builds nothing (no IFD, V21). That is the fix filed
# upstream as mistralai/mistral-vibe#1282; v3.1.0 carries it, so this file
# now differs from upstream only by its hook shell. Drop it and re-export
# again (T23).
#
# Everything is upstream's, in upstream's order; its hook shell is
# in nix/vibe/, one file per step (xenolith). A tag bump re-syncs
# this file against upstream's flake.nix (scripts/bump-mistral-vibe.sh says
# so). The inputs are upstream's own locked ones, so the lock graph is the
# same as when this flake only re-exported (V6, V7).
{
  pkgs,
  src,
  uv2nix,
  pyproject-nix,
  pyproject-build-systems,
  crane,
}:
let
  inherit (pkgs) lib;

  # The systems librusty_v8 is pinned for below.
  systems = [
    "x86_64-linux"
    "aarch64-linux"
    "x86_64-darwin"
    "aarch64-darwin"
  ];

  # lib.fileset wants a path; the flake input is a string. The input is
  # already in the store, so dropping the string context only changes the
  # type, and toSource copies from it as it would from any path.
  srcPath = /. + builtins.unsafeDiscardStringContext "${src}";

  # The tree minus bytecode and tool caches that local Python runs leave
  # behind (ruff also writes .ruff_cache next to nested ruff.toml files).
  withoutPythonCaches = lib.fileset.fromSource (
    lib.sources.cleanSourceWith {
      src = srcPath;
      filter =
        path: _type:
        !(lib.elem (baseNameOf path) [
          "__pycache__"
          ".pytest_cache"
          ".ruff_cache"
          ".mypy_cache"
        ])
        && !(lib.hasSuffix ".pyc" path);
    }
  );

  workspace = uv2nix.lib.workspace.loadWorkspace { workspaceRoot = src; };

  overlay = workspace.mkPyprojectOverlay {
    sourcePreference = "wheel";
  };

  pyprojectOverrides = final: prev: {
    untokenize = prev.untokenize.overrideAttrs (old: {
      buildInputs = (old.buildInputs or [ ]) ++ final.resolveBuildSystem { setuptools = [ ]; };
    });

    # cryptography 50.0.0 has no macOS x86_64 wheel. Source builds need
    # the Python backend and vendored Rust crates inside the Nix sandbox.
    cryptography = prev.cryptography.overrideAttrs (
      old:
      lib.optionalAttrs (old.passthru.format == "pyproject") {
        cargoDeps = pkgs.rustPlatform.fetchCargoVendor {
          inherit (old) pname version src;
          # Matches cryptography 50.0.0 in nixpkgs (a7e1a760ab81).
          hash = "sha256-heJGLh0MgDPpksWyPLaIkZ5gVEWx8UnaJKv4GvclpmI=";
        };
        buildInputs =
          (old.buildInputs or [ ])
          ++ [ pkgs.openssl ]
          ++ lib.optionals pkgs.stdenv.isDarwin [ pkgs.libiconv ];
        nativeBuildInputs =
          (old.nativeBuildInputs or [ ])
          ++ final.resolveBuildSystem {
            maturin = [ ];
            cffi = [ ];
            setuptools = [ ];
          }
          ++ [
            pkgs.rustPlatform.cargoSetupHook
            pkgs.cargo
            pkgs.rustc
            pkgs.pkg-config
          ];
      }
    );

    # The wheel override applies only where the Harness lockfile at
    # harness/core is reachable.
    mistral-vibe =
      if builtins.pathExists "${src}/harness/core/Cargo.lock" then
        prev.mistral-vibe.overrideAttrs (
          old:
          let
            # The v8 crate's build script downloads a prebuilt librusty_v8
            # archive; the sandbox has no network, so fetch it here and point
            # RUSTY_V8_ARCHIVE at it. Hashes match v8 150.3.0, pinned by
            # harness/core's Cargo.lock.
            rustyV8Archive = pkgs.fetchurl {
              url = "https://github.com/denoland/rusty_v8/releases/download/v150.3.0/librusty_v8_simdutf_release_${pkgs.stdenv.hostPlatform.rust.rustcTarget}.a.gz";
              hash =
                {
                  "x86_64-linux" = "sha256-2wl+bvpVp14L3oayuhl5g9CpG76DAfRVDEkNecB9evA=";
                  "aarch64-linux" = "sha256-WR80+czoM+IAeYduyM4gsR0Y6jGk9BL0u6EQGB3ZdrY=";
                  "x86_64-darwin" = "sha256-fs7glB27R0inqhS4+PufsVLUhj09NCLOshbnRBc+5mI=";
                  "aarch64-darwin" = "sha256-UfWFt8OGkwYSn/1haKjwuJqNSjhw3LBwlgwrT9fQSCU=";
                }
                .${pkgs.stdenv.hostPlatform.system}
                  or (throw "librusty_v8 prebuilt archive not pinned for ${pkgs.stdenv.hostPlatform.system}");
            };
            # Vendored Harness crates for the Maturin build, derived from
            # the lockfile; cargo is wired at the config level because
            # crane's layout does not satisfy cargoSetupHook.
            harnessVendor = craneLib.vendorCargoDeps {
              cargoLock = "${src}/harness/core/Cargo.lock";
            };
          in
          {
            # Only what the wheel build reads; vibe-rs comes from crane below,
            # which has its own source. Local cargo output and Python caches
            # are left out.
            src = lib.fileset.toSource {
              root = srcPath;
              fileset = lib.fileset.intersection withoutPythonCaches (
                lib.fileset.difference
                  (lib.fileset.unions [
                    (srcPath + "/pyproject.toml")
                    (srcPath + "/README.md")
                    (srcPath + "/LICENSE")
                    (srcPath + "/build_backend")
                    (srcPath + "/harness")
                    (srcPath + "/vibe")
                  ])
                  (
                    lib.fileset.unions [
                      (srcPath + "/vibe/cli-rust")
                      (lib.fileset.maybeMissing (srcPath + "/vibe/_bin"))
                      (lib.fileset.maybeMissing (srcPath + "/harness/core/target"))
                      (lib.fileset.maybeMissing (srcPath + "/harness/core/.cache"))
                    ]
                  )
              );
            };
            env = (old.env or { }) // {
              VIBE_SKIP_RUST_TUI = "1";
              MATURIN_NO_INSTALL_RUST = "1";
              RUSTY_V8_ARCHIVE = "${rustyV8Archive}";
            };
            # The Rust CLI is built by crane below and lands in the wheel
            # through its vibe/_bin include.
            prePatch = (old.prePatch or "") + "\nbash ${./vibe/pre-patch.sh} ${vibeRs}/bin/vibe-rs\n";
            # The backend detects an sdist by a PKG-INFO at the project root.
            postPatch = (old.postPatch or "") + "\ntouch PKG-INFO";
            # Shell steps live in nix/vibe/, one file each (xenolith).
            preBuild = (old.preBuild or "") + "\nbash ${./vibe/pre-build.sh} ${harnessVendor}/config.toml\n";
            nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [
              pkgs.cargo
              pkgs.rustc
            ];
            # This package's fixup shrinks the copied vibe-rs RUNPATH again.
            postFixup =
              (old.postFixup or "")
              + lib.optionalString pkgs.stdenv.isLinux ''
                find $out -path '*/vibe/_bin/vibe-rs' -exec patchelf --add-rpath ${audioLibPath} {} \;
              '';
          }
        )
      else
        prev.mistral-vibe;
  };

  python = pkgs.python314;

  # miniaudio in vibe-rs dlopens ALSA and PulseAudio, which NixOS only finds
  # through the binary's RUNPATH.
  audioLibPath = lib.makeLibraryPath [
    pkgs.alsa-lib
    pkgs.libpulseaudio
  ];

  craneLib = crane.mkLib pkgs;

  # The vendored fix (#1282), upstream's own since v3.1.0: the source is a
  # fileset, not the `vibe-rs-src` runCommand derivation. crane reads
  # Cargo.toml and walks the tree while evaluating; reading a derivation's
  # output there is import-from-derivation. build.rs embeds the release notes
  # from ../whats_new, above the crate, so the source keeps both directories
  # and builds from the crate; target/ stays out.
  vibeRs = craneLib.buildPackage {
    src = lib.fileset.toSource {
      root = srcPath + "/vibe";
      fileset = lib.fileset.difference (lib.fileset.unions [
        (srcPath + "/vibe/cli-rust")
        (srcPath + "/vibe/whats_new")
      ]) (lib.fileset.maybeMissing (srcPath + "/vibe/cli-rust/target"));
    };
    # toSource names the unpacked directory "source".
    sourceRoot = "source/cli-rust";
    cargoToml = srcPath + "/vibe/cli-rust/Cargo.toml";
    cargoLock = srcPath + "/vibe/cli-rust/Cargo.lock";
    cargoVendorDir = craneLib.vendorCargoDeps {
      cargoLock = "${src}/vibe/cli-rust/Cargo.lock";
    };
    # The dependency-only build stubs out every crate in `src`, including
    # the crossterm that [patch.crates-io] points at vendor/crossterm.
    # Restore its real sources so the crates built on it compile.
    extraDummyScript = ''
      rm -rf $out/cli-rust/vendor/crossterm
      cp -r ${src}/vibe/cli-rust/vendor/crossterm $out/cli-rust/vendor/crossterm
    '';
    # The default `voice` feature compiles the vendored miniaudio, which
    # loads ALSA at runtime on Linux. The darwin stdenv SDK resolves the
    # CoreAudio frameworks on its own.
    nativeBuildInputs = [ pkgs.pkg-config ];
    cargoExtraArgs = "--locked";
    doCheck = false;
  };

  pythonSet =
    (pkgs.callPackage pyproject-nix.build.packages {
      inherit python;
    }).overrideScope
      (
        lib.composeManyExtensions [
          pyproject-build-systems.overlays.default
          overlay
          pyprojectOverrides
        ]
      );
  inherit (pkgs.callPackages pyproject-nix.build.util { }) mkApplication;

  default = mkApplication {
    venv = pythonSet.mkVirtualEnv "mistralai-vibe-env" workspace.deps.default;
    package = pythonSet.mistral-vibe.overrideAttrs (old: {
      meta = (old.meta or { }) // {
        description = "Minimal CLI coding agent by Mistral";
        homepage = "https://github.com/mistralai/mistral-vibe";
        license = lib.licenses.asl20;
        mainProgram = "vibe";
        platforms = systems;
      };
    });
  };
in
{
  inherit default;
  # The full application with the Rust TUI forced via VIBE_CLI; one command,
  # so it stays inline (xenolith).
  rustCli = pkgs.writeShellScriptBin "vibe" ''exec env VIBE_CLI=rust "${default}/bin/vibe" "$@"'';
}
