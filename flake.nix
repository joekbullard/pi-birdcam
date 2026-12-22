{
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (s: f nixpkgs.legacyPackages.${s});

      # deps.fnl dependency manager (https://codeberg.org/andreyorst/deps.fnl).
      # A single Fennel script; pinned to a commit. To update: change rev,
      # set hash = "", rebuild, and copy the hash from the error message.
      mkDeps = pkgs: pkgs.stdenvNoCC.mkDerivation rec {
        pname = "deps-fnl";
        version = "0.3.0-dev-${builtins.substring 0 7 rev}";
        rev = "62a725b394eafeaa037792cf881f4db5fbd48670";
        src = pkgs.fetchurl {
          url = "https://codeberg.org/andreyorst/deps.fnl/raw/commit/${rev}/deps";
          hash = "sha256-iePsBB91LRNOPXUrlY27znjGRe+cyhPZg1vfiZ5caZI=";
        };
        dontUnpack = true;
        nativeBuildInputs = [ pkgs.makeWrapper ];
        installPhase = ''
          install -Dm755 $src $out/libexec/deps
          # deps re-runs fennel via `dofile` on the lowest `arg` entry, so it
          # must be started as `lua <fennel-script>`. Nix's bin/fennel wrapper
          # runs `lua -e '<path setup>' ...`, which breaks that, so point the
          # shebang at plain Lua plus the standalone fennel script in the rock.
          fennelScript=$(find ${pkgs.lua54Packages.fennel}/ -path '*-rocks/fennel/*/bin/fennel' | head -1)
          test -n "$fennelScript" || { echo "standalone fennel script not found" >&2; exit 1; }
          substituteInPlace $out/libexec/deps \
            --replace-fail "#!/usr/bin/env fennel" "#!${pkgs.lua5_4}/bin/lua $fennelScript"
          # deps shells out to fennel, git and luarocks.
          makeWrapper $out/libexec/deps $out/bin/deps \
            --prefix PATH : ${pkgs.lib.makeBinPath [
              pkgs.lua54Packages.fennel pkgs.git pkgs.lua54Packages.luarocks
            ]}
        '';
      };
    in {
      packages = forAllSystems (pkgs: {
        deps = mkDeps pkgs;
      });

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          # luarocks looks for C headers in /usr/include, which doesn't exist
          # on NixOS. Point it at Nix's OpenSSL so rocks like luasec can build.
          # (LUAROCKS_CONFIG replaces only the per-user config; the system one
          # from Nix is still loaded.)
          LUAROCKS_CONFIG = pkgs.writeText "luarocks-config.lua" ''
            variables = {
              OPENSSL_INCDIR = "${pkgs.openssl.dev}/include",
              OPENSSL_LIBDIR = "${pkgs.lib.getLib pkgs.openssl}/lib",
            }
          '';
          packages = with pkgs; [
            lua5_4                # match the Pi's runtime (or luajit)
            lua54Packages.fennel  # compiler + REPL
            lua54Packages.luarocks # for :rock deps
            git                   # for :git deps
            gcc                   # building rocks with C code
            fennel-ls             # language server
            fnlfmt                # formatter
            (mkDeps pkgs)         # deps.fnl dependency manager
          ];
        };
      });
    };
}
