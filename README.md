# devenv

## New project

```sh
nix flake init -t github:EgorLappo/devenv
direnv allow
```

## Existing project

```nix
inputs.devenv.url = "github:EgorLappo/devenv";

outputs = { devenv, ... }: devenv.lib.mkProject {
  name = "my-project";
  pythonPackages = ps: with ps; [ numpy polars ];
  rPackages = rp: with rp; [ furrr ];
};
```

## API

- `lib.mkProject { name; python ? pkgs: pkgs.python3; pythonPackages ? ps: [ ]; pythonProject ? null; rPackages ? null; packages ? pkgs: [ ]; env ? { }; unfree ? [ ]; }`: `devShells.default`, plus `packages.{image,sif}` and `apps.sif` on Linux. `python` is the interpreter, as in `mkPython`, and `python = null` leaves Python out. `pythonProject = ./.` adds the project's package (a `pyproject.toml` and `src/<package>`, with `pythonPackages` as its dependencies): editable install from `$REPO_ROOT/src` in the shell, and source-built for the container SIF image. R is included only when `rPackages` is given, and then Python gets rpy2, which loads the same R packages. The shell's R also has `mkR`'s default packages; the image has only `rPackages`. `packages` and `env` go into both the shell and the image. `unfree` names the unfree packages to allow (by `lib.getName`, e.g. `[ "sratoolkit" "ncbi-vdb" ]`); Hydra doesn't build those, so they build locally.
- `lib.mkPython pkgs { python ? pkgs.python3; extra ? ps: [ ]; jupyter ? true; rPackages ? null; rDefaults ? true; }`: with `rPackages` (`rp: [ ... ]`, as `mkR`'s `extra`), rpy2 loads `mkR`'s packages, the defaults among them unless `rDefaults = false`.
- `lib.mkR pkgs { extra ? rp: [ ]; defaults ? true; }`: `extra` plus a default set for interactive work (tidyverse, broom, scales, patchwork, cowplot, rmarkdown, knitr), which `defaults = false` leaves out.
- `lib.mkShell pkgs { python ? null; R ? null; packages ? [ ]; shellHook ? ""; ... }`: any other arguments go to `pkgs.mkShell`.
- `lib.mkContainer pkgs { name; python ? null; R ? null; packages ? [ ]; env ? { }; }`: `{ image; sif; }`, a docker archive and a script that converts it to `<name>.sif` with apptainer. The image has CA certificates in `/etc/ssl/certs`, so https works from jobs.
- `lib.eachSystem (pkgs: { ... })`: flake-utils' `eachSystem`, but given nixpkgs with `overlays.default` instead of the system name. `lib.pkgsFor system` returns the same nixpkgs. `lib.eachSystemWith { unfree = [ ... ]; } (pkgs: { ... })` does the same with those unfree packages allowed.
- `overlays.default`: adds `catppuccin-jupyterlab`, `jupyter-ruff`, `devenv-jupyterlab-settings` and `polars-wheel` to the Python package sets. It overrides nothing, so nothing gets rebuilt.
