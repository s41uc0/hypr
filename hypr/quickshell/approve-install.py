#!/usr/bin/env python3
# Adds approve-hook.py to the Claude Code hooks in ~/.claude/settings.json, keeping what is there.
# Safe to run again. --enable-hooks also removes "disableAllHooks" (that turns on every hook in the file).
# --remove takes our hooks out again. A path argument edits that file instead.
import json, os, shutil, sys

args = sys.argv[1:]
path = next((a for a in args if not a.startswith("--")), os.path.expanduser("~/.claude/settings.json"))
path = os.path.realpath(path)
hook = '"$HOME/.config/hypr/quickshell/approve-hook.py"'
# a missing file must never look like a hook that blocks (python exits 2 for that), hence the test and exit 0
request = f'f={hook}; [ -r "$f" ] && python3 -I "$f" request; exit 0'
# costs one shell, no python, unless a request is waiting or auto-approve is on
event = (f'd="${{XDG_RUNTIME_DIR:-/nonexistent}}/hypr-approve"; set -- "$d"/req/*.json; f={hook}; '
         '{ [ -e "$1" ] || [ -e "$d/auto" ]; } && [ -r "$f" ] && python3 -I "$f" event; exit 0')
wanted = {"PermissionRequest": (request, 43260)}
for name in ("PreToolUse", "PostToolUse", "PostToolUseFailure", "PermissionDenied", "Stop", "SessionEnd"):
    wanted[name] = (event, 5)

try:
    with open(path) as f:
        text = f.read()
except FileNotFoundError:
    text = ""
settings = json.loads(text) if text.strip() else {}   # a broken file stops here, untouched
before = json.dumps(settings, sort_keys=True)

hooks = settings.setdefault("hooks", {})
for name in list(hooks):
    groups = []
    for g in hooks[name]:
        keep = [h for h in g.get("hooks", []) if "approve-hook.py" not in h.get("command", "")]
        if keep or not g.get("hooks"):
            groups.append({**g, "hooks": keep} if "hooks" in g else g)
    hooks[name] = groups
    if not groups:
        del hooks[name]
if "--remove" not in args:
    for name, (command, timeout) in wanted.items():
        hooks.setdefault(name, []).append({"hooks": [{"type": "command", "command": command, "timeout": timeout}]})
if not hooks:
    del settings["hooks"]
if "--enable-hooks" in args:
    settings.pop("disableAllHooks", None)

if json.dumps(settings, sort_keys=True) == before:
    print(f"{path}: already up to date")
else:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    if text:
        shutil.copy2(path, path + ".bak")
    with open(path + ".tmp", "w") as f:
        json.dump(settings, f, indent=2, ensure_ascii=False)
        f.write("\n")
    if text:
        shutil.copymode(path, path + ".tmp")
    os.replace(path + ".tmp", path)
    print(f"{path}: written" + (f" (previous version in {path}.bak)" if text else ""))

if settings.get("disableAllHooks"):
    print('WARNING: "disableAllHooks" is true in this file, so NO hook runs, this one included.\n'
          "Run again with --enable-hooks to remove it (your other hooks in the file come back too).")
others = [h.get("command", "") for g in settings.get("hooks", {}).get("PermissionRequest", [])
          for h in g.get("hooks", []) if "approve-hook.py" not in h.get("command", "")]
if others and "--remove" not in args:
    print("Note: these PermissionRequest hooks also run: " + ", ".join(others))
print("Running Claude sessions may need a restart to pick this up.")
