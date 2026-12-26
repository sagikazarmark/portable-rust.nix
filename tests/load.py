"""Load the installed cdylib and exercise its C ABI in a native process."""

import ctypes
import os
import sys

module = ctypes.CDLL(os.path.abspath(sys.argv[1]))
module.probe_pid.restype = ctypes.c_uint32
if module.probe_pid() != os.getpid():
    sys.exit("probe_pid() returned the wrong PID")
