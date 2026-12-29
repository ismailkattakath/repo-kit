# The fleet's GitHub owners: the ONE list. Read by lib/dependabot.nix (their actions skip
# Dependabot's cooldown) and by repoKit.shape.fleetOwners' default (their flake inputs must be
# locked once). kattakath/.github's actions/pin-guard keeps its own copy (a composite action
# cannot read a Nix file); a third owner goes in both.
[
  "kattakath"
  "ismailkattakath"
]
