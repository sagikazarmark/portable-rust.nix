"""Inspect a target binary or cdylib without executing it."""

from fnmatch import fnmatchcase
import json
from pathlib import Path
import re
import subprocess
import sys

llvm, metadata, path = sys.argv[1:]
policy = json.loads(metadata)
target = policy["target"]
library = policy["crateType"] == "cdylib"
arch = target["arch"]


def inspect(tool, *args):
    return subprocess.check_output([Path(llvm) / tool, *args, path], text=True)


def require(condition, detail):
    if not condition:
        sys.exit(f"portable-rust: {path}: {detail}")


def version(v):
    parts = [int(n) for n in v.split(".")]
    return tuple(parts + [0] * (3 - len(parts)))


def check_libraries(libraries, defaults):
    allowed = policy["allowedLibraries"]
    if allowed is None:
        allowed = defaults
    for name in sorted(libraries):
        require(any(fnmatchcase(name, pattern) for pattern in allowed),
                f"unexpected library: {name}")


if target["os"] == "darwin":
    cpu = "arm64" if arch == "aarch64" else "x86_64"
    # The first line is the input filename (itself in the store).
    headers = inspect("llvm-objdump", "--macho", "--private-headers").partition("\n")[2]
    kind = "DYLIB" if library else "EXECUTE"
    require(re.search(rf"MH_MAGIC_64\s+{cpu}\s+.*\b{kind}\b", headers, re.I), f"expected {cpu} {kind}")
    require("/nix/store/" not in headers, "Nix store in Mach-O load commands")
    minimum = re.search(r"\bminos\s+([\d.]+)", headers)
    require(minimum, "missing minimum macOS version")
    require(version(minimum[1]) <= version(target["macos"]),
            f"minimum macOS {minimum[1]} exceeds requested {target['macos']}")
    # --dylibs-used lists a dylib's own install name first (LC_ID_DYLIB).
    lines = inspect("llvm-objdump", "--macho", "--dylibs-used").splitlines()
    libraries = {line.strip().split(" (compatibility version")[0]
                 for line in lines[2 if library else 1:] if line.strip()}
    check_libraries(libraries, ["/usr/lib/*", "/System/Library/Frameworks/*"])
else:
    headers = inspect("llvm-readelf", "-h", "-l", "-d", "-W")
    machine = "AArch64" if arch == "aarch64" else "X86-64"
    require(re.search(rf"Machine:.*{machine}", headers, re.I), f"expected {arch}")
    if library:
        require(re.search(r"Type:\s+DYN", headers) and "INTERP" not in headers
                and not re.search(r"FLAGS_1.*\bPIE\b", headers), "expected a shared library")
    else:
        require(re.search(r"Type:\s+EXEC", headers) or "INTERP" in headers
                or re.search(r"FLAGS_1.*\bPIE\b", headers), "expected an executable")
    require("/nix/store/" not in headers, "Nix store in ELF loader or search paths")
    libraries = set(re.findall(r"NEEDED.*?\[(.*?)\]", headers))
    if target["libc"] == "musl":
        if library:
            check_libraries(libraries, ["libc.so"])
        else:
            require("INTERP" not in headers and not libraries, "expected a static musl executable")
    else:
        loader = ("/lib/ld-linux-aarch64.so.1" if arch == "aarch64"
                  else "/lib64/ld-linux-x86-64.so.2")
        if not library:
            require(f"interpreter: {loader}]" in headers, f"expected loader {loader}")
        allowed = {"libc.so.6", "libm.so.6", "libpthread.so.0", "libdl.so.2",
                   "librt.so.1", Path(loader).name}
        check_libraries(libraries, allowed)
        symbols = inspect("llvm-readelf", "--version-info", "-W")
        versions = re.findall(r"GLIBC_([0-9.]+)", symbols)
        require((library and not versions) or (versions and max(map(version, versions)) <= version(target["glibc"])),
                f"missing or incompatible glibc symbol versions (expected <= {target['glibc']})")
