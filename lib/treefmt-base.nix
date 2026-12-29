# The fleet's Nix formatters: ONE home (exported as `lib.treefmtBase`). A treefmt-nix module,
# so a flake that does not import the kit (kattakath/nix-config's treefmt.nix) imports it too:
#   imports = [ inputs.repo-kit.lib.treefmtBase ];
# nixfmt formats (RFC 166); deadnix (unused bindings) and statix (anti-patterns) lint-fix, and
# run first so nixfmt formats their output. Every value is mkDefault: a repo adds its own
# formatters (nix-config's prettier) or turns one off without a fight.
{ lib, ... }:
{
  programs.nixfmt.enable = lib.mkDefault true;
  programs.deadnix.enable = lib.mkDefault true;
  programs.statix.enable = lib.mkDefault true;
  settings.formatter = {
    deadnix.priority = lib.mkDefault 1;
    statix.priority = lib.mkDefault 2;
    nixfmt.priority = lib.mkDefault 3;
  };
}
