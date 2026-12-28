# repoKit.namesGate: the opt-in `no-consumer-names` check on the flake's own source, through
# lib.namesGate (lib/names-gate.nix). For a PUBLIC repository: adult-domain vocabulary always, and
# private names when `privateNames` is given (from outside the tree, never listed in it).
{
  config,
  lib,
  self,
  ...
}:
let
  inherit (lib) mkOption types;
  cfg = config.repoKit.namesGate;
  gate = import ../lib/names-gate.nix { inherit lib; };
in
{
  options.repoKit.namesGate = {
    enable = mkOption {
      type = types.bool;
      default = false;
      description = "Add the `no-consumer-names` flake check (lib.namesGate) over this repository's source: no adult-domain vocabulary, and no `privateNames` match. Opt-in, for public repositories.";
    };
    privateNames = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = "An ERE of names this public tree must never carry, or null (the default: let ci-land's literal gate carry them). Never write the names into the tree itself: a list in the tree publishes what it guards.";
    };
    planted = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = "Samples that must match `privateNames`, proving that grep can fail.";
    };
  };

  config.perSystem =
    { pkgs, ... }:
    {
      checks = lib.optionalAttrs cfg.enable {
        no-consumer-names = gate.namesGate {
          inherit pkgs;
          src = self;
          inherit (cfg) privateNames planted;
        };
      };
    };
}
