{ pkgs, ... }:
{
  name = "ocredence";
  compiler-nix-name = "ghc912"; # Version of GHC to use

  # Requires building some packages from source
  # crossPlatforms =
  #   p:
  #   pkgs.lib.optionals pkgs.stdenv.hostPlatform.isx86_64 (
  #     [
  #       p.mingwW64
  #       p.ghcjs
  #     ]
  #     ++ pkgs.lib.optionals pkgs.stdenv.hostPlatform.isLinux [
  #       p.musl64
  #     ]
  #   );

  # Tools to include in the development shell
  shell = {
    buildInputs = with pkgs; [
      just
      haskell-language-server
      osrm-backend
    ];

    tools = {
      cabal = "latest";
      hlint = "latest";
      haskell-language-server = "latest";
      fourmolu = "0.18.0.0";
      hoogle = "latest";
      ghcid = "latest";
    };
  };
}
