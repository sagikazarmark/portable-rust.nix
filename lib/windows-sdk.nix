{
  lib,
  runCommandLocal,
  fetchurl,
  xwin,
  cacert,
}:
let
  # Visual Studio 17.14.47: Windows SDK 10.0.26100 and MSVC CRT 14.44.
  # Pin the channel itself so an update to aka.ms cannot change the inputs.
  manifest = fetchurl {
    url = "https://download.visualstudio.microsoft.com/download/pr/818333a1-5ddd-4c7f-90ab-8c5c9d9fe944/ed3b9b0dbf7910ab676d62db93031fe6709954463e9da2d13c1bd62f36328991/VisualStudio.17.Release.chman";
    hash = "sha256-FMzdSSmqCLKjgfNcsZsv1lJC2y+ip904fFlbgXp+2Zs=";
  };
  command = "${lib.getExe xwin} --accept-license --manifest ${manifest} --arch x86_64";
  # Hash the downloads, not the extracted tree: xwin adds case aliases only
  # on case-sensitive filesystems. Unpack once per build platform, offline.
  downloads =
    runCommandLocal "xwin-downloads-17.14.47-x86_64"
      {
        outputHashMode = "recursive";
        outputHash = "sha256-Bxy73uaGQjVwPUje1aOoC4e/XFeBNbYXAJhCxSxYu0M=";
        nativeBuildInputs = [ cacert ];
        impureEnvVars = lib.fetchers.proxyImpureEnvVars;
      }
      ''
        # Nix supplies an empty string for unset impure variables.
        if [[ -z $HTTPS_PROXY ]]; then unset HTTPS_PROXY; fi
        ${command} --cache-dir "$out" --http-retry 3 download
      '';
in
runCommandLocal "xwin-sdk-17.14.47-x86_64" { } ''
  mkdir cache
  ln -s ${downloads}/dl cache/dl
  ${command} --cache-dir "$PWD/cache" splat --copy --output "$out"
''
