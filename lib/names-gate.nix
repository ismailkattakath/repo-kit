# lib.adultVocab and lib.namesGate: the ONE home of the public-tree names gate (fleet d3b-14,
# policy-home-coupling). Moved from ismailkattakath/scrape-harness flake.nix (lib.adultVocab,
# lib.namesGate; decision SH-0001 there), which nix-apify consumed through a scrape-harness input
# only for this. Behaviour and messages are unchanged, so a consumer switches by changing the input.
{ lib }:
rec {
  # A small word-bounded denylist of adult-domain vocabulary, for the text files of a public tree.
  # Split strings, so this file never matches itself.
  adultVocab =
    "\\b("
    + lib.concatStringsSep "|" [
      ("esc" + "orts?")
      ("x" + "xx")
      ("ns" + "fw")
      ("ero" + "tic")
      ("por" + "n")
      ("only" + "fans")
      ("sex" + "[ -]?work(ers?)?")
      ("hoo" + "kers?")
      ("feti" + "sh")
      ("cam" + "girls?")
    ]
    + ")\\b";

  # A derivation that fails when `src` (a public tree) names a private name (`privateNames`, an ERE;
  # null skips that grep) or carries adultVocab (text files only, -I: random bytes can spell a short
  # word). It prints file:line only, never the line. Planted-violation proofs show each grep can
  # fail: one vocab word always, and each `planted` sample (which must match `privateNames`) when given.
  # Private names never belong in a public tree's source: pass them from outside it (an env-free
  # input), or leave privateNames null and let ci-land's literal gate carry them.
  namesGate =
    {
      pkgs,
      src,
      privateNames ? null,
      planted ? [ ],
    }:
    pkgs.runCommandLocal "no-consumer-names" { nativeBuildInputs = [ pkgs.gnugrep ]; } (
      lib.optionalString (privateNames != null) ''
        rc=0; grep -rniE ${lib.escapeShellArg privateNames} ${src} > hits || rc=$?
        [ "$rc" -le 1 ] || { echo "no-consumer-names: the names pattern did not run (grep exit $rc)" >&2; exit 2; }
        if [ "$rc" -eq 0 ]; then
          echo "no-consumer-names: a private consumer is named in this public repo (file:line):" >&2
          cut -d: -f1-2 hits | sed 's|${src}/||' >&2
          exit 1
        fi
      ''
      + ''
        rc=0; grep -rniIE ${lib.escapeShellArg adultVocab} ${src} > hits || rc=$?
        [ "$rc" -le 1 ] || { echo "no-consumer-names: the vocabulary pattern did not run (grep exit $rc)" >&2; exit 2; }
        if [ "$rc" -eq 0 ]; then
          echo "no-consumer-names: adult-domain vocabulary in this repo (file:line; SH-0001):" >&2
          cut -d: -f1-2 hits | sed 's|${src}/||' >&2
          exit 1
        fi
        mkdir planted
        printf 'a %s fixture\n' "N""SFW" > planted/y
        grep -qiIE ${lib.escapeShellArg adultVocab} planted/y || { echo "no-consumer-names: a planted word was not found" >&2; exit 1; }
      ''
      + lib.optionalString (privateNames != null) (
        lib.concatMapStrings (s: ''
          printf 'see %s\n' ${lib.escapeShellArg s} > planted/x
          grep -qiE ${lib.escapeShellArg privateNames} planted/x || { echo "no-consumer-names: a planted name was not found" >&2; exit 1; }
        '') planted
      )
      + ''
        touch "$out"
      ''
    );
}
