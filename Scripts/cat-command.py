#!/usr/bin/env python3
"""Send text CAT commands to a serial port, with no library involved.

Bench helper for radios with a Kenwood-style text protocol (the Elecraft K2
in the v1.6.0 bench run sheet, step 5.1). Each argument is one command,
terminated with `;`. A bare two-letter query such as `AI;` waits for the
radio's reply that starts with the same two letters, skipping anything else
the radio sends meanwhile (a K2 in auto-info mode sends `IF...;` frames
unprompted), and prints it. Any other command (`AI2;`) is written and not
answered, as the K2 does not answer a set.

    python3 Scripts/cat-command.py "$K2_SERIAL_PORT" 'AI;'
    python3 Scripts/cat-command.py "$K2_SERIAL_PORT" 'AI2;' 'AI;'

Why not `stty` and `printf > port`: on macOS `stty -f` settings on a
`/dev/cu.*` device are dropped when the last descriptor closes, so the next
`printf > port` opens at the driver default (9600 baud), and `head < port`
waits forever if nothing comes. This opens the port once, as the library
does (`IOKitSerialPort.open`: exclusive, raw, CLOCAL, no flow control, DTR
and RTS de-asserted, input flushed), sets 4800 8-N-2 by default (the K2),
and gives up on a reply after `--timeout` seconds.

Exit status: 0 when every query was answered, 1 when one timed out, 2 when
the port could not be opened (for example, the bridge still holds it).
"""

import argparse
import errno
import fcntl
import os
import select
import struct
import sys
import termios
import time


def open_port(path, baud, stop_bits):
    try:
        fd = os.open(path, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
    except OSError as error:
        hint = " (stop the bridge or any other program using it)" if error.errno == errno.EBUSY else ""
        print(f"cannot open {path}: {error.strerror}{hint}", file=sys.stderr)
        sys.exit(2)
    try:
        fcntl.ioctl(fd, termios.TIOCEXCL)
    except OSError:
        pass  # best effort, as in IOKitSerialPort
    attrs = termios.tcgetattr(fd)
    iflag, oflag, cflag, lflag, _, _, cc = attrs
    iflag &= ~(termios.IGNBRK | termios.BRKINT | termios.PARMRK | termios.ISTRIP | termios.INLCR
               | termios.IGNCR | termios.ICRNL | termios.IXON | termios.IXOFF | termios.IXANY)
    oflag &= ~termios.OPOST
    lflag &= ~(termios.ECHO | termios.ECHONL | termios.ICANON | termios.ISIG | termios.IEXTEN)
    cflag &= ~(termios.CSIZE | termios.PARENB | termios.CRTSCTS | termios.CSTOPB)
    cflag |= termios.CS8 | termios.CREAD | termios.CLOCAL
    if stop_bits == 2:
        cflag |= termios.CSTOPB
    speed = getattr(termios, f"B{baud}")
    cc[termios.VMIN], cc[termios.VTIME] = 0, 0
    termios.tcsetattr(fd, termios.TCSANOW, [iflag, oflag, cflag, lflag, speed, speed, cc])
    try:
        fcntl.ioctl(fd, termios.TIOCMBIC, struct.pack("i", termios.TIOCM_DTR | termios.TIOCM_RTS))
    except OSError:
        pass  # some USB-serial drivers ignore it; the library ignores it too
    termios.tcflush(fd, termios.TCIOFLUSH)
    return fd


def read_reply(fd, prefix, timeout):
    """The first `;`-terminated frame starting with `prefix`, or None."""
    buffer, deadline = b"", time.monotonic() + timeout
    while True:
        while b";" in buffer:
            frame, _, buffer = buffer.partition(b";")
            text = frame.decode("ascii", errors="replace").strip() + ";"
            if text.startswith(prefix):
                return text
            print(f"  (skipped {text})", file=sys.stderr)
        left = deadline - time.monotonic()
        if left <= 0:
            return None
        ready, _, _ = select.select([fd], [], [], left)
        if ready:
            try:
                buffer += os.read(fd, 256)
            except BlockingIOError:
                # select() said readable but the non-blocking read found
                # nothing yet; loop and wait again until the deadline.
                pass


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("port")
    parser.add_argument("commands", nargs="+", help="commands ending in ';', e.g. 'AI;' or 'AI2;'")
    parser.add_argument("--baud", type=int, default=4800)
    parser.add_argument("--stop-bits", type=int, choices=(1, 2), default=2)
    parser.add_argument("--timeout", type=float, default=2.0, help="seconds to wait for a reply")
    args = parser.parse_args()

    fd = open_port(args.port, args.baud, args.stop_bits)
    status = 0
    try:
        for command in args.commands:
            if not command.endswith(";"):
                command += ";"
            body = command[:-1]
            os.write(fd, command.encode("ascii"))
            termios.tcdrain(fd)
            if len(body) == 2 and body.isalpha():
                reply = read_reply(fd, body.upper(), args.timeout)
                if reply is None:
                    print(f"{command} -> no reply within {args.timeout:g} s")
                    status = 1
                else:
                    print(reply)
            else:
                print(f"sent {command}")
                time.sleep(0.1)   # let the radio act on a set before the next command
    finally:
        os.close(fd)
    return status


if __name__ == "__main__":
    sys.exit(main())
