#!/usr/bin/env python3
"""Keep a program running apart from the shell, so it survives a restart of Quickshell.

  keep.py attach NAME [-- CMD...]  talk to NAME (starting CMD first when it is not running) until it ends
  keep.py alive                    the names that run
  keep.py stop NAME

stdin lines go to the program, its output comes back. "#state TEXT" is remembered and "#stop" ends the program.
A new client first gets the state and the last line of each kind that says where the program is."""
import os, signal, socket, subprocess, sys, threading, time

DIR = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "hypr-keep")
REPLAY = ("casting", "apps", "volume", "error")


def path(name, ext="sock"):
    return os.path.join(DIR, f"{name}.{ext}")


def running(name):
    try: os.kill(int(open(path(name, "pid")).read()), 0)
    except (OSError, ValueError): return False
    return os.path.exists(path(name))


def serve(name, cmd):
    srv = socket.socket(socket.AF_UNIX)
    try: os.unlink(path(name))
    except OSError: pass
    srv.bind(path(name)); srv.listen()
    open(path(name, "pid"), "w").write(str(os.getpid()))
    lock, clients, memo = threading.Lock(), [], {}

    def send(c, data):
        try: c.sendall(data)
        except OSError:
            if c in clients: clients.remove(c)

    def output(stream, tag):
        for line in stream:
            data = tag + line.rstrip(b"\n") + b"\n"
            with lock:
                kind = line.split(b" ")[0].strip().rstrip(b":").decode(errors="replace")
                if kind in REPLAY: memo[kind] = data
                for c in list(clients): send(c, data)

    def stop():
        try: os.killpg(child.pid, signal.SIGTERM)
        except OSError: return
        t = threading.Timer(15, lambda: child.poll() is None and os.killpg(child.pid, signal.SIGKILL))
        t.daemon = True; t.start()

    def serve_client(c):
        for line in c.makefile("rb"):
            if line.startswith(b"#stop"): stop()
            elif line.startswith(b"#state "):
                with lock: memo["#state"] = b"o" + line
            else:
                try: child.stdin.write(line); child.stdin.flush()
                except (OSError, ValueError): pass

    def add(c):
        with lock:
            for k in sorted(memo, key=lambda k: k != "#state"): send(c, memo[k])
            clients.append(c)
        threading.Thread(target=serve_client, args=(c,), daemon=True).start()

    try:
        srv.settimeout(10)
        first = srv.accept()[0]; first.settimeout(None)   # nothing the program says is lost
        child = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, start_new_session=True)
        readers = [threading.Thread(target=output, args=a, daemon=True) for a in ((child.stdout, b"o"), (child.stderr, b"e"))]
        for t in readers: t.start()
        add(first)

        def accept():
            while True:
                try: c = srv.accept()[0]
                except TimeoutError: continue
                except OSError: return
                c.settimeout(None); add(c)
        threading.Thread(target=accept, daemon=True).start()
        child.wait()
        for t in readers: t.join(2)
    finally:
        for ext in ("sock", "pid"):
            try: os.unlink(path(name, ext))
            except OSError: pass
        for c in list(clients):
            try: c.shutdown(socket.SHUT_RDWR)
            except OSError: pass


def connect(name):
    c = socket.socket(socket.AF_UNIX)
    c.connect(path(name))
    return c


def attach(name, cmd):
    if not running(name):
        if not cmd: return
        try: os.unlink(path(name))
        except OSError: pass
        subprocess.Popen([sys.executable, os.path.abspath(__file__), "serve", name, "--", *cmd], start_new_session=True,
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    for _ in range(100):
        try: c = connect(name); break
        except OSError: time.sleep(0.05)
    else: sys.exit(f"error: could not start {name}")

    def forward():
        for line in sys.stdin.buffer:
            try: c.sendall(line)
            except OSError: break
        os._exit(0)   # the shell is gone: the program stays
    threading.Thread(target=forward, daemon=True).start()
    for line in c.makefile("rb"):
        out = sys.stderr.buffer if line[:1] == b"e" else sys.stdout.buffer
        out.write(line[1:]); out.flush()
    os._exit(0)


if __name__ == "__main__":
    os.makedirs(DIR, mode=0o700, exist_ok=True)
    what = sys.argv[1]
    if what == "alive":
        print("\n".join(f[:-4] for f in os.listdir(DIR) if f.endswith(".pid") and running(f[:-4])))
    elif what == "stop":
        if running(sys.argv[2]): connect(sys.argv[2]).sendall(b"#stop\n")
    elif what == "serve":
        serve(sys.argv[2], sys.argv[4:])
    elif what == "attach":
        attach(sys.argv[2], sys.argv[4:])
