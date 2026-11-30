{ lib, ... }:
let
  personal = import ./personal-identity.nix;
in
{
  # Work Macs: commits use the work identity and key everywhere...
  programs.git = {
    settings.user = {
      email = lib.mkForce "s.vezzalini@iungo.it";
      name = lib.mkForce "s.vezzalini";
      signingkey = lib.mkForce "0A1E5F19CCE8DE9357D894CB19421C9B54298D5F";
    };
    # ...except in personal repositories, picked by folder. ghq files a repo under
    # ~/projects/<host>/<owner>/<repo>, so the personal owners are listed; ~/projects/personal
    # holds what has no remote to file it under. `gitdir:` is case-sensitive: the folder is
    # ~/projects, lowercase.
    includes =
      map
        (dir: {
          condition = "gitdir:${dir}";
          contents = personal;
        })
        [
          "~/projects/github.com/vezzalinistefano/"
          "~/projects/gitlab.com/s.vezzalini/"
          "~/projects/personal/"
          "~/.nix/"
        ];
  };
}
