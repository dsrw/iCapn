#!/usr/bin/env python3
# Tail the iCap'n CDC serial debug stream. Usage: python3 scripts/batt_tail.py [seconds]
# Ctrl-C to stop. With no arg, runs until interrupted.
import os, sys, time, termios
PORT = "/dev/cu.usbmodem2301"
secs = float(sys.argv[1]) if len(sys.argv) > 1 else None
fd = os.open(PORT, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
a = termios.tcgetattr(fd); a[4] = termios.B115200; a[5] = termios.B115200
termios.tcsetattr(fd, termios.TCSANOW, a)
buf = b""; t0 = time.time()
try:
    while secs is None or time.time() - t0 < secs:
        try: chunk = os.read(fd, 512)
        except OSError: chunk = b""
        if chunk:
            buf += chunk
            while b"\n" in buf:
                line, buf = buf.split(b"\n", 1)
                print(line.decode("ascii", "replace")); sys.stdout.flush()
        else:
            time.sleep(0.02)
except KeyboardInterrupt:
    pass
finally:
    os.close(fd)
