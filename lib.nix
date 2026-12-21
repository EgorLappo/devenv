{
  nixpkgs,
  overlay,
  systems,
}:

let
  inherit (nixpkgs) lib;

  importPkgs =
    {
      system,
      unfree ? [ ],
    }:
    import nixpkgs {
      inherit system;
      overlays = [ overlay ];
      config = lib.optionalAttrs (unfree != [ ]) {
        allowUnfreePredicate = p: builtins.elem (lib.getName p) unfree;
      };
    };

  pkgsBySystem = lib.genAttrs systems (system: importPkgs { inherit system; });
in
rec {
  inherit systems;

  pkgsFor =
    system:
    pkgsBySystem.${system} or (import nixpkgs {
      inherit system;
      overlays = [ overlay ];
    });

  # flake-utils' eachSystem, except that `f` gets nixpkgs with overlays.default:
  #   outputs = { devenv, ... }: devenv.lib.eachSystem (pkgs: { devShells.default = ...; });
  eachSystem = eachSystemWith { };

  # eachSystem, with nixpkgs that allows the unfree packages named in `unfree`:
  #   devenv.lib.eachSystemWith { unfree = [ "sratoolkit" ]; } (pkgs: { ... })
  eachSystemWith =
    {
      unfree ? [ ],
    }:
    f:
    let
      pkgsOf =
        system: if unfree == [ ] then pkgsBySystem.${system} else importPkgs { inherit system unfree; };
      perSystem = lib.genAttrs systems (system: f (pkgsOf system));
      outputNames = lib.unique (lib.concatMap lib.attrNames (lib.attrValues perSystem));
    in
    lib.genAttrs outputNames (
      output:
      lib.mapAttrs (_: outputs: outputs.${output}) (lib.filterAttrs (_: o: o ? ${output}) perSystem)
    );

  mkProject =
    {
      name,
      python ? (pkgs: pkgs.python3),
      pythonPackages ? (_: [ ]),
      pythonProject ? null,
      rPackages ? null,
      packages ? (_: [ ]),
      env ? { },
      # unfree package allowlist by name
      unfree ? [ ],
    }:
    eachSystemWith { inherit unfree; } (
      pkgs:
      let
        inherit (pkgs.stdenv.hostPlatform) isLinux;

        projectPackage =
          editable: ps:
          let
            pyproject = lib.importTOML (pythonProject + "/pyproject.toml");
            pname = pyproject.project.name;
            inherit (pyproject.project) version;
            dependencies = pythonPackages ps;
            # "setuptools>=64" -> ps.setuptools
            requirement =
              r:
              ps.${
                lib.toLower (
                  lib.replaceStrings [ "_" "." ] [ "-" "-" ] (lib.head (lib.match "([A-Za-z0-9_.-]+).*" r))
                )
              };
          in
          if editable then
            ps.mkPythonEditablePackage {
              inherit pname version dependencies;
              root = "$REPO_ROOT/src";
              scripts = pyproject.project.scripts or { };
            }
          else
            ps.buildPythonPackage {
              inherit pname version dependencies;
              pyproject = true;
              src = lib.fileset.toSource {
                root = pythonProject;
                fileset = lib.fileset.unions [
                  (pythonProject + "/pyproject.toml")
                  (pythonProject + "/src")
                ];
              };
              build-system = map requirement pyproject.build-system.requires;
              pythonImportsCheck = [ (lib.replaceStrings [ "-" ] [ "_" ] pname) ];
            };

        pythonEnv =
          shell:
          if python == null then
            null
          else
            mkPython pkgs {
              python = python pkgs;
              extra = ps: pythonPackages ps ++ lib.optional (pythonProject != null) (projectPackage shell ps);
              jupyter = shell;
              inherit rPackages;
              rDefaults = shell;
            };

        REnv =
          shell:
          if rPackages == null then
            null
          else
            mkR pkgs {
              extra = rPackages;
              defaults = shell;
            };

        container = mkContainer pkgs {
          inherit name env;
          python = pythonEnv false;
          R = REnv false;
          packages = packages pkgs;
        };
      in
      {
        devShells.default = mkShell pkgs (
          env
          // {
            inherit name;
            python = pythonEnv true;
            R = REnv true;
            packages = packages pkgs ++ lib.optional isLinux pkgs.apptainer;
          }
        );

        packages = lib.optionalAttrs isLinux { inherit (container) image sif; };

        apps = lib.optionalAttrs isLinux {
          sif = {
            type = "app";
            program = lib.getExe container.sif;
            meta.description = "Build ${name}.sif from the image";
          };
        };
      }
    );

  mkPython =
    pkgs:
    {
      python ? pkgs.python3,
      extra ? (_: [ ]),
      jupyter ? true,
      rPackages ? null,
      rDefaults ? true,
    }:
    assert lib.assertMsg (
      python.pkgs ? catppuccin-jupyterlab
    ) "devenv: pkgs needs devenv.overlays.default (devenv.lib.pkgsFor and eachSystem apply it)";
    python.withPackages (
      ps:
      let
        wheel = ps.polars-wheel;
        ps' =
          ps
          // lib.optionalAttrs (pkgs.stdenv.hostPlatform.system == "x86_64-linux") {
            polars =
              lib.warnIf (lib.versionAtLeast ps.polars.version wheel.version)
                "devenv: nixpkgs has polars ${ps.polars.version} now (the wheel is ${wheel.version}). Check pl.Series(np.arange(40.0)).max() == 39 with it, then drop the wheel."
                wheel;
          };
      in
      [ ps.ipython ]
      ++ lib.optional (rPackages != null) (
        mkRpy2 ps (
          rPackageList pkgs {
            extra = rPackages;
            defaults = rDefaults;
          }
        )
      )
      ++ lib.optionals jupyter [
        ps.jupyter
        ps.catppuccin-jupyterlab
        ps.jupyter-ruff
        ps.devenv-jupyterlab-settings
      ]
      ++ extra ps'
    );

  # the R packages of mkR and of rpy2 in mkPython:
  # `extra` plus a default set for interactive work unless defaults = false
  rPackageList =
    pkgs:
    {
      extra,
      defaults ? true,
    }:
    lib.unique (
      lib.optionals defaults (
        with pkgs.rPackages;
        [
          tidyverse
          broom
          scales
          patchwork
          cowplot
          rmarkdown
          knitr
        ]
      )
      ++ extra pkgs.rPackages
    );

  mkR =
    pkgs:
    {
      extra ? (_: [ ]),
      defaults ? true,
    }:
    pkgs.rWrapper.override { packages = rPackageList pkgs { inherit extra defaults; }; };

  mkRpy2 =
    ps: rPackages:
    let
      rinterface = ps.rpy2-rinterface.overridePythonAttrs (old: {
        buildInputs = old.buildInputs ++ rPackages;
      });
    in
    ps.rpy2.override {
      rpy2-rinterface = rinterface;
      rpy2-robjects = ps.rpy2-robjects.override { rpy2-rinterface = rinterface; };
    };

  mkShell =
    pkgs:
    {
      python ? null,
      R ? null,
      packages ? [ ],
      shellHook ? "",
      ...
    }@args:
    pkgs.mkShell (
      removeAttrs args [
        "python"
        "R"
      ]
      // {
        packages =
          lib.optional (python != null) python
          ++ lib.optional (R != null) R
          ++ (with pkgs; [
            just
            ruff
            basedpyright
          ])
          ++ packages;

        shellHook = ''
          unset PYTHONPATH
          export REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
        ''
        + lib.optionalString (python != null) ''
          # basedpyright and editors find the env through .venv
          ln -sfn ${python} "$REPO_ROOT/.venv"
          alias py=python
        ''
        + lib.optionalString (R != null) ''
          # radian runs this R
          export R_BINARY=${R}/bin/R
          alias rs=Rscript
          alias r="radian -q --vanilla"
        ''
        + shellHook;
      }
    );

  # an environment as a SIF image:
  #   `image` is a docker archive, and
  #   `sif` a script that converts it to <name>.sif.
  mkContainer =
    pkgs:
    {
      name,
      python ? null,
      R ? null,
      packages ? [ ],
      env ? { },
    }:
    let
      root = pkgs.buildEnv {
        name = "${name}-container-root";
        paths =
          lib.optional (python != null) python
          ++ lib.optional (R != null) R
          ++ packages
          ++ (with pkgs; [
            bashInteractive
            coreutils
            findutils
            gnugrep
            gnused
            gawk
            gzip
            dockerTools.binSh
            dockerTools.usrBinEnv
          ]);
        pathsToLink = [
          "/bin"
          "/lib"
          "/share"
          "/usr/bin"
        ];
      };

      image = pkgs.dockerTools.buildLayeredImage {
        inherit name;
        tag = "latest";
        contents = [
          root
          pkgs.dockerTools.fakeNss
          pkgs.dockerTools.caCertificates
        ];
        compressor = "none";
        config.Env = lib.mapAttrsToList (n: v: "${n}=${toString v}") (
          {
            PATH = "/bin";
            LC_ALL = "C.UTF-8";
            TZ = "UTC";
            PYTHONDONTWRITEBYTECODE = 1;
            PYTHONUNBUFFERED = 1;
          }
          // env
        );
      };
    in
    {
      inherit image;

      sif = pkgs.writeShellApplication {
        name = "${name}-sif";
        runtimeInputs = [ pkgs.apptainer ];
        text = ''
          out="''${1:-${name}.sif}"
          rm -f "$out"
          apptainer build "$out" "docker-archive:${image}"
          echo "built $out ($(du -h "$out" | cut -f1))"
        '';
      };
    };
}
