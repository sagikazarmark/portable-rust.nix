# Use the consumer's actual project and header generator. Pin it only for
# this check; users of portable-rust do not need a PHP platform flake input.
{ pkgs, portableRust }:
let
  upstream = builtins.fetchTarball {
    url = "https://github.com/sagikazarmark/ext-php-rs.nix/archive/879af563e1298dafe40bb465896f55a0a8b6dfaf.tar.gz";
    sha256 = "sha256-88SRDBQf/qw0O5Kvaj4QemsGoa4eLoWagVthWBli/bI=";
  };
  phpPlatform = pkgs.callPackage (upstream + "/lib") { };
  php = pkgs.php84;
  target = portableRust.targets.x86_64-linux-glibc;
  headers = phpPlatform.mkPhpHeaders {
    inherit php target;
    ztsSupport = false;
  };
  src = upstream + "/templates/default";
in
portableRust.buildRustPackage {
  inherit src target;
  pname = "hello";
  version = "0.1.0";
  cargoLock.lockFile = src + "/Cargo.lock";
  crateType = "cdylib";
  installPath = "lib/php/extensions/hello.so";
  env.PHP = "${headers}/bin/php";
  env.PHP_CONFIG = "${headers}/bin/php-config";
  postInstallCheck = ''
    ${php}/bin/php -n -d extension="$out/lib/php/extensions/hello.so" \
      -r 'echo hello_world("Nix"), PHP_EOL;' | grep -Fx 'Hello, Nix!'
  '';
}
