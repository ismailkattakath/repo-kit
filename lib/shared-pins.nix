# kattakath/.github releases, NEWEST FIRST: the tag and the commit it points at.
#
# The `repo-shape` check reads this (a flake check has no network, so "current" must be a
# value the kit carries). A consumer's `kattakath/.github/...@<sha> # vX.Y.Z` pin passes when
# that tag and sha are within `repoKit.shape.sharedPinMaxBehind` of the head, or when the tag
# is newer than the head (its Dependabot ran ahead of the kit).
#
# One source with the template: repo-kit's `shared-pins-current` check fails until every pin
# in this repository (template included) equals the head, so when Dependabot bumps a pin to a
# new release, that PR stays red until the release is added here.
# Source: `gh api repos/kattakath/.github/tags` (2026-12-28).
[
  {
    tag = "v1.2.3";
    rev = "840fc2eb3b0fd704ce0ed50a8ff8a7643dafff3a";
  }
  {
    tag = "v1.2.2";
    rev = "4cc50a31fb54f0a73da2358e90730d3310450446";
  }
  {
    tag = "v1.2.1";
    rev = "c3ee8525c92805251696f4c38c774cc3fc73054e";
  }
  {
    tag = "v1.2.0";
    rev = "a902bd23874fac263d47e9dd2f70c96dd945ea61";
  }
  {
    tag = "v1.1.0";
    rev = "39418bef7087bca062aa4c9faf80eaa9e7b646aa";
  }
]
