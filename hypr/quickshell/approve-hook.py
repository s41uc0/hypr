#!/usr/bin/env python3
# Claude Code permission requests on the desktop (ApproveState.qml / ApprovePanel.qml).
#
#   request          the PermissionRequest hook: hand the request to the shell, wait, print the decision
#   event            PreToolUse, PostToolUse, Stop, SessionEnd ...: forget answered requests, status lines
#   list             what the shell shows, as json
#   answer ID allow|deny, init, auto on|off      used by the shell
#
# Claude Code shows its own dialog in the terminal while `request` waits. Printing nothing means
# "no decision", so every failure here ends in exit 0 without output: never an allow by default.
# Everything lives in $XDG_RUNTIME_DIR/hypr-approve, writable by the user only.
import json, os, signal, stat, subprocess, sys, time, unicodedata

HERE = os.path.dirname(os.path.abspath(__file__))
RUNTIME = os.environ.get("XDG_RUNTIME_DIR", "")
DIR = os.path.join(RUNTIME, "hypr-approve")
REQ, ANS, STATUS = (os.path.join(DIR, d) for d in ("req", "ans", "status"))
LOG = os.path.expanduser("~/.local/state/hypr-ai/approve-auto.log")
TERMINAL_ONLY = ("AskUserQuestion", "ExitPlanMode")   # questions and plans are never ours to answer
WAIT = 12 * 3600        # the settings.json timeout is a bit longer
SHELL_GRACE = 20        # a restart of the shell (hypr-apply) keeps pending requests
LIMIT, TAIL = 30000, 8000


def private_dirs():
    if not RUNTIME:
        raise RuntimeError("no XDG_RUNTIME_DIR")
    for d in (DIR, REQ, ANS, STATUS):
        os.makedirs(d, mode=0o700, exist_ok=True)
        s = os.lstat(d)
        if not stat.S_ISDIR(s.st_mode) or s.st_uid != os.getuid() or s.st_mode & 0o022:
            raise RuntimeError("unsafe directory " + d)


def write(path, obj):
    tmp = f"{path}.{os.getpid()}.tmp"
    with os.fdopen(os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as f:
        json.dump(obj, f)
    os.replace(tmp, path)


def read(path):
    try:
        with open(path) as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


def remove(path):
    try:
        os.remove(path)
        return True
    except OSError:
        return False


def files(d):
    try:
        return sorted(os.path.join(d, n) for n in os.listdir(d) if n.endswith(".json"))
    except OSError:
        return []


def proc(pid):
    """(comm, ppid, start time) of a live process, else None."""
    try:
        with open(f"/proc/{pid}/stat") as f:
            s = f.read()
        head, rest = s.rsplit(")", 1)
        r = rest.split()
        return None if r[0] == "Z" else (head.split("(", 1)[1], int(r[1]), int(r[19]))
    except (OSError, IndexError, ValueError):
        return None


def shell():
    """The shell's state, or None when it is not running (or hung)."""
    s = read(os.path.join(DIR, "shell.json"))
    try:
        if proc(s["pid"]) and time.time() - s["beat"] < 6:
            return s
    except (TypeError, KeyError):
        pass
    return None


def poke():
    try:
        subprocess.Popen(["qs", "-p", HERE, "ipc", "call", "approve", "refresh"],
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                         start_new_session=True)
    except OSError:
        pass


def visible(text):
    """Control, bidi and zero-width characters spelled out, so nothing can hide or reorder a command."""
    return "".join(c if c in "\n\t" or unicodedata.category(c) not in ("Cc", "Cf", "Zl", "Zp", "Cs")
                   else f"\\u{ord(c):04x}" for c in text)


def clip(text):
    if len(text) <= LIMIT:
        return text, False
    cut = len(text) - LIMIT
    return (text[:LIMIT - TAIL] + f"\n\n[... {cut} CHARACTERS NOT SHOWN HERE, read them in the terminal ...]\n\n"
            + text[-TAIL:]), True


def describe(tool, inp):
    """(everything needed to decide, one line for lists, note, warnings)"""
    warn = []
    note = ""
    if tool == "Bash" or (tool == "Monitor" and "command" in inp):
        full = line = str(inp.get("command", ""))
        note = str(inp.get("description", ""))
        if inp.get("dangerouslyDisableSandbox"):
            warn.append("outside the sandbox")
        if inp.get("run_in_background"):
            warn.append("in the background")
    elif tool == "Write":
        line = str(inp.get("file_path", ""))
        full = line + "\n\n" + str(inp.get("content", ""))
    elif tool in ("Edit", "MultiEdit"):
        line = str(inp.get("file_path", ""))
        full = line
        for e in inp.get("edits") or [inp]:
            old, new = str(e.get("old_string", "")), str(e.get("new_string", ""))
            full += "\n\n" + "".join(f"- {x}\n" for x in old.split("\n")) + "".join(f"+ {x}\n" for x in new.split("\n"))
            if e.get("replace_all"):
                warn.append("every occurrence")
    else:
        line = next((str(inp[k]) for k in ("file_path", "notebook_path", "url", "path", "pattern", "query")
                     if inp.get(k)), json.dumps(inp, ensure_ascii=False))
        full = "\n".join(f"{k}: {v if isinstance(v, str) else json.dumps(v, ensure_ascii=False, indent=2)}"
                         for k, v in inp.items())
    full, cut = clip(visible(full))
    if cut:
        warn.append("too long to show completely")
    return full, visible(" ".join(line.split()))[:400], visible(note)[:300], warn


def ancestors():
    pid, out = os.getppid(), []
    while pid > 1 and len(out) < 12:
        p = proc(pid)
        if not p:
            break
        out.append((pid, p))
        pid = p[1]
    return out


def window(pids):
    """Title and workspace of the terminal the session runs in."""
    try:
        clients = json.loads(subprocess.run(["hyprctl", "clients", "-j"], capture_output=True, timeout=1).stdout)
        for pid in pids:
            m = [c for c in clients if c.get("pid") == pid]
            if len(m) == 1:
                title = m[0].get("title", "").lstrip("✳✻✶✢·*◐◑◒◓⠂⠐ ")
                return visible(title)[:80], str(m[0].get("workspace", {}).get("name", ""))
            if m:
                break
    except (OSError, ValueError, subprocess.SubprocessError):
        pass
    return "", ""


def entry(data):
    tool = str(data.get("tool_name", "?"))
    inp = data.get("tool_input") or {}
    full, line, note, warn = describe(tool, inp)
    cwd = str(data.get("cwd", ""))
    return {"session": str(data.get("session_id", "")), "agent": data.get("agent_id") or "",
            "agentType": data.get("agent_type") or "", "cwd": cwd, "project": os.path.basename(cwd.rstrip("/")) or cwd,
            "tool": tool, "detail": full, "line": line, "note": note, "warn": warn}


def status_path(session):
    return os.path.join(STATUS, "".join(c for c in session if c.isalnum() or c in "-_")[:80] + ".json")


def set_status(e, state):
    old = read(status_path(e["session"])) or {}
    title = e.get("title") or old.get("title", "")
    if not title:
        title = window([p for p, _ in ancestors()])[0]
    write(status_path(e["session"]), {"session": e["session"], "project": e["project"], "title": title,
                                      "tool": e["tool"], "line": e["line"], "detail": e.get("detail", e["line"]),
                                      "state": state, "time": time.time()})


def log_auto(data):
    os.makedirs(os.path.dirname(LOG), exist_ok=True)
    fd = os.open(LOG, os.O_WRONLY | os.O_APPEND | os.O_CREAT, 0o600)
    try:
        row = [time.strftime("%Y-%m-%d %H:%M:%S"), str(data.get("session_id", "")), str(data.get("cwd", "")),
               str(data.get("tool_name", "")), json.dumps(data.get("tool_input"))]
        os.write(fd, ("\t".join(row) + "\n").encode("utf-8", "backslashreplace"))
    finally:
        os.close(fd)


def decide(behavior):
    d = {"behavior": behavior}
    if behavior == "deny":
        d["message"] = "The user denied this from the desktop."
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PermissionRequest", "decision": d}}), flush=True)


def approve_auto(data, e):
    log_auto(data)            # no log, no approval
    decide("allow")
    set_status(e, "running")


def started(claude, since, command):
    """True once claude runs this command: it was approved in the terminal."""
    quoted = "'" + command.replace("'", "'\"'\"'") + "'"
    try:
        pids = [int(n) for n in os.listdir("/proc") if n.isdigit()]
    except OSError:
        return False
    for pid in pids:
        p = proc(pid)
        if not p or p[1] != claude or p[2] <= since:
            continue
        try:
            with open(f"/proc/{pid}/cmdline", "rb") as f:
                argv = f.read().decode("utf-8", "replace")
        except OSError:
            continue
        if "shell-snapshots" in argv and quoted in argv:
            return True
    return False


def request():
    data = json.load(sys.stdin)
    if data.get("tool_name") in TERMINAL_ONLY:
        return
    private_dirs()
    s = shell()
    if not s:
        return
    e = entry(data)
    if s.get("auto"):
        approve_auto(data, e)
        return

    chain = ancestors()
    parent = os.getppid()
    claude = next(((pid, p) for pid, p in chain if p[0] not in ("sh", "bash", "zsh", "dash")), None)
    me = proc(os.getpid())
    rid = f"{time.time_ns()}-{os.getpid()}"
    req, ans = os.path.join(REQ, rid + ".json"), os.path.join(ANS, rid)
    e["title"], e["workspace"] = window([p for p, _ in chain])
    e.update(id=rid, pid=os.getpid(), start=me[2], time=time.time(), input=data.get("tool_input") or {})

    def stop(*_):
        sys.exit(0)
    for sig in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):   # rejected or interrupted in the terminal
        signal.signal(sig, stop)
    try:
        write(req, e)
        poke()
        end, seen, tick = time.time() + WAIT, time.time(), 0
        while time.time() < end:
            time.sleep(0.1)
            tick += 1
            if not os.path.exists(req):                          # cleared by a later event of the session
                return
            a = read(ans)
            if a in ("allow", "deny"):
                if shell():
                    decide(a)
                return
            if tick % 5:
                continue
            if os.getppid() != parent or (claude and not proc(claude[0])):
                return
            s = shell()
            if s:
                seen = time.time()
                if s.get("auto"):
                    approve_auto(data, e)
                    return
            elif time.time() - seen > SHELL_GRACE:
                return
            if e["tool"] == "Bash" and claude and started(claude[0], me[2], str(e["input"].get("command", ""))):
                return
    finally:
        remove(ans)
        if remove(req):
            poke()


def event():
    data = json.load(sys.stdin)
    private_dirs()
    name = data.get("hook_event_name")
    session = str(data.get("session_id", ""))
    agent = data.get("agent_id") or ""
    auto = os.path.exists(os.path.join(DIR, "auto")) and (shell() or {}).get("auto")
    cleared = False
    for path in files(REQ):
        r = read(path)
        if not r or r.get("session") != session:
            continue
        if name == "SessionEnd" or (name == "Stop" and r.get("agent") == agent):
            cleared |= remove(path)
        elif (name in ("PostToolUse", "PostToolUseFailure", "PermissionDenied") and r.get("agent") == agent
              and r.get("tool") == data.get("tool_name") and r.get("input") == (data.get("tool_input") or {})):
            cleared |= remove(path)
            break
    if cleared:
        poke()
    if name == "SessionEnd":
        remove(status_path(session))
    if not auto:
        return
    if name == "PreToolUse":
        set_status(entry(data), "asking in the terminal" if data.get("tool_name") in TERMINAL_ONLY else "running")
    elif name in ("PostToolUse", "PostToolUseFailure", "PermissionDenied", "Stop"):
        s = read(status_path(session))
        if s:
            s["state"] = "idle" if name == "Stop" else "failed" if name == "PostToolUseFailure" else \
                         "denied" if name == "PermissionDenied" else "done"
            s["time"] = time.time()
            write(status_path(session), s)


def listing():
    private_dirs()
    requests = []
    for path in files(REQ):
        r = read(path)
        p = r and proc(r.get("pid"))
        if p and p[2] == r.get("start"):
            r.pop("input", None)
            requests.append(r)
        else:
            remove(path)          # its hook is gone, nobody is waiting for the answer
    status = sorted(filter(None, map(read, files(STATUS))), key=lambda s: -s.get("time", 0))
    print(json.dumps({"requests": requests, "status": status}))


def main(args):
    cmd = args[0] if args else ""
    if cmd == "request":
        request()
    elif cmd == "event":
        event()
    elif cmd == "list":
        listing()
    elif cmd == "answer" and len(args) == 3 and args[2] in ("allow", "deny"):
        private_dirs()
        rid = os.path.basename(args[1])
        if os.path.exists(os.path.join(REQ, rid + ".json")):
            write(os.path.join(ANS, rid), args[2])
    elif cmd == "init" or (cmd == "auto" and len(args) == 2):
        private_dirs()
        for path in files(STATUS):
            remove(path)
        flag = os.path.join(DIR, "auto")
        if args[-1] == "on":
            write(flag, True)
        else:
            remove(flag)


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except Exception as err:          # no decision: the terminal prompt is used
        print(f"approve-hook: {err}", file=sys.stderr)
    sys.exit(0)
