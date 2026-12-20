#!/usr/bin/env python3
"""Run examples/demo.sh in a pseudo-terminal, send scripted keystrokes and
write the session as an asciicast v2 file.

    python3 scripts/record_cast.py OUTPUT.cast COLS ROWS
"""

import fcntl
import json
import os
import pty
import select
import struct
import sys
import termios
import time

PROMPT = "\x1b[1;32m$\x1b[0m "
COMMAND = "./examples/demo.sh"

UP = "\x1b[A"
DOWN = "\x1b[B"
RIGHT = "\x1b[C"
ENTER = "\r"
SPACE = " "

# (delay before the key in seconds, key)
KEYS = [
    # Continue? -> Yes
    (1.2, DOWN), (0.6, UP), (0.6, ENTER),
    # Pick a color (default Green) -> Blue
    (1.0, DOWN), (0.7, ENTER),
    # Favorite fruit? -> Cherry
    (1.0, DOWN), (0.5, DOWN), (0.7, ENTER),
    # Which shells? (Bash, Zsh pre-checked, cursor on Zsh) -> uncheck Zsh, check Fish
    (1.0, SPACE), (0.6, DOWN), (0.5, SPACE), (0.8, ENTER),
    # Month? -> scroll down to November
    *[(1.0 if i == 0 else 0.18, DOWN) for i in range(10)],
    (0.8, ENTER),
    # Month (3 columns)? -> right, down -> June
    (1.0, RIGHT), (0.5, DOWN), (0.8, ENTER),
    # Month (compact)? -> right, right -> September
    (1.0, RIGHT), (0.5, RIGHT), (0.8, ENTER),
    # Months (4 rows max)? -> check January, then May
    (1.0, SPACE), (0.5, RIGHT), (0.5, SPACE), (0.8, ENTER),
]


def main():
    out_path = sys.argv[1]
    cols = int(sys.argv[2])
    rows = int(sys.argv[3])

    events = []
    start = time.monotonic()

    def emit(data):
        events.append([round(time.monotonic() - start, 6), "o", data])

    # Fake a prompt and "type" the command.
    emit(PROMPT)
    time.sleep(0.6)
    for char in COMMAND:
        emit(char)
        time.sleep(0.05)
    time.sleep(0.4)
    emit("\r\n")

    env = dict(os.environ, TERM="xterm-256color", LC_ALL="C", COLUMNS=str(cols), LINES=str(rows))
    pid, fd = pty.fork()
    if pid == 0:
        os.execvpe("bash", ["bash", COMMAND], env)

    fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))
    decoder_buffer = b""
    keys = list(KEYS)
    next_key_at = time.monotonic() + keys[0][0]

    while True:
        timeout = max(0.0, next_key_at - time.monotonic()) if keys else 0.2
        ready, _, _ = select.select([fd], [], [], timeout)
        if ready:
            try:
                chunk = os.read(fd, 4096)
            except OSError:
                break
            if not chunk:
                break
            # Answer cursor position reports (no real terminal behind us).
            # The size query moves to the far corner first: report the
            # bottom-right cell so ask sees the real terminal size.
            size_query = b"\x1b[9999;9999H\x1b[6n"
            for _ in range(chunk.count(size_query)):
                os.write(fd, f"\x1b[{rows};{cols}R".encode())
            chunk = chunk.replace(size_query, b"\x1b[9999;9999H")
            for _ in range(chunk.count(b"\x1b[6n")):
                os.write(fd, b"\x1b[1;1R")
            chunk = chunk.replace(b"\x1b[6n", b"")
            decoder_buffer += chunk
            try:
                text = decoder_buffer.decode("utf-8")
                decoder_buffer = b""
            except UnicodeDecodeError:
                continue
            emit(text)
        elif keys and time.monotonic() >= next_key_at:
            _, key = keys.pop(0)
            os.write(fd, key.encode())
            if keys:
                next_key_at = time.monotonic() + keys[0][0]

    os.waitpid(pid, 0)
    emit(PROMPT)
    time.sleep(1.0)
    emit("")

    with open(out_path, "w", encoding="utf-8") as cast:
        header = {"version": 2, "width": cols, "height": rows, "timestamp": int(time.time())}
        cast.write(json.dumps(header) + "\n")
        for event in events:
            cast.write(json.dumps(event) + "\n")


if __name__ == "__main__":
    main()
