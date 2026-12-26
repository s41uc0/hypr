#!/usr/bin/env python3
"""What song is this? Records a few seconds, asks Shazam (SongRec), prints one line of JSON.

    song.py speakers|mic|sink:NODE|URL    (speakers: what the computer is playing; sink: one channel only)
    song.py channels                      the NODE names
    song.py watch SOURCE                  say when the song may have changed (local only)

Listens to nothing but the source it is given; silence is not sent anywhere.

{"found": true, "artist", "title", "number" (Top 2000 position, "" when not on the list),
 "position" (seconds into the song now), "duration" (0 when unknown), "left", "cover" (image URL, "" when there is none)}
"""
import array, datetime, io, json, math, os, re, signal, subprocess, sys, tempfile, unicodedata, urllib.request, zipfile
import xml.etree.ElementTree as ET

SECONDS = 12
CACHE = os.path.expanduser("~/.cache/hypr-song")
DATA = os.path.expanduser("~/.local/share/hypr-song")
LIST_URL = "https://cms-assets.nporadio.nl/npoRadio2/NPORADIO2TOP2000-%d.xlsx"


def get(url):
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(req, timeout=20) as r:
        return r.read()


def songrec():
    link = CACHE + "/songrec"
    if not os.path.exists(link + "/bin/songrec"):
        os.makedirs(CACHE, exist_ok=True)
        subprocess.run(["nix", "build", "nixpkgs#songrec", "--out-link", link], check=True, stdout=sys.stderr)
    return link + "/bin/songrec"


def channels():
    """The outputs that can be listened to, as [[node name, label]]: speakers, headphones, mixer channels."""
    dump = json.loads(subprocess.run(["pw-dump"], check=True, capture_output=True, timeout=10).stdout)
    props = (o.get("info", {}).get("props", {}) for o in dump if o.get("type") == "PipeWire:Interface:Node")
    return [[p["node.name"], p.get("node.description") or p["node.name"]] for p in props
            if p.get("media.class") == "Audio/Sink" and p["node.name"] not in ("hypr_discard", "hypr_cast")]


def recorder(source):
    """pw-record for this computer's sound, one channel of it, or the microphone."""
    cmd = ["setpriv", "--pdeathsig", "KILL", "pw-record", "--rate", "16000", "--channels", "1"]
    if source.startswith("sink:"):
        # that channel or nothing: without these PipeWire would fall back to another device, or move along later
        if source[5:] not in [c[0] for c in channels()]:
            raise RuntimeError("that channel is not there")
        cmd += ["--target", source[5:], "-P", "{ stream.capture.sink=true node.dont-fallback=true node.dont-reconnect=true }"]
    elif source == "speakers":
        cmd += ["-P", "{ stream.capture.sink=true }"]
    elif source != "mic":
        raise RuntimeError("unknown source")
    return cmd


def record(source, wav):
    if "://" in source:
        subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-y", "-rw_timeout", "15000000", "-i", source,
                        "-t", str(SECONDS), "-ac", "1", "-ar", "16000", wav], check=True, timeout=40)
        return
    cmd = recorder(source)
    p = subprocess.Popen(cmd + [wav])
    try:
        p.wait(SECONDS)
    except subprocess.TimeoutExpired:
        p.send_signal(signal.SIGINT)    # lets it finish the wav header
        p.wait(5)
    finally:
        p.kill()


def silent(wav):
    with open(wav, "rb") as f:
        data = f.read()[44:]
    samples = array.array("h", data[:len(data) // 2 * 2])
    return not samples or max(map(abs, samples)) < 100


def watch(source):
    """Prints "change" when a different song is plausible (sound after a gap, or a jump in loudness or tone)
    and "silent" when it stops. Only looks at the samples here: nothing is stored or sent."""
    p = subprocess.Popen(recorder(source) + ["--raw", "-"], stdout=subprocess.PIPE)
    half = 16000    # bytes in half a second
    quiet, history, due, blocks, last = 99, [], None, 0, -999
    while True:
        data = p.stdout.read(half)
        if len(data) < half:
            raise RuntimeError("recording stopped")
        x = array.array("h", data)
        blocks += 1
        if max(map(abs, x)) < 100:
            quiet += 1
            if quiet == 16:    # 8s
                print("silent", flush=True)
                history, due = [], None
            continue
        if quiet >= 3:    # sound again after 1.5s or more
            history, due = [], blocks + 6
        quiet = 0
        loud = math.log(sum(v * v for v in x) / len(x) + 1) / 2
        tone = sum((a < 0) != (b < 0) for a, b in zip(x, x[1:])) / len(x)
        history = (history + [(loud, tone)])[-52:]
        # the last 6s against the 20s before; at most one such jump every 30s
        if len(history) == 52 and due is None and blocks - last > 60:
            old, new = history[:40], history[40:]
            mean = lambda h, i: sum(v[i] for v in h) / len(h)
            if abs(mean(new, 0) - mean(old, 0)) > 0.6 or abs(mean(new, 1) - mean(old, 1)) > 0.4 * mean(old, 1) + 0.01:
                due, history = blocks, []
        if due is not None and blocks >= due:    # a moment later, so the sample is of the new song
            print("change", flush=True)
            due, last = None, blocks


def top2000():
    """The official list as [[position, title, artist]], downloaded once per edition and kept."""
    today = datetime.date.today()
    year = today.year if today.month > 6 else today.year - 1
    path = "%s/top2000-%d.json" % (DATA, year)
    if os.path.exists(path):
        with open(path) as f:
            return json.load(f)
    z = zipfile.ZipFile(io.BytesIO(get(LIST_URL % year)))
    ns = {"m": "http://schemas.openxmlformats.org/spreadsheetml/2006/main"}
    strings = ["".join(t.text or "" for t in si.iterfind(".//m:t", ns))
               for si in ET.fromstring(z.read("xl/sharedStrings.xml")).iterfind("m:si", ns)]
    rows = []
    for row in ET.fromstring(z.read("xl/worksheets/sheet1.xml")).iterfind(".//m:row", ns):
        cells = {}
        for c in row.iterfind("m:c", ns):
            v = c.findtext("m:v", None, ns)
            if v is not None:
                cells[re.sub(r"\d", "", c.get("r"))] = strings[int(v)] if c.get("t") == "s" else v
        if cells.get("A", "").isdigit():
            rows.append([int(cells["A"]), cells.get("B", ""), cells.get("C", "")])
    os.makedirs(DATA, exist_ok=True)
    with open(path + ".tmp", "w") as f:
        json.dump(rows, f, ensure_ascii=False)
    os.replace(path + ".tmp", path)
    return rows


def words(s):
    """Comparable form: no accents, punctuation, "(Live)", "- Remastered", "feat. ..." or "the"."""
    s = unicodedata.normalize("NFKD", s).encode("ascii", "ignore").decode().lower()
    s = re.sub(r"\(.*?\)|\[.*?\]| - .*| (feat|ft)\b.*", " ", s)
    s = s.replace("'", "").replace("&", " and ")
    return [w for w in re.findall(r"[a-z0-9]+", s) if w not in ("the", "and")]


def lookup(artist, title):
    t, a = "".join(words(title)), set(words(artist))
    for row in top2000():
        if "".join(words(row[1])) == t and a & set(words(row[2])):
            return row
    return None


def recognise(source):
    with tempfile.TemporaryDirectory(dir=os.environ.get("XDG_RUNTIME_DIR")) as tmp:
        wav = tmp + "/a.wav"
        record(source, wav)
        if silent(wav):
            return {"found": False, "silent": True}
        out = subprocess.run([songrec(), "audio-file-to-recognized-song", wav],
                             check=True, capture_output=True, timeout=30).stdout
    j = json.loads(out)
    if not j.get("matches"):
        return {"found": False}
    track = j["track"]
    res = {"found": True, "artist": track["subtitle"], "title": track["title"], "number": "",
           "cover": track.get("images", {}).get("coverart", "")}
    try:
        row = lookup(res["artist"], res["title"])
        if row:
            res.update(number=str(row[0]), title=row[1], artist=row[2])
    except Exception as e:
        print("list: %s" % e, file=sys.stderr)
    duration = 0
    try:    # Shazam gives no length; Apple's catalogue does, by the id Shazam hands out
        apple = next(a["id"] for a in track["hub"]["actions"] if a.get("id"))
        duration = json.loads(get("https://itunes.apple.com/lookup?country=nl&id=" + apple))["results"][0]["trackTimeMillis"] / 1000
    except Exception as e:
        print("duration: %s" % e, file=sys.stderr)
    # the offset is where the sample starts in the song
    position = j["matches"][0]["offset"] + SECONDS
    res.update(position=round(position), duration=round(duration),
               left=round(max(0, duration - position)) if duration else 0)
    return res


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))    # stopped half way: still delete the recording
    if sys.argv[1] == "watch":
        watch(sys.argv[2])
    try:
        result = channels() if sys.argv[1] == "channels" else recognise(sys.argv[1])
    except Exception as e:
        result = {"found": False, "error": str(e)}
    print(json.dumps(result, ensure_ascii=False))
