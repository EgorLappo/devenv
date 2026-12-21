{
  toPythonModule,
  runCommand,
  writeText,
}:

let
  overrides = writeText "devenv-jupyterlab-overrides.json" (
    builtins.toJSON {
      "@jupyterlab/apputils-extension:themes" = {
        theme = "Catppuccin Mocha";
        preferred-light-theme = "Catppuccin Latte";
        preferred-dark-theme = "Catppuccin Mocha";
      };
    }
  );
in
toPythonModule (
  runCommand "devenv-jupyterlab-settings" { } ''
    settings=$out/share/jupyter/lab/settings
    mkdir -p $settings/overrides.d $out/etc/jupyter
    cp ${overrides} $settings/overrides.d/devenv.json
    echo "{\"LabApp\": {\"app_settings_dir\": \"$settings\"}}" \
      > $out/etc/jupyter/jupyter_lab_config.json
  ''
)
