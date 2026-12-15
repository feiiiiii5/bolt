"""Run install.sh from a pipe, with or without a controlling terminal."""

import errno
import os
from pathlib import Path
import pty
import select
import signal
import subprocess
import sys
import time


shell, script, mode = sys.argv[1:]
payload = Path(script).read_bytes()
if mode == "headless":
    sys.exit(subprocess.run([shell], input=payload, start_new_session=True).returncode)

pid, terminal = pty.fork()
if pid == 0:
    os._exit(subprocess.run([shell], input=payload).returncode)

deadline = time.monotonic() + 10
try:
    os.write(terminal, b"sample answer\n")
    while True:
        if not select.select([terminal], [], [], max(0, deadline - time.monotonic()))[0]:
            os.kill(pid, signal.SIGKILL)
            raise RuntimeError("The installer did not exit")
        try:
            if not os.read(terminal, 4096):
                break
        except OSError as error:
            if error.errno != errno.EIO:
                raise
            break
finally:
    os.close(terminal)
    _, status = os.waitpid(pid, 0)
sys.exit(os.waitstatus_to_exitcode(status))
