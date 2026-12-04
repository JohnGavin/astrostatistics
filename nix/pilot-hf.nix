# A small shell that provides the `hf` program (the Hugging Face command line) for the upload step of the GitHub
# Actions shard pilot (plans/0038-actions-shard-pilot.md). The project's own shell, default.nix, does not hold it, and
# is not changed for the pilot, so its cache key is not either. The package set is the SAME pinned one as
# default.nix: its tarball address is read from that file, so the pin has one home (default.R's `date`).
#   nix-shell nix/pilot-hf.nix --run "hf --version"
# scripts/upload_hf.sh is run inside this shell by R/pilot_shard.R (pilot_hf_command()); the token is read by `hf`
# from the HF_TOKEN environment variable and is not mentioned here.
let
  text = builtins.readFile ../default.nix;
  lines = builtins.filter (l: builtins.isString l && builtins.match ".*fetchTarball \"[^\"]+\".*" l != null) (builtins.split "\n" text);
  pin = builtins.head (builtins.match ".*fetchTarball \"([^\"]+)\".*" (builtins.head lines));
  pkgs = import (fetchTarball pin) { };
in
pkgs.mkShell {
  packages = [ pkgs.python3Packages.huggingface-hub ];
}
