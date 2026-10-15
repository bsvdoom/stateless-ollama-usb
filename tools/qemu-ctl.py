#!/usr/bin/env python3
"""Drive a VM started by `tools/test-qemu.sh --headless`.

  qemu-ctl.py shot OUT.png             screenshot of the VM display
  qemu-ctl.py key KEYS                 send a key combo, e.g. alt-f2
  qemu-ctl.py wait REGEX [TIMEOUT]     wait until the serial log matches REGEX
  qemu-ctl.py run 'CMD' [TIMEOUT]      run CMD in the root shell on the serial console
                                       (--direct mode); prints output, exits with CMD's status
  qemu-ctl.py runfile SCRIPT [TIMEOUT] same, for a local bash script (e.g. tests/guest/*.sh)
  qemu-ctl.py quit                     power off the VM immediately

Env: QEMU_VM=NAME selects a VM started with --name NAME (default: vm).
"""
import base64
import os
import re
import socket
import sys
import time

# which VM (tools/test-qemu.sh --name); default "vm"
QDIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "cache", "qemu",
                    os.environ.get("QEMU_VM", "vm"))
MONITOR = os.path.join(QDIR, "monitor.sock")
SERIAL = os.path.join(QDIR, "serial.sock")
SERIAL_LOG = os.path.join(QDIR, "serial.log")


def connect(path):
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.connect(path)
    return s


def read_until(s, pattern, timeout):
    s.settimeout(1)
    buf, deadline = b"", time.monotonic() + timeout
    while time.monotonic() < deadline:
        try:
            chunk = s.recv(65536)
        except socket.timeout:
            continue
        if not chunk:
            break
        buf += chunk
        m = re.search(pattern, buf)
        if m:
            return buf, m
    raise TimeoutError(f"no match for {pattern!r} within {timeout}s; got tail: {buf[-500:]!r}")


def monitor(cmd):
    s = connect(MONITOR)
    read_until(s, rb"\(qemu\) ", 10)
    s.sendall(cmd.encode() + b"\n")
    out, _ = read_until(s, rb"\(qemu\) ", 30)
    s.close()
    return out


def cmd_shot(out):
    monitor(f"screendump {os.path.abspath(out)} -f png")
    print(out)


def cmd_wait(regex, timeout=600):
    deadline = time.monotonic() + float(timeout)
    while time.monotonic() < deadline:
        try:
            with open(SERIAL_LOG, "rb") as f:
                if re.search(regex.encode(), f.read()):
                    print(f"matched: {regex}")
                    return 0
        except FileNotFoundError:
            pass
        time.sleep(2)
    print(f"timeout waiting for: {regex}", file=sys.stderr)
    return 1


def cmd_run(command, timeout=300):
    s = connect(SERIAL)
    # The quotes split the markers so the echoed command line itself never matches.
    line = f"echo __QB''EGIN__; ( {command} ) 2>&1; echo __QE''ND__$?\r"
    s.sendall(b"\r")
    time.sleep(0.5)
    s.sendall(line.encode())
    buf, m = read_until(s, rb"__QEND__(\d+)", float(timeout))
    s.close()
    body = buf[: m.start()]
    body = body[body.rfind(b"__QBEGIN__") + len(b"__QBEGIN__"):]
    text = body.decode(errors="replace").replace("\r", "").strip("\n")
    if text:
        print(text)
    return int(m.group(1))


def cmd_runfile(path, timeout=300):
    # base64 on one line: no tab-completion or heredoc surprises in the interactive shell
    with open(path, "rb") as f:
        payload = base64.b64encode(f.read()).decode()
    return cmd_run(f"echo {payload} | base64 -d | bash", timeout)


def main(argv):
    if len(argv) < 2:
        print(__doc__)
        return 2
    action, args = argv[1], argv[2:]
    if action == "shot":
        cmd_shot(*args)
    elif action == "key":
        monitor(f"sendkey {args[0]}")
    elif action == "wait":
        return cmd_wait(*args)
    elif action == "run":
        return cmd_run(*args)
    elif action == "runfile":
        return cmd_runfile(*args)
    elif action == "quit":
        try:
            monitor("quit")
        except (ConnectionError, TimeoutError):
            pass
    else:
        print(__doc__)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
