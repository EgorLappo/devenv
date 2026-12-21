# devenv

## Quickstart

### New project

```sh
nix flake init -t github:EgorLappo/devenv
direnv allow
```

### Existing project

```nix
inputs.devenv.url = "github:EgorLappo/devenv";

outputs = { devenv, ... }: devenv.lib.mkProject {
  name = "my-project";
  pythonPackages = ps: with ps; [ numpy polars ];
  rPackages = rp: with rp; [ furrr ];
  packages = pkgs: with pkgs; [ bcftools ]
};
```

