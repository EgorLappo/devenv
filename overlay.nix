_final: prev: {
  pythonPackagesExtensions = prev.pythonPackagesExtensions ++ [
    (pyfinal: _pyprev: {
      catppuccin-jupyterlab = pyfinal.callPackage ./pkgs/catppuccin-jupyterlab.nix { };
      jupyter-ruff = pyfinal.callPackage ./pkgs/jupyter-ruff.nix { };
      devenv-jupyterlab-settings = pyfinal.callPackage ./pkgs/jupyterlab-settings.nix { };
      polars-wheel = pyfinal.callPackage ./pkgs/polars-wheel.nix { };
    })
  ];
}
