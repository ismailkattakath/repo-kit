# kattakath/.github releases, NEWEST FIRST: the tag and the commit it points at.
#
# The `repo-shape` check reads this (a flake check has no network, so "current" must be a
# value the kit carries). A consumer's `kattakath/.github/...@<sha> # vX.Y.Z` pin passes when
# that tag and sha are within `repoKit.shape.sharedPinMaxBehind` of the head, or the release
# was still the newest within `cooldownDays` of the head's date, or the tag is newer than the
# head (its Dependabot ran ahead of the kit).
#
# One source with the template: repo-kit's `shared-pins-current` check fails until every pin
# in this repository (template included) equals the head, so when Dependabot bumps a pin to a
# new release, that PR stays red until shared-pins-sync adds the release here.
# `date` is the GitHub Release's publishedAt: the pin window counts a release that was the
# newest at any time in the cooldown before the head's date (repoKit.shape.cooldownDays).
# Written by scripts/shared-pins-sync.py --write from the Releases API (the shared-pins-sync
# workflow runs it on Dependabot bump PRs); ci's gate runs --check against the API.
[
  {
    tag = "v1.9.0";
    rev = "2acf5c6431bff30f49136559c3dc4c6e8e078efa";
    date = "2027-01-02T08:55:46Z";
  }
  {
    tag = "v1.8.1";
    rev = "838bb413555068e6a2bd0c7156b5c73eaa3927b9";
    date = "2027-01-02T08:00:14Z";
  }
  {
    tag = "v1.8.0";
    rev = "bdc0066a13474d8e48ccf9d931179d5aec8aa3f9";
    date = "2027-01-02T07:30:42Z";
  }
  {
    tag = "v1.7.1";
    rev = "0815edcf3dfb1810e46ad5aeae858f6f6f335129";
    date = "2027-01-02T06:41:39Z";
  }
  {
    tag = "v1.7.0";
    rev = "740ef8966503d4148f6d6024c36b830437bccdb9";
    date = "2027-01-02T06:34:27Z";
  }
  {
    tag = "v1.6.0";
    rev = "babb91de1264dbeb47906db67f8fc7879632645c";
    date = "2026-12-31T19:58:15Z";
  }
  {
    tag = "v1.5.1";
    rev = "deca74bcd87cced483f032dcefc7a6b2f66ec770";
    date = "2026-12-30T17:13:36Z";
  }
  {
    tag = "v1.5.0";
    rev = "5c5b7368944b39c33eca0ef16773f1cb453f3927";
    date = "2026-12-30T01:13:16Z";
  }
  {
    tag = "v1.4.3";
    rev = "fbaf1a31c8d211f089fbc100c9447403f82e8098";
    date = "2026-12-29T04:17:45Z";
  }
  {
    tag = "v1.4.1";
    rev = "26933d0dd150e639b0919e26a40e43dd12092fa7";
    date = "2026-12-29T03:55:55Z";
  }
  {
    tag = "v1.4.0";
    rev = "72ee7b2a4568ec6f409ccdd836cb66edbf96dead";
    date = "2026-12-29T02:57:38Z";
  }
  {
    tag = "v1.3.1";
    rev = "4315d7c61eaa3a76a45a46854f47cd4b642169af";
    date = "2026-12-29T02:10:59Z";
  }
  {
    tag = "v1.3.0";
    rev = "c0a85dfaf8db96a8caae33990721ba695dcafa5b";
    date = "2026-12-29T00:03:29Z";
  }
  {
    tag = "v1.2.4";
    rev = "f56c639850e886603466e77e90d0fb28bc701ee8";
    date = "2026-12-28T23:10:49Z";
  }
  {
    tag = "v1.2.3";
    rev = "840fc2eb3b0fd704ce0ed50a8ff8a7643dafff3a";
    date = "2026-12-22T21:23:22Z";
  }
  {
    tag = "v1.2.2";
    rev = "4cc50a31fb54f0a73da2358e90730d3310450446";
    date = "2026-12-22T20:40:38Z";
  }
  {
    tag = "v1.2.1";
    rev = "c3ee8525c92805251696f4c38c774cc3fc73054e";
    date = "2026-12-11T00:55:52Z";
  }
  {
    tag = "v1.2.0";
    rev = "a902bd23874fac263d47e9dd2f70c96dd945ea61";
    date = "2026-12-04T05:48:09Z";
  }
  {
    tag = "v1.1.0";
    rev = "39418bef7087bca062aa4c9faf80eaa9e7b646aa";
    date = "2026-11-29T05:44:48Z";
  }
]
