{
  description = "meli: terminal e-mail client";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

  outputs =
    { self, nixpkgs }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "x86_64-darwin"
        "aarch64-darwin"
      ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});

      # Everything in meli's default feature set except "static": Nix
      # supplies openssl, curl, dbus and zlib instead of vendoring them.
      features = [
        "sqlite3"
        "notmuch"
        "smtp"
        "http"
        "dbus-notifications"
        "gpgme"
        "sequoia"
        "cli-docs"
        "jmap"
      ];

      # nettle-sys 2.x (via sequoia-openpgp) needs nettle 3: nettle 4
      # dropped <nettle/pgp.h>.
      nativeDeps =
        pkgs: with pkgs; [
          capnproto
          pkg-config
          installShellFiles
          makeWrapper
          mandoc
          rustPlatform.bindgenHook
        ];
      libDeps =
        pkgs:
        with pkgs;
        [
          openssl
          curl
          zlib
          sqlite
          nettle
        ]
        ++ lib.optional stdenv.hostPlatform.isLinux dbus;
      runtimeLibs =
        pkgs: with pkgs; [
          gpgme
          notmuch
        ];
      libPathVar =
        pkgs: if pkgs.stdenv.hostPlatform.isDarwin then "DYLD_LIBRARY_PATH" else "LD_LIBRARY_PATH";
    in
    {
      packages = forAllSystems (pkgs: {
        default = self.packages.${pkgs.stdenv.hostPlatform.system}.meli;
        meli = pkgs.rustPlatform.buildRustPackage {
          pname = "meli";
          version = (builtins.fromTOML (builtins.readFile ./meli/Cargo.toml)).package.version;
          src = pkgs.lib.cleanSource ./.;
          cargoLock.lockFile = ./Cargo.lock;

          buildAndTestSubdir = "meli";
          buildNoDefaultFeatures = true;
          buildFeatures = features;

          env.OPENSSL_NO_VENDOR = 1;

          nativeBuildInputs = nativeDeps pkgs;
          buildInputs = libDeps pkgs;

          # Tests want a writable $HOME and network-free sandbox quirks;
          # run them with `cargo test` in the dev shell instead.
          doCheck = false;

          # gpgme and notmuch are dlopen()ed at runtime.
          postInstall = ''
            installManPage meli/docs/*.{1,5,7}

            wrapProgram $out/bin/meli \
              --prefix ${libPathVar pkgs} : ${pkgs.lib.makeLibraryPath (runtimeLibs pkgs)}

            installShellCompletion --cmd meli \
              --bash <($out/bin/meli completions bash) \
              --fish <($out/bin/meli completions fish) \
              --zsh <($out/bin/meli completions zsh)
          '';

          meta = {
            description = "Terminal e-mail client and e-mail client library";
            homepage = "https://meli-email.org/";
            license = pkgs.lib.licenses.gpl3Plus;
            mainProgram = "meli";
          };
        };
      });

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          inputsFrom = [ self.packages.${pkgs.stdenv.hostPlatform.system}.meli ];
          packages = with pkgs; [
            cargo
            rustc
            clippy
            rustfmt
            rust-analyzer
          ];
          env.OPENSSL_NO_VENDOR = 1;
          shellHook =
            let
              var = libPathVar pkgs;
            in
            ''
              export ${var}=${pkgs.lib.makeLibraryPath (runtimeLibs pkgs)}''${${var}:+:''$${var}}
            '';
        };
      });

      formatter = forAllSystems (pkgs: pkgs.nixfmt);
    };
}
