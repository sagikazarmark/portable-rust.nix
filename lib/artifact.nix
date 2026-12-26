# Operate on the final installed artifact, after any application-specific edits.
{
  lib,
  llvm,
  rcodesign,
  python3,
  target,
  crateType,
  allowedLibraries,
}:
let
  policy = builtins.toJSON { inherit target crateType allowedLibraries; };
  checkArtifact = path: ''
    ${python3}/bin/python3 ${./check.py} ${llvm}/bin ${lib.escapeShellArg policy} "${path}"
  '';
  # Zig includes store paths in DWARF even for release builds. Modifying
  # Mach-O invalidates the linker's ad hoc signature.
  stripDebug = path: ''
    ${llvm}/bin/llvm-strip --strip-debug "${path}"
    ${lib.optionalString (target.os == "darwin") ''${lib.getExe rcodesign} sign "${path}"''}
  '';
in
{
  inherit checkArtifact stripDebug;
  artifactAttrs =
    {
      path,
      release ? true,
      postFixup ? "",
      postInstallCheck ? "",
    }:
    {
      doInstallCheck = true;
      postInstallCheck = postInstallCheck + "\n" + checkArtifact path;
    }
    // lib.optionalAttrs release {
      postFixup = postFixup + "\n" + stripDebug path;
      allowedReferences = [ ];
    };
}
// lib.optionalAttrs (crateType == "bin") { checkExecutable = checkArtifact; }
