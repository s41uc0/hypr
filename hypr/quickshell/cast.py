#!/usr/bin/env python3
"""Casting for the Quickshell cast panel.

  cast.py scan                                  json list of devices on the network (Chromecast, AirPlay, DLNA)
  cast.py start KIND NAME ADDR PORT MODE [ARG]  cast and stay until SIGTERM (then stop the device)
      KIND  chromecast | airplay | dlna (ARG of dlna: the AVTransport control url)
      MODE  audio:SOURCE   the default output, or a node name (a mixer output: hypr_out_<id>)
            screen:OUTPUT  a screen, with the sound of the default output
            monitor:WxH    a new virtual screen (headless), removed again at the end
"""
import asyncio, json, os, re, signal, socket, subprocess, sys, threading, time, urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from xml.etree import ElementTree as ET


def scan():
    devs = {}
    out = "".join(subprocess.run(["avahi-browse", "-rtp", t], capture_output=True, text=True, timeout=15).stdout
                  for t in ("_googlecast._tcp", "_airplay._tcp", "_raop._tcp"))
    for line in out.splitlines():
        f = line.split(";")
        if len(f) < 10 or f[0] != "=" or f[2] != "IPv4":
            continue
        name, typ, addr, port, txt = re.sub(r"\\(\d{3})", lambda m: chr(int(m.group(1))), f[3]), f[4], f[7], int(f[8]), f[9]
        kv = dict(re.findall(r'"([^"=]+)=([^"]*)"', txt))
        if typ == "_googlecast._tcp":
            devs[(addr, "chromecast")] = dict(kind="chromecast", name=kv.get("fn", name), addr=addr, port=port, video=True)
        elif typ == "_airplay._tcp":
            devs[(addr, "airplay")] = dict(kind="airplay", name=name, addr=addr, port=port, video=True, paired=addr in creds())
        else:  # _raop: "AABBCC@Name"
            devs.setdefault((addr, "airplay"), dict(kind="airplay", name=name.split("@", 1)[-1], addr=addr, port=port, video=False, paired=addr in creds()))
    # DLNA / UPnP media renderers
    msg = ("M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 2\r\n"
           "ST: urn:schemas-upnp-org:service:AVTransport:1\r\n\r\n").encode()
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(0.5)
    s.sendto(msg, ("239.255.255.250", 1900))
    seen, end = set(), time.time() + 2.5
    while time.time() < end:
        try:
            data, _ = s.recvfrom(4096)
        except socket.timeout:
            continue
        m = re.search(r"(?im)^location:\s*(\S+)", data.decode(errors="ignore"))
        if not m or m.group(1) in seen:
            continue
        seen.add(m.group(1))
        try:
            loc = m.group(1)
            root = ET.fromstring(urllib.request.urlopen(loc, timeout=3).read())
            ns = {"d": "urn:schemas-upnp-org:device-1-0"}
            base = re.match(r"https?://[^/]+", loc).group(0)
            for dev in root.iter("{urn:schemas-upnp-org:device-1-0}device"):
                for sv in dev.iter("{urn:schemas-upnp-org:device-1-0}service"):
                    if "AVTransport" in (sv.findtext("d:serviceType", "", ns) or ""):
                        ctl = sv.findtext("d:controlURL", "", ns)
                        ctl = ctl if ctl.startswith("http") else base + (ctl if ctl.startswith("/") else "/" + ctl)
                        host = re.match(r"https?://([^:/]+)", loc).group(1)
                        devs[(host, "dlna")] = dict(kind="dlna", name=dev.findtext("d:friendlyName", "", ns), addr=host, port=0, video=True, control=ctl)
        except Exception:
            pass
    print(json.dumps(sorted(devs.values(), key=lambda d: (d["name"].lower(), d["kind"]))))


CREDS = os.path.join(os.environ.get("XDG_STATE_HOME", os.path.expanduser("~/.local/state")), "hypr-ai", "airplay.json")


def creds():
    try: return json.load(open(CREDS))
    except Exception: return {}


def pair(addr):
    """AirPlay pairing: the device shows a PIN, read from stdin; the credentials are kept per address"""
    import pyatv
    from pyatv.const import Protocol
    async def go():
        loop = asyncio.get_running_loop()
        conf = (await pyatv.scan(loop, hosts=[addr], timeout=6))[0]
        got = {}
        for proto in (Protocol.AirPlay, Protocol.RAOP):
            if conf.get_service(proto) is None: continue
            h = await pyatv.pair(conf, proto, loop)
            await h.begin()
            print("pin", flush=True)
            if h.device_provides_pin:
                h.pin(int(sys.stdin.readline().strip()))
            else:
                h.pin(1234); print("pin 1234", flush=True)
            await h.finish()
            if h.has_paired: got[proto.name] = h.service.credentials
            await h.close()
        if not got:
            print("error: pairing failed", flush=True); return
        c = creds(); c[addr] = got
        os.makedirs(os.path.dirname(CREDS), exist_ok=True)
        with open(CREDS, "w") as f: os.fchmod(f.fileno(), 0o600); json.dump(c, f)
        print("paired", flush=True)
    asyncio.run(go())


def local_ip(to):
    # an address of ours on the device's own network first (a VPN such as tailscale can route the device's address elsewhere)
    import ipaddress
    for line in subprocess.run(["ip", "-4", "-o", "addr"], capture_output=True, text=True).stdout.splitlines():
        try:
            net = ipaddress.ip_interface(line.split()[3])
            if ipaddress.ip_address(to) in net.network and net.network.prefixlen < 32:
                local_ip.dev = line.split()[1]; return str(net.ip)
        except Exception: pass
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.connect((to, 9))
    return s.getsockname()[0]


def hypr(*a):
    return subprocess.run(["hyprctl", *a], capture_output=True, text=True).stdout


class Spectro:
    """The bar's spectrogram (scripts/hypr-spectro.c) as rows of W loudness bytes: three FFTs (16384 / 4096 / 2048 points)
    blended at 215 Hz and 2150 Hz, log frequency from 30 Hz to 16 kHz, a tilt of 4.5 dB per octave, a reference level that
    follows the peak, a row every 512 samples."""
    RATE, HOP, FMIN, FMAX = 48000, 512, 30.0, 16000.0
    RANGE_DB, REF_FLOOR, REF_DECAY, TILT, BLEND = 58.0, -50.0, 10.0, 4.5, 0.45
    BANDS = [(16384, 2), (4096, 1), (2048, 1)]          # (points, every n-th hop)
    LIMITS = [(30, 330), (130, 3200), (1350, 16600)]    # Hz covered by each
    BOUNDARY = (215.0, 2150.0)

    def __init__(self, W=1920):
        import numpy as np
        self.np = np
        W = self.W = int(W); R = self.RATE
        self.win = [(0.5 - 0.5 * np.cos(2 * np.pi * np.arange(n) / n)).astype(np.float32) for n, _ in self.BANDS]
        self.bmin, self.bmax = [], []
        for (n, _), (flo, fhi) in zip(self.BANDS, self.LIMITS):
            bw = R / n
            self.bmin.append(max(1, int(np.floor(flo / bw)) - 3)); self.bmax.append(min(n // 2 - 2, int(np.ceil(fhi / bw)) + 3))
        ratio = self.FMAX / self.FMIN; x = np.arange(W)
        f = self.FMIN * ratio ** (x / (W - 1))
        flo = self.FMIN * ratio ** ((x - 0.5) / (W - 1)); fhi = self.FMIN * ratio ** ((x + 0.5) / (W - 1))
        b = np.where(f < self.BOUNDARY[0], 0, np.where(f < self.BOUNDARY[1], 1, 2)); b2 = b.copy(); w = np.zeros(W)
        for i in range(2):
            d = np.abs(np.log2(f / self.BOUNDARY[i])); m = d < self.BLEND; t = d / self.BLEND
            b2 = np.where(m, np.where(f < self.BOUNDARY[i], i + 1, i), b2)
            w = np.where(m, 0.5 * (1 - t * t * (3 - 2 * t)), w)
        self.b, self.b2, self.w = b, b2, w
        tilt = self.TILT * np.log2(f / 1000.0); self.tilt = np.where(f < 1000, tilt * 0.5, tilt)
        # per band: for every column how to read that band's dB (narrow: cubic interpolation, wide: the loudest bin)
        self.maps = []
        for k, (n, _) in enumerate(self.BANDS):
            lo = flo * n / R; hi = fhi * n / R; off = self.bmin[k]; size = self.bmax[k] - self.bmin[k] + 1
            narrow = (hi - lo) < 1.0; m = 0.5 * (lo + hi); i = np.floor(m).astype(int); t = m - i
            cl = lambda a: np.clip(a - off, 0, size - 1)
            lo_i = np.ceil(lo).astype(int); hi_i = np.floor(hi).astype(int)
            width = int(max(1, (hi_i - lo_i).max() + 1))
            idx = np.minimum(lo_i[:, None] + np.arange(width)[None, :], hi_i[:, None]); idx = np.clip(np.maximum(idx, lo_i[:, None]) - off, 0, size - 1)
            self.maps.append((narrow, cl(i - 1), cl(i), cl(i + 1), cl(i + 2), t, idx))
        self.curve = ((np.arange(1024) / 1023.0) ** 1.25 * 255.0 + 0.5).astype(np.uint8)
        self.buf = np.zeros(16384, np.float32); self.db = [None, None, None]; self.hop = 0; self.ref = self.REF_FLOOR

    def push(self, samples):
        np = self.np
        self.buf = np.concatenate((self.buf[self.HOP:], samples.astype(np.float32)))
        for k, (n, every) in enumerate(self.BANDS):
            if self.hop % every and self.db[k] is not None: continue
            spec = np.abs(np.fft.rfft(self.buf[-n:] * self.win[k]))[self.bmin[k]:self.bmax[k] + 1]
            self.db[k] = 20.0 * np.log10(spec * (4.0 / (np.sqrt(n) * 45.2548)) + 1e-9)
        self.hop += 1
        vals = []
        for k in range(3):
            narrow, im1, i0, i1, i2, t, idx = self.maps[k]; d = self.db[k]
            p_1, p0, p1, p2 = d[im1], d[i0], d[i1], d[i2]
            cubic = p0 + 0.5 * t * (p1 - p_1 + t * (2 * p_1 - 5 * p0 + 4 * p1 - p2 + t * (3 * (p0 - p1) + p2 - p_1)))
            vals.append(np.where(narrow, cubic, d[idx].max(axis=1)))
        vals = np.stack(vals); cols = np.arange(self.W)
        v = vals[self.b, cols]; blend = self.w > 0
        v = np.where(blend, (1 - self.w) * v + self.w * vals[self.b2, cols], v) + self.tilt
        self.ref = max(self.REF_FLOOR, self.ref - self.REF_DECAY * self.HOP / self.RATE, float(v.max()))
        t = np.clip((v - (self.ref - self.RANGE_DB)) / self.RANGE_DB, 0, 1)
        return self.curve[(t * 1023).astype(int)]


PDS = ["setpriv", "--pdeathsig", "TERM"]   # the encoders end with us, also when we are killed


class Pipeline:
    """what runs for one connected player; killed when it disconnects"""
    def __init__(self, mode, hls=None, fmp4=False, wav=False):
        self.kind, _, self.arg = mode.partition(":")
        self.hls = hls
        self.fmp4 = fmp4   # one fragmented mp4 on stdout, for our own player page
        self.wav = wav     # audio as pcm in a wav: the player page plays it itself, as soon as the first data is there
        self.procs = []

    def audio_cmd(self, source, latency=None):
        cmd = ["pw-record", "-P", "stream.capture.sink=true"] + (["--target", source] if source else []) + \
              (["--latency", latency] if latency else []) + ["--raw", "--format", "s16", "--rate", "48000", "--channels", "2", "-"]
        return cmd

    def start(self):
        dn = None if os.environ.get("CAST_DEBUG") else subprocess.DEVNULL
        if self.kind == "audio":
            rec = subprocess.Popen(PDS + self.audio_cmd(self.arg, "20ms" if self.fmp4 or self.wav else None), stdout=subprocess.PIPE, stderr=dn)
            if self.fmp4:   # our own receiver page: a live fragmented mp4
                out = ["-c:a", "aac", "-b:a", "160k", "-flush_packets", "1", "-f", "mp4",
                       "-movflags", "frag_keyframe+empty_moov+default_base_moof", "-frag_duration", "100000", "pipe:1"]
            elif self.hls:   # Chromecast: HLS, a live mp3 stream makes it buffer for ten seconds
                out = ["-c:a", "aac", "-b:a", "192k", "-f", "hls", "-hls_time", "1", "-hls_list_size", "6", "-hls_delete_threshold", "6",
                       "-hls_flags", "delete_segments+independent_segments+omit_endlist",
                       "-hls_segment_filename", os.path.join(self.hls, "s%d.ts"), os.path.join(self.hls, "live.m3u8")]
            else:
                out = (["-c:a", "pcm_s16le", "-flush_packets", "1", "-f", "wav", "pipe:1"] if self.wav else
                       ["-c:a", "libmp3lame", "-b:a", "192k", "-flush_packets", "1", "-write_xing", "0", "-f", "mp3", "pipe:1"])
            enc = subprocess.Popen(PDS + ["ffmpeg", "-loglevel", "error", "-f", "s16le", "-ar", "48000", "-ac", "2", "-i", "-"] + out,
                                   stdin=rec.stdout, stdout=subprocess.PIPE, stderr=dn)
            rec.stdout.close(); self.procs = [rec, enc]
        else:
            # a window: its own sound, and either the screen it is hidden on (out=NAME) or the window itself (id=N)
            sound = "hypr_cast_win" if self.kind == "window" else ""
            src, _, what = self.arg.partition("=") if self.kind == "window" else ("out", "", self.arg)
            # the GPU encodes when there is one (VAAPI), else x264 on the CPU. For our own player (fmp4) latency comes
            # before quality: 720p, no B-frames, one frame in flight, a fixed low bitrate, a keyframe every half second
            dev = "/dev/dri/renderD128"
            env = dict(os.environ, LIBVA_DRIVERS_PATH=os.environ.get("LIBVA_DRIVERS_PATH", "/run/opengl-driver/lib/dri"))
            w, h = (1280, 720) if self.fmp4 else (1920, 1080)
            if os.path.exists(dev) and not os.environ.get("CAST_CPU"):
                enc_args = ["-c", "h264_vaapi", "-d", dev, "-F", f"scale_vaapi=w={w}:h={h}:force_original_aspect_ratio=decrease:format=nv12"]
                if self.fmp4: enc_args += ["-p", "bf=0", "-p", "async_depth=1", "-p", "b=3500000", "-p", "maxrate=" + os.environ.get("CAST_MAXRATE", "10000000"), "-p", "rc_mode=" + os.environ.get("CAST_RC", "VBR")]
            else:
                enc_args = ["-c", "libx264", "-x", "yuv420p", "-F", f"scale=w={w}:h={h}:force_original_aspect_ratio=decrease:force_divisible_by=2,format=yuv420p",
                            "-p", "level=4.1", "-p", "preset=ultrafast", "-p", "tune=zerolatency"]
            # -D: a frame every time, also while the screen stands still (else the pieces stop coming and the TV keeps loading)
            cap = None
            if src == "out":
                vid = subprocess.Popen(PDS + ["wf-recorder", "-y", "-D", "-o", what, "-r", "30"] + enc_args + ["-p", "g=60" if self.fmp4 else "g=150", "-m", "mpegts", "-f", "/dev/stdout"],
                                       stdout=subprocess.PIPE, stderr=dn, env=env)
            else:
                cap = subprocess.Popen(PDS + [os.path.join(os.environ["HYPR_WINCAP"], "bin", "hypr-wincap"), what, str(w), str(h), "30"], stdout=subprocess.PIPE, stderr=None)
                if "h264_vaapi" in enc_args:
                    pre, enc_out = ["-vaapi_device", dev], ["-vf", "format=nv12,hwupload", "-c:v", "h264_vaapi"]
                    if self.fmp4: enc_out += ["-bf", "0", "-async_depth", "1", "-b:v", "3500000", "-maxrate", os.environ.get("CAST_MAXRATE", "10000000"), "-rc_mode", os.environ.get("CAST_RC", "VBR")]
                else:
                    pre, enc_out = [], ["-pix_fmt", "yuv420p", "-c:v", "libx264", "-level", "4.1", "-preset", "ultrafast", "-tune", "zerolatency"]
                vid = subprocess.Popen(PDS + ["ffmpeg", "-loglevel", "error"] + pre + ["-use_wallclock_as_timestamps", "1", "-f", "rawvideo", "-pix_fmt", "bgr0",
                                       "-s", f"{w}x{h}", "-framerate", "30", "-i", "-"] + enc_out + ["-g", "60" if self.fmp4 else "150", "-flush_packets", "1", "-f", "mpegts", "pipe:1"],
                                       stdin=cap.stdout, stdout=subprocess.PIPE, stderr=dn, env=env)
                cap.stdout.close()
            rec = subprocess.Popen(PDS + self.audio_cmd(sound, "20ms" if self.fmp4 else None), stdout=subprocess.PIPE, stderr=dn)
            ar, aw = os.pipe()
            low = ["-fflags", "+nobuffer", "-flags", "low_delay", "-probesize", "65536", "-analyzeduration", "0"] if self.fmp4 else []
            out = (["-af", "aresample=async=1", "-flush_packets", "1", "-f", "mp4", "-movflags", "frag_keyframe+empty_moov+default_base_moof",
                    "-frag_duration", "100000", "pipe:1"] if self.fmp4 else
                   ["-f", "hls", "-hls_time", "5", "-hls_list_size", "5", "-hls_delete_threshold", "5",
                    "-hls_flags", "delete_segments+independent_segments+omit_endlist",
                    "-hls_segment_filename", os.path.join(self.hls, "s%d.ts"), os.path.join(self.hls, "live.m3u8")])
            enc = subprocess.Popen(PDS + ["ffmpeg", "-loglevel", "error"] + low + ["-f", "mpegts", "-i", "pipe:0",
                                    "-f", "s16le", "-ar", "48000", "-ac", "2", "-i", f"pipe:{ar}", "-map", "0:v", "-map", "1:a",
                                    "-c:v", "copy", "-c:a", "aac", "-b:a", "128k"] + out,
                                   stdin=vid.stdout, stdout=subprocess.PIPE, stderr=dn, pass_fds=(ar,))
            os.close(ar); vid.stdout.close()
            # the sound goes through a pump that keeps whole 16-bit stereo frames: ffmpeg starts reading it late, and a
            # cut in the middle of a frame turns everything after it into white noise
            def pump():
                rest = b""
                try:
                    while True:
                        b = os.read(rec.stdout.fileno(), 16384)
                        if not b: break
                        b = rest + b
                        n = len(b) - len(b) % 4
                        rest = b[n:]
                        os.write(aw, b[:n])
                except Exception:
                    pass
                finally:
                    try: os.close(aw)
                    except Exception: pass
            threading.Thread(target=pump, daemon=True).start()
            self.procs = ([cap] if cap else []) + [vid, rec, enc]
        return self.procs[-1].stdout

    def stop(self):
        for p in self.procs:
            try: p.kill()
            except Exception: pass


HITS = []
SRC = {"mode": None, "gen": 0}   # the channel being cast, changed live by the shell ({"cmd": "source", "mode": ...}); gen counts the changes
NP = {}      # what is playing in the channel that is cast (MPRIS), sent by the shell on stdin: {title, artist, album, art, playing, pos, len}
ART = {}     # the cover of it: {url, data, type}
TV = {}      # "cast": the connected Chromecast, for its volume ({"cmd": "volume"} / {"cmd": "mute"} on stdin)
SYNC = {}   # when the capture of the newest mp3 stream began (epoch seconds): the page lines the spectrogram up with it

def video_codec(mode="screen"):
    """MSE codec string of what the encoder makes: the GPU (VAAPI) gives High@3.1 at 720p, x264 here Constrained Baseline@4.1"""
    gpu = os.path.exists("/dev/dri/renderD128") and not os.environ.get("CAST_CPU")
    return "mp4a.40.2" if mode.startswith("audio") else ("avc1.64001F" if gpu else "avc1.42C029") + ",mp4a.40.2"

# Our own receiver: a page shown by the Chromecast's DashCast app. It plays the live fragmented mp4 through Media Source
# Extensions and keeps itself close to the live edge, which the default media receiver (HLS) does not.
PLAYER = """<!doctype html><meta charset=utf-8><title>cast</title>
<style>
:root{--bg:#2e3440;--fg:#d8dee9;--hi:#eceff4;--blue:#81a1c1;--font:'JetBrains Mono','DejaVu Sans Mono','Droid Sans Mono',monospace}
html,body{margin:0;height:100%;background:var(--bg);overflow:hidden;font-family:var(--font);color:var(--fg)}
video{position:fixed;inset:0;width:100%;height:100%;object-fit:contain;background:#000}
.a video{display:none}
#c{position:fixed;inset:0;width:100%;height:100%;display:none}
#fd{position:fixed;inset:0;display:none;background:linear-gradient(to bottom,rgba(46,52,64,.08) 0%,rgba(46,52,64,.48) 25%,rgba(46,52,64,.77) 50%,rgba(46,52,64,.94) 75%,#2e3440 100%)}
#o{position:fixed;inset:0;z-index:1;background:var(--bg);transition:opacity .4s}
#o.hide{opacity:0;pointer-events:none}
.a #o{display:none}
#info{position:fixed;left:3vw;bottom:4.5vh;z-index:2;display:flex;align-items:flex-end;gap:2vw;text-shadow:0 0 .6vw rgba(0,0,0,.85);transition:opacity .4s}
#info.hide{opacity:0}
#art{display:none;height:17vh;width:17vh;object-fit:cover;border-radius:.4vw;box-shadow:0 0 2vw rgba(0,0,0,.6)}
#tx{display:flex;flex-direction:column;min-width:0}
#ch{font-size:1.15vw;color:var(--blue);letter-spacing:.14em;text-transform:uppercase;margin-bottom:.6vh}
#t{font-size:2.6vw;font-weight:700;color:var(--hi);line-height:1.2;max-width:72vw;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
#ar{font-size:1.7vw;max-width:72vw;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
#al{font-size:1.35vw;color:var(--blue);max-width:72vw;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
#pb{margin-top:1.2vh;height:.35vh;width:30vw;background:rgba(216,222,233,.2);display:none}
#pf{height:100%;width:0;background:var(--blue)}
#h{margin-top:1.4vh;font-size:1.25vw;color:var(--blue)}
#s.wait{animation:p 1.6s ease-in-out infinite}
@keyframes p{50%{opacity:.35}}
</style>
<video id=v autoplay playsinline></video>
<canvas id=c></canvas><div id=fd></div>
<div id=o></div>
<div id=info><img id=art><div id=tx><div id=ch></div><div id=t></div><div id=ar></div><div id=al></div><div id=pb><div id=pf></div></div><div id=h><span id=hn>@HOST@</span> &middot; <span id=s class=wait>connecting...</span></div></div></div>
<script>
const AUDIO = @AUDIO@, GEN = @GEN@;   // GEN: which channel this page was made for
if (AUDIO) document.body.classList.add('a');   // the layout is the same from the first moment: nothing moves when the picture starts
let LAG = AUDIO ? 2.5 : 0.6, EDGE = AUDIO ? 1 : 0.25;   // how far behind the live edge before jumping back, and where to land
const note = t => { try { fetch('/log?m=' + encodeURIComponent(t)); } catch (e) {} };
window.addEventListener('error', e => note('js error: ' + e.message));
// audio only goes through an <audio> element: an audio-only stream in a <video> never got past "have metadata" on the Android TV
const v = AUDIO ? document.body.appendChild(Object.assign(document.createElement('audio'), { autoplay: true })) : document.getElementById('v');
const o = document.getElementById('o'), info = document.getElementById('info'), st = document.getElementById('s');
const say = (t, wait) => { st.textContent = t; st.className = wait === false ? '' : 'wait'; o.classList.remove('hide'); info.classList.remove('hide'); };
// short stalls are normal with a buffer of a fraction of a second: only a real one (over 2s) shows the screen again
let stall = 0, calm = performance.now(), refill = false;
// video: the margin behind the live edge grows after a stall and shrinks again, a little at a time, while it plays without one
setInterval(() => { if (!AUDIO && performance.now() - calm > 8000 && EDGE > edgeFloor) { EDGE = Math.max(edgeFloor, EDGE - 0.03); LAG = EDGE + 0.45; calm = performance.now() - 4000; } }, 2000);
v.addEventListener('playing', () => { note('playing muted=' + v.muted + ' vol=' + v.volume + ' t=' + v.currentTime.toFixed(2)); clearTimeout(stall);
  if (AUDIO) { say('playing', false); if (!window.vis) { window.vis = 1; startSpectro(); startNowPlaying(); } } else { o.classList.add('hide'); info.classList.add('hide'); } });
v.addEventListener('waiting', () => { if (!AUDIO) { note('stall at t=' + v.currentTime.toFixed(2) + ' lead=' + (v.buffered.length ? (v.buffered.end(v.buffered.length - 1) - v.currentTime).toFixed(2) : '-') + ' rate=' + v.playbackRate.toFixed(3) + ' rs=' + v.readyState + ' last data ' + ((performance.now() - (window.lastData || 0)) / 1000).toFixed(2) + 's ago'); EDGE = Math.min(0.9, EDGE + 0.15); LAG = EDGE + 0.45; calm = performance.now(); note('video stalled: margin ' + EDGE.toFixed(2) + 's'); if (!v.seeking) { refill = true; v.pause(); } } clearTimeout(stall); stall = setTimeout(() => say('buffering...'), 2000); });
const type = (AUDIO ? 'audio/mp4' : 'video/mp4') + '; codecs="@CODEC@"';
if (!AUDIO && (!window.MediaSource || !MediaSource.isTypeSupported(type))) say('this device cannot play the stream (' + type + ')', false);

// what is playing (MPRIS) in the channel that is cast: the computer sends it, the page shows it
function startNowPlaying() {
  const $ = id => document.getElementById(id), art = $('art'); let artKey = '', np = null, got = 0;
  const mmss = s => Math.floor(s / 60) + ':' + String(Math.floor(s % 60)).padStart(2, '0');
  const poll = async () => {
    try { np = await (await fetch('/np')).json(); got = performance.now(); } catch (e) {}
    // the player's own data when there is some (MPRIS), under the name of the channel; else the channel is what is shown
    const meta = !(np && np.metadata === false);   // the toggle in the panel: off shows only the host and the status
    const has = meta && np && np.title;
    $('ch').textContent = has && np.channel ? np.channel : '';
    $('t').textContent = has ? np.title : (meta && np && np.channel) || ''; $('ar').textContent = has ? (np.artist || '') : ''; $('al').textContent = has ? (np.album || '') : '';
    if (np && typeof np.gen === 'number' && np.gen !== GEN) { say('switching channel...'); location.reload(); return; }
    if (window.spectroSet) window.spectroSet(!(np && np.spectro === false));
    const key = meta && np && np.art ? np.art : '';
    if (key !== artKey) { artKey = key; if (key) { art.src = '/art?' + Date.now(); } else art.style.display = 'none'; }
    $('pb').style.display = meta && np && np.len > 0 ? 'block' : 'none';
  };
  art.onload = () => { art.style.display = 'block'; }; art.onerror = () => { art.style.display = 'none'; };
  setInterval(poll, 1500); poll();
  setInterval(() => { if (np && np.len > 0) { const p = np.pos + (np.playing ? (performance.now() - got) / 1000 : 0); $('pf').style.width = Math.min(100, p / np.len * 100) + '%'; } }, 250);
}


// Staying near the live edge without jumping (a jump stalls the player): a little faster while it is too far behind, normal
// speed when it is close; only when it is far off (over 2.5 s) it jumps.
function liveTune(end) {
  const lead = end - v.currentTime;
  if (lead > 2.5) { v.currentTime = end - EDGE; v.playbackRate = 1; leadAvg = null; return; }
  leadAvg = leadAvg === null ? lead : leadAvg + (lead - leadAvg) * 0.08;   // the lead saws up and down with every piece of data: steer on its average
  // the speed changes only slightly (2% at most, more is noticed): a lead that runs out is refilled by waiting
  const r = 1 + Math.max(-0.02, Math.min(0.02, 0.1 * (leadAvg - (EDGE + 0.08))));
  if (Math.abs(r - v.playbackRate) > 0.002) v.playbackRate = r;
}
// The aim for the lead (how far the picture is behind the live edge) follows the longest silence between two pieces of data in
// the last ten seconds, with some room: a lead shorter than that runs dry between pieces and stalls.
let gapLog = [], edgeFloor = 0.2, leadAvg = null;
setInterval(() => {
  if (AUDIO) return;
  const now = performance.now(); while (gapLog.length && now - gapLog[0][0] > 10000) gapLog.shift();
  if (gapLog.length < 10) return;
  const worst = Math.max(...gapLog.map(x => x[1])) / 1000;
  edgeFloor = Math.min(0.9, Math.max(1 / 24, worst * 1.2 + 0.05));
  if (EDGE < edgeFloor) EDGE = edgeFloor;
}, 2000);
function startMse() {
const ms = new MediaSource(); v.src = URL.createObjectURL(ms);
ms.addEventListener('sourceopen', async () => {
  note('sourceopen'); const sb = ms.addSourceBuffer(type), q = []; let started = false, got = 0;
  sb.addEventListener('error', () => note('sourcebuffer error'));
  v.addEventListener('error', () => note('video error ' + (v.error && v.error.code) + ' ' + (v.error && v.error.message)));
  setInterval(() => note('bytes=' + got + ' buffered=' + (v.buffered.length ? v.buffered.start(0).toFixed(2) + '-' + v.buffered.end(v.buffered.length - 1).toFixed(2) : 'none') + ' t=' + v.currentTime.toFixed(2) + ' paused=' + v.paused + ' rs=' + v.readyState + ' muted=' + v.muted + ' vol=' + v.volume + ' dur=' + ms.duration + ' dec=' + v.webkitAudioDecodedByteCount + ' ended=' + v.ended + ' ns=' + v.networkState), 3000);
  const pump = () => { if (!sb.updating && q.length) { try { sb.appendBuffer(q.shift()); } catch (e) { note('append failed: ' + e.message); say('player error, restarting...'); setTimeout(() => location.reload(), 800); } } };
  sb.addEventListener('updateend', () => {
    pump();
    const b = v.buffered;
    if (b.length) {
      const end = b.end(b.length - 1);
      if (!started) { started = true; say('starting...'); v.currentTime = Math.max(b.start(0), end - EDGE); v.play().then(() => note('play() ok')).catch(e => { note('play() blocked: ' + e.name + ', trying muted'); v.muted = true; v.play(); }); }
      if (refill && end - v.currentTime >= EDGE) { refill = false; v.play(); }
      if (v.currentTime < b.start(0)) v.currentTime = end - EDGE; else liveTune(end);   // back to the live edge: faster, not a jump
      if (!sb.updating && v.currentTime - b.start(0) > 40) sb.remove(b.start(0), v.currentTime - 20);   // trimming the buffer stalls the player: rarely, and far behind
    }
  });
  say('waiting for the stream...');
  try {
    const r = await fetch('/live.mp4'), rd = r.body.getReader(); note('fetch ' + r.status);
    say('receiving the stream...');
    for (;;) { const { done, value } = await rd.read(); if (done) break; q.push(value); got += value.length; { const nw = performance.now(); if (window.lastData) { const gp = nw - window.lastData; gapLog.push([nw, gp]); if (gp > 400) note('data gap ' + gp.toFixed(0) + ' ms'); } window.lastData = nw; } pump(); }
  } catch (e) {}
  say('stream ended, reconnecting...');
  setTimeout(() => location.reload(), 1000);
});
setInterval(() => { if (!v.paused && v.buffered.length) liveTune(v.buffered.end(v.buffered.length - 1)); }, 500);
}

// audio: the stream as a plain mp3 in the audio element (audio-only MSE never started playing on the Android TV)
function startPlain() {
  v.addEventListener('error', () => { note('audio error ' + (v.error && v.error.code)); say('stream error, retrying...'); setTimeout(() => location.reload(), 2000); });
  v.addEventListener('ended', () => location.reload());
  setInterval(() => note('t=' + v.currentTime.toFixed(1) + ' paused=' + v.paused + ' rs=' + v.readyState + ' muted=' + v.muted + ' vol=' + v.volume), 5000);
  say('waiting for the stream...');
  v.src = '/stream.mp3';
  v.play().then(() => note('play() ok')).catch(e => { note('play() blocked: ' + e.name + ', trying muted'); v.muted = true; v.play(); });
}

// audio: the stream as pcm, played through the Web Audio API the moment the first data is here (the audio element waits about
// five seconds before it starts). It starts behind by the buffer it keeps, to ride out jitter, and plays at (almost)
// normal speed. Falls back to the audio element when the TV does not let an audio context run.
function startWebAudio() {
  const AC = window.AudioContext || window.webkitAudioContext;
  let ac; try { ac = new AC({ latencyHint: 'interactive' }); } catch (e) { return startPlain(); }
  const go = async () => {
    try { await ac.resume(); } catch (e) {}
    if (ac.state !== 'running') { note('audio context ' + ac.state + ', using the audio element'); ac.close(); return startPlain(); }
    note('web audio ' + ac.sampleRate + ' Hz, base latency ' + ac.baseLatency + ', output latency ' + ac.outputLatency);
    say('waiting for the stream...');
    const RATE = 48000, FR = 1024;   // frame of 21 ms
    let aheadAvg = null, rmin = 1, rmax = 1, want = 0.5, hold = 0, lat = [], got = 0, gotAt = performance.now(), tStart = performance.now(), samples = 0, jit = 0;   // want: the buffer to keep, learnt from the stream (below)
    const gain = ac.createGain(); gain.connect(ac.destination);
    let anchors = [], nextT = 0, pos = 0, started = false, under = 0, lastNote = 0;
    // The audio clock of this TV advances in steps (the size of its audio buffer, about 85 ms), which made the picture jump. The
    // steady clock of the page follows it instead: ac.currentTime minus the wall clock is, at the end of every step, the true
    // offset between the two; the largest value seen (decaying very slowly, for drift) is that offset.
    let off = null, offAt = performance.now();
    const clock = () => {
      const w = performance.now(), d = ac.currentTime - w / 1000;
      off = off === null ? d : Math.max(d, off - 0.00005 * (w - offAt) / 1000); offAt = w;
      return w / 1000 + off;
    };
    window.rawClock = () => ac.currentTime;
    const born = performance.now();
    window.mediaTime = () => {   // where in the stream the sound that is heard now comes from (seconds since the capture began)
      const t = clock() - (ac.outputLatency || 0);
      if (performance.now() - born < 700) return -1;   // the steady clock has not seen a full step of the audio clock yet
      for (let i = anchors.length - 1; i >= 0; i--) if (anchors[i].w <= t) return anchors[i].p + (t - anchors[i].w) * anchors[i].r;
      return -1;
    };
    const play = (f32l, f32r, n) => {
      const now = ac.currentTime;
      if (nextT < now + 0.005) { if (started) { under++; want = Math.min(1, want * 1.3 + 0.1); hold = performance.now() + 10000; } nextT = now + want; }   // first data, or ran dry (a bigger buffer from now on): start the whole buffer ahead
      const ahead = nextT - now;
      // The speed follows the buffer, barely: a proportional control on the buffer (smoothed) against what the link needs, 1% at
      // most either way (this changes the pitch, so more is heard).
      aheadAvg = aheadAvg === null ? ahead : aheadAvg + (ahead - aheadAvg) * 0.03;
      const rate = 1 + Math.max(-0.01, Math.min(0.01, 0.05 * (aheadAvg - want)));
      rmin = Math.min(rmin, rate); rmax = Math.max(rmax, rate);
      const buf = ac.createBuffer(2, n, RATE); buf.copyToChannel(f32l, 0); buf.copyToChannel(f32r, 1);
      const src = ac.createBufferSource(); src.buffer = buf; src.playbackRate.value = rate; src.connect(gain); src.start(nextT);
      anchors.push({ w: nextT, p: pos, r: rate }); if (anchors.length > 800) anchors.splice(0, 400);
      nextT += n / RATE / rate; pos += n / RATE;
      if (!started) { started = true; note('first sound after ' + (performance.now() - t0).toFixed(0) + ' ms'); say('playing', false); if (!window.vis) { window.vis = 1; startSpectro(); startNowPlaying(); } }
      if (performance.now() - lastNote > 5000) { lastNote = performance.now(); note('audio buffer ' + ahead.toFixed(2) + 's (kept: ' + want.toFixed(2) + 's, stream jitter ' + (jit * 1000).toFixed(0) + ' ms) speed ' + (rmin * 100).toFixed(1) + '-' + (rmax * 100).toFixed(1) + '% underruns ' + under + ' | network ' + (got / ((performance.now() - gotAt) / 1000) / 1024).toFixed(0) + ' KB/s of 188 needed'); got = 0; gotAt = performance.now(); rmin = 1; rmax = 1; }
    };
    const t0 = performance.now();
    try {
      const rd = (await fetch('/stream.wav')).body.getReader(); let buf = new Uint8Array(0), header = true;
      for (;;) {
        const { done, value } = await rd.read(); if (done) break;
        got += value.length;
        const m = new Uint8Array(buf.length + value.length); m.set(buf); m.set(value, buf.length); buf = m;
        if (!header) {   // how late this data is compared with real time: the spread of that is the jitter the buffer has to absorb
          samples += value.length / 4; const nowL = performance.now();
          lat.push([nowL, (nowL - tStart) / 1000 - samples / RATE]); while (lat.length && nowL - lat[0][0] > 10000) lat.shift();
          if (lat.length > 20) { const v = lat.map(x => x[1]).sort((a, b) => a - b); jit = v[Math.floor(v.length * 0.95)] - v[0];
            const target = Math.min(1, Math.max(0.5, jit * 2 + 0.3));   // sound is kept relaxed: half a second at least (quality before delay), up to a second on a jumpy link
            if (nowL > hold || target > want) want += (target - want) * (target > want ? 0.5 : 0.05); }   // up at once, down slowly
        }
        if (header) {   // skip the wav header: up to and including the size of the "data" chunk
          let i = -1; for (let k = 0; k + 8 <= buf.length && k < 400; k++) if (buf[k] === 100 && buf[k + 1] === 97 && buf[k + 2] === 116 && buf[k + 3] === 97) { i = k + 8; break; }
          if (i < 0) continue; buf = buf.slice(i); header = false;
        }
        const bytes = FR * 4;
        while (buf.length >= bytes) {
          const dv = new DataView(buf.buffer, buf.byteOffset, bytes), l = new Float32Array(FR), r = new Float32Array(FR);
          for (let k = 0; k < FR; k++) { l[k] = dv.getInt16(k * 4, true) / 32768; r[k] = dv.getInt16(k * 4 + 2, true) / 32768; }
          play(l, r, FR); buf = buf.subarray(bytes);
        }
      }
    } catch (e) { note('stream: ' + e.message); }
    say('stream ended, reconnecting...'); setTimeout(() => location.reload(), 1000);
  };
  go();
}

// audio only: the bar's spectrogram, computed on the computer (/spectrum: rows of W loudness bytes, 94 a second) and drawn here
// at the TV's own resolution the way the bar draws it: newest row at the top, scrolling down and fading out. A row is shown
// when the sound it belongs to is heard (its time on the player's clock). If the TV cannot keep up, the picture gets smaller.
function startSpectro() {
  if (!AUDIO) return;
  const DPR = window.devicePixelRatio || 1, NW = Math.min(3840, Math.round(innerWidth * DPR)), NH = Math.min(2160, Math.round(innerHeight * DPR));
  const LEVELS = [1, 0.75, 0.5, 0.35], SECS = 5, HOP = 512 / 48000, LAT = 0.12;   // LAT: the sound comes out of the TV this long after the player's clock says so
  let level = 0, W, CH, PXS, g, strips, lut, queue = [], seq = 0, offset = 0, abort = null, run = 0;
  const cv = document.getElementById('c'), fd = document.getElementById('fd');
  const heat = [[0, 94, 129, 172, 0], [.18, 94, 129, 172, .30], [.45, 129, 161, 193, .70], [.62, 180, 142, 173, .88], [.82, 208, 135, 112, .96], [1, 245, 230, 200, 1]];
  lut = new Uint32Array(256);
  for (let n = 0; n < 256; n++) {
    const t = n / 255; let i = 1; while (i < heat.length - 1 && t > heat[i][0]) i++;
    const u = Math.min(1, Math.max(0, (t - heat[i - 1][0]) / (heat[i][0] - heat[i - 1][0])));
    const c = [1, 2, 3, 4].map(k => heat[i - 1][k] + (heat[i][k] - heat[i - 1][k]) * u);
    lut[n] = ((Math.round(c[3] * 255) << 24) | (Math.round(c[2]) << 16) | (Math.round(c[1]) << 8) | Math.round(c[0])) >>> 0;
  }
  cv.style.display = 'block'; fd.style.display = 'block';   // the fade with age is a gradient in the colour of the background laid over the picture
  g = cv.getContext('2d');
  const setup = () => {
    W = Math.round(NW * LEVELS[level]); CH = Math.round(NH * LEVELS[level]); PXS = CH / SECS;
    cv.width = W; cv.height = CH; g = cv.getContext('2d');
    strips = []; const maxn = Math.ceil(PXS / 30) + 2; for (let n = 1; n <= maxn; n++) strips[n] = g.createImageData(W, n);
    queue = []; seq = 0; nextPx = null; zero = new Uint8Array(W);
    note('spectrogram ' + W + 'x' + CH + ' (screen ' + innerWidth + 'x' + innerHeight + ' dpr ' + DPR + ', level ' + level + ')');
  };
  let windows = 0, badRun = 0, st = [], cs = [], lastCt = null, on = true, last = performance.now(), nextPx = null, picked = [], zero = new Uint8Array(4096), frames = 0, spent = 0, t0 = performance.now();
  const frame = () => {
    requestAnimationFrame(frame);
    if (!on) { last = performance.now(); return; }
    const now = performance.now(), dt = Math.min(now - last, 100); last = now;
    // The picture is a function of the audio clock, not of the wall clock: every pixel row is the spectrum row of the moment it
    // stands for (media time), one pixel row per 1/PXS seconds of sound, so it scrolls exactly with the sound heard and no row
    // is skipped, doubled or left empty when frames come at an uneven pace.
    const T = (window.mediaTime ? window.mediaTime() : v.currentTime) - LAT;
    if (nextPx === null && queue.length) nextPx = queue[0].mt;
    if (nextPx !== null && T >= 0) {
      let n = 0;
      while (nextPx <= T && n < strips.length - 1) {
        while (queue.length > 1 && queue[1].mt <= nextPx) queue.shift();
        picked[n++] = queue.length && queue[0].mt <= nextPx + HOP ? queue[0].r : zero;
        nextPx += 1 / PXS;
      }
      if (nextPx <= T) nextPx = T;   // fell far behind (the sound stalled): carry on from now
      st.push(n); const ct = window.rawClock ? window.rawClock() : 0; if (lastCt !== null) cs.push(ct - lastCt); lastCt = ct;
      if (n > 0) {
        const d = new Uint32Array(strips[n].data.buffer);
        for (let r = 0; r < n; r++) { const row = picked[n - 1 - r]; const o = r * W; for (let x = 0; x < W; x++) d[o + x] = lut[row[x]]; }
        g.drawImage(cv, 0, n); g.putImageData(strips[n], 0, 0);   // scroll down by the rows just made
      }
    }
    spent += performance.now() - now; frames++;
    if (frames === 180) {
      const ms = spent / frames, fps = frames / ((performance.now() - t0) / 1000);
      if (st.length) { const m = st.reduce((a, b) => a + b, 0) / st.length, sd = Math.sqrt(st.reduce((a, b) => a + (b - m) * (b - m), 0) / st.length), z = st.filter(x => x === 0).length;
        const cm = cs.length ? Math.max(...cs) * 1000 : 0, cz = cs.filter(x => x === 0).length; note('scroll: ' + m.toFixed(2) + ' rows per frame, spread ' + sd.toFixed(2) + ', empty frames ' + z + '/' + st.length + '; audio clock steps: max ' + cm.toFixed(0) + ' ms, unchanged in ' + cz + '/' + cs.length + ' frames'); st = []; cs = []; }
      note('spectrogram ' + W + 'x' + CH + ': ' + ms.toFixed(2) + ' ms of work per frame, ' + fps.toFixed(0) + ' fps, queue=' + queue.length);
      // too slow for the screen: one size smaller (the work is in drawing the picture; below 50 fps it stutters)
      const bad = fps < 35 || ms > 12; windows++;
      if (windows > 1 && bad && ++badRun >= 3 && level < LEVELS.length - 1) { level++; badRun = 0; setup(); connect(); }   // the first window is the start, which is always slow
      if (!bad) badRun = 0;
      spent = 0; frames = 0; t0 = performance.now();
    }
  };
  const connect = async () => {
    if (abort) abort.abort(); abort = new AbortController(); const me = ++run, w = W;
    try {
      const mp3Start = parseFloat(await (await fetch('/sync')).text());
      const rd = (await fetch('/spectrum?w=' + w, { signal: abort.signal })).body.getReader(); let buf = new Uint8Array(0), head = true;
      for (;;) {
        const { done, value } = await rd.read(); if (done || me !== run) break;
        const m = new Uint8Array(buf.length + value.length); m.set(buf); m.set(value, buf.length); buf = m;
        if (head && buf.length >= 8) { offset = new DataView(buf.buffer, buf.byteOffset, 8).getFloat64(0) - mp3Start; buf = buf.slice(8); head = false; note('spectrogram offset ' + offset.toFixed(3) + 's'); }
        while (!head && buf.length >= w) { queue.push({ mt: offset + seq++ * HOP, r: buf.slice(0, w) }); buf = buf.subarray(w); }
      }
    } catch (e) { if (me === run) note('spectrum: ' + e.message); }
  };
  // the toggle in the panel (sent with what is playing): off hides the picture and stops its stream
  window.spectroSet = v => {
    if (v === on) return;
    on = v; cv.style.display = fd.style.display = v ? 'block' : 'none';
    if (v) { frames = 0; spent = 0; t0 = performance.now(); setup(); connect(); } else { if (abort) abort.abort(); run++; queue = []; }
    note('spectrogram ' + (v ? 'on' : 'off'));
  };
  // The size is chosen once, before anything is shown: a short test of how fast this TV scrolls each size (the biggest that
  // keeps about 60 frames a second), so the picture never has to be reset and made smaller while it is running.
  (async () => {
    for (level = 0; level < LEVELS.length; level++) {
      setup();
      const rows = strips[Math.min(strips.length - 1, Math.ceil(PXS / 60))], t = performance.now();
      let cnt = 0;
      await new Promise(res => { const f = () => { g.drawImage(cv, 0, rows.height); g.putImageData(rows, 0, 0); if (++cnt >= 36) res(); else requestAnimationFrame(f); }; requestAnimationFrame(f); });
      const fps = cnt / ((performance.now() - t) / 1000);
      note('benchmark ' + W + 'x' + CH + ': ' + fps.toFixed(0) + ' fps');
      if (fps >= 54) break;
    }
    if (level >= LEVELS.length) level = LEVELS.length - 1;
    setup(); frame(); connect();
  })();
}

note('ua ' + navigator.userAgent);
note('type ' + type + ' supported=' + (window.MediaSource && MediaSource.isTypeSupported(type)));
if (AUDIO) startWebAudio(); else startMse();
</script>"""


def serve(mode, dev=None, ip="0.0.0.0", use_hls=False, fmp4=False, allow=None):
    ctype = ("audio/mp4" if mode.startswith("audio") else "video/mp4") if fmp4 else "audio/mpeg" if mode.startswith("audio") and not use_hls else "application/x-mpegURL"
    hls = None
    if not fmp4 and (use_hls or not mode.startswith("audio")):   # video is HLS: Chromecast does not play a live fragmented mp4 from a plain stream
        import tempfile
        hls = tempfile.mkdtemp(prefix="hypr-cast-")
        video = Pipeline(mode, hls); video.start()

    class H(BaseHTTPRequestHandler):
        def log_message(self, fmt, *a):
            HITS.append(1)
            if os.environ.get("CAST_DEBUG"): print("http", fmt % a, file=sys.stderr, flush=True)
        def allowed(self):
            # only the device being cast to (and this machine) may fetch the stream: the port is open on the LAN
            who = self.client_address[0].removeprefix("::ffff:")
            if allow is None or who == allow or who in ("127.0.0.1", "::1"): return True
            self.send_error(403)
            return False
        def do_HEAD(self):
            if not self.allowed(): return
            self.send_response(200); self.send_header("Content-Type", ctype); self.end_headers()
        def do_GET(self):
            if not self.allowed(): return
            if self.path.startswith("/spectrum"):
                from urllib.parse import urlparse, parse_qs
                w = int((parse_qs(urlparse(self.path).query).get("w") or ["1920"])[0]); w = max(160, min(w, 3840))
                m = SRC["mode"] or mode
                src = m.partition(":")[2] if m.startswith("audio") else ""
                self.send_response(200); self.send_header("Content-Type", "application/octet-stream")
                self.send_header("Cache-Control", "no-cache"); self.end_headers()
                rec = subprocess.Popen(PDS + ["pw-record", "-P", "stream.capture.sink=true"] + (["--target", src] if src else []) +
                                       ["--raw", "--rate", "48000", "--channels", "1", "--format", "f32", "-"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
                t0 = time.time()
                try:
                    import struct
                    self.wfile.write(struct.pack(">d", t0)); self.wfile.flush()   # the first 8 bytes: when this capture began
                    sp = Spectro(w)
                    while True:
                        b = rec.stdout.read(Spectro.HOP * 4)
                        if len(b) < Spectro.HOP * 4: break
                        import numpy
                        self.wfile.write(sp.push(numpy.frombuffer(b, dtype=numpy.float32)).tobytes()); self.wfile.flush()
                except Exception:
                    pass
                finally:
                    rec.kill()
                return
            if self.path.startswith("/np"):
                body = json.dumps(NP).encode()
                self.send_response(200); self.send_header("Content-Type", "application/json"); self.send_header("Content-Length", str(len(body)))
                self.send_header("Cache-Control", "no-cache"); self.end_headers(); self.wfile.write(body); return
            if self.path.startswith("/art"):
                data = ART.get("data")
                if not data:
                    self.send_response(404); self.end_headers(); return
                self.send_response(200); self.send_header("Content-Type", ART.get("type", "image/jpeg")); self.send_header("Content-Length", str(len(data)))
                self.send_header("Cache-Control", "no-cache"); self.end_headers(); self.wfile.write(data); return
            if self.path.startswith("/sync"):
                body = repr(SYNC.get("mp3", 0.0)).encode()
                self.send_response(200); self.send_header("Content-Type", "text/plain"); self.send_header("Content-Length", str(len(body)))
                self.send_header("Cache-Control", "no-cache"); self.end_headers(); self.wfile.write(body); return
            if self.path.startswith("/log?m="):
                from urllib.parse import unquote
                print("player:", unquote(self.path[7:]), file=sys.stderr, flush=True)
                self.send_response(204); self.end_headers(); return
            if fmp4 and self.path.startswith("/player"):
                page = PLAYER.replace("@GEN@", str(SRC["gen"])).replace("@CODEC@", video_codec(mode)).replace("@AUDIO@", "true" if mode.startswith("audio") else "false").replace("@HOST@", socket.gethostname()).encode()
                self.send_response(200); self.send_header("Content-Type", "text/html; charset=utf-8")
                self.send_header("Content-Length", str(len(page))); self.send_header("Cache-Control", "no-cache"); self.end_headers()
                self.wfile.write(page); return
            if hls:
                f = os.path.join(hls, os.path.basename(self.path.split("?")[0]))
                for _ in range(100):
                    if os.path.exists(f) and (not f.endswith(".m3u8") or os.path.getsize(f) > 0): break
                    time.sleep(0.1)
                if not os.path.exists(f):
                    self.send_response(404); self.end_headers(); return
                data = open(f, "rb").read()
                self.send_response(200)
                self.send_header("Content-Type", "application/x-mpegURL" if f.endswith(".m3u8") else "video/mp2t")
                self.send_header("Content-Length", str(len(data))); self.send_header("Cache-Control", "no-cache")
                self.send_header("Access-Control-Allow-Origin", "*"); self.end_headers()
                self.wfile.write(data); return
            self.send_response(200)
            self.send_header("Content-Type", "audio/wav" if self.path.startswith("/stream.wav") else "audio/mpeg" if self.path.startswith("/stream.mp3") else ctype); self.send_header("Cache-Control", "no-cache")
            self.send_header("Access-Control-Allow-Origin", "*"); self.end_headers()
            mp3 = self.path.startswith("/stream.mp3") or self.path.startswith("/stream.wav")
            pl = Pipeline(SRC["mode"] or mode, fmp4=fmp4 and not mp3, wav=self.path.startswith("/stream.wav"))
            try:
                src = pl.start()
                if mp3: SYNC["mp3"] = time.time()   # about when the capture begins (the spectrum stream takes its time the same way)
                last, t_start, n = time.time(), time.time(), 0
                while True:
                    b = src.read1(65536) if hasattr(src, "read1") else src.read(65536)
                    if not b: break
                    t = time.time()
                    if os.environ.get("CAST_DEBUG") and not mp3 and t - last > 0.15:   # a gap in what the encoder delivers
                        print(f"server: {t - t_start:6.1f}s  the encoder was quiet for {1000 * (t - last):.0f} ms", file=sys.stderr, flush=True)
                    last = t; n += len(b)
                    t_w = time.time(); self.wfile.write(b); self.wfile.flush()
                    if os.environ.get("CAST_DEBUG") and not mp3 and time.time() - t_w > 0.15:   # the socket was blocked: the TV did not take the data
                        print(f"server: {t - t_start:6.1f}s  sending {len(b)} bytes took {1000 * (time.time() - t_w):.0f} ms (the connection was full)", file=sys.stderr, flush=True)
            except Exception:
                pass
            finally:
                pl.stop()

    # 8080 first: it is open in the firewall (a random port is blocked, and the device never fetches the stream)
    # bound to the device's own network interface: answers then leave there, not through a VPN route (tailscale
    # advertises the whole 10.1.0.0/16 and would take the replies away from the LAN)
    class S(ThreadingHTTPServer):
        def server_bind(self):
            if dev: self.socket.setsockopt(socket.SOL_SOCKET, socket.SO_BINDTODEVICE, dev.encode())
            super().server_bind()
    try: srv = S((ip, 8080), H)
    except OSError: srv = S(("0.0.0.0", 0), H)
    srv.daemon_threads = True
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    if hls:
        import atexit, shutil
        atexit.register(lambda: (video.stop(), shutil.rmtree(hls, ignore_errors=True)))
        srv.stop_video = video.stop
    return srv, ctype


def tv_command(d):
    """the user changed the TV's own volume in the panel; nothing else ever sets it"""
    cast = TV.get("cast")
    if cast is None: return
    try:
        if d["cmd"] == "volume": cast.set_volume(max(0.0, min(1.0, float(d["level"]))))
        else: cast.set_volume_muted(bool(d["muted"]))
    except Exception as e:
        print("error: volume:", e, file=sys.stderr, flush=True)


class TvStatus:
    """tells the shell the TV's volume: a line "volume LEVEL MUTED" now and on every change"""
    last = None
    def new_cast_status(self, st):
        if st is None or st.volume_level is None: return
        line = f"volume {st.volume_level:.3f} {int(bool(st.volume_muted))}"
        if line != self.last:
            self.last = line
            print(line, flush=True)


def np_reader():
    """the shell writes one json line per change of what is playing (and its commands); the cover is fetched here (a file or a web address)"""
    def fetch_art(url):
        try:
            if url.startswith("file://"):
                from urllib.parse import unquote
                p = unquote(url[7:]); data = open(p, "rb").read()
                typ = "image/png" if p.lower().endswith(".png") else "image/jpeg"
            else:
                r = urllib.request.urlopen(url, timeout=6); data = r.read(); typ = r.headers.get("Content-Type", "image/jpeg")
            ART.update(url=url, data=data, type=typ)
        except Exception:
            ART.update(url=url, data=None)
    for line in sys.stdin:
        try:
            d = json.loads(line)
        except Exception:
            continue
        if d.get("cmd") == "source":   # another channel is cast: the page reconnects its streams (it sees gen change in /np)
            SRC["mode"] = d.get("mode"); SRC["gen"] += 1; NP["gen"] = SRC["gen"]
            continue
        if d.get("cmd") in ("volume", "mute"):
            tv_command(d)
            continue
        art = d.get("art") or ""
        if art and art != ART.get("url"):
            ART.update(url=art, data=None); threading.Thread(target=fetch_art, args=(art,), daemon=True).start()
        if not art: ART.clear()
        NP.clear(); NP.update(d); NP["gen"] = SRC["gen"]
        if art and not ART.get("data") and ART.get("url") != art: NP["art"] = ""


def dlna(control, action, **args):
    body = "".join(f"<{k}>{v}</{k}>" for k, v in args.items())
    env = ('<?xml version="1.0"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" '
           's:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body>'
           f'<u:{action} xmlns:u="urn:schemas-upnp-org:service:AVTransport:1"><InstanceID>0</InstanceID>{body}</u:{action}></s:Body></s:Envelope>')
    rq = urllib.request.Request(control, env.encode(), {"Content-Type": 'text/xml; charset="utf-8"',
                                "SOAPACTION": f'"urn:schemas-upnp-org:service:AVTransport:1#{action}"'})
    urllib.request.urlopen(rq, timeout=8).read()


def clients():
    return {c["address"]: c for c in json.loads(hypr("clients", "-j") or "[]")}


def dispatch(what):
    hypr("eval", f"hl.dispatch({what})")


def descends(pid, parent):
    """whether a process is `parent` or comes from it (a browser plays its sound from a child)"""
    while pid > 1:
        if pid == parent: return True
        try: pid = int(open(f"/proc/{pid}/stat").read().rsplit(")", 1)[1].split()[1])
        except Exception: return False
    return False


class Window:
    """One window that is cast. hide: it goes full screen to a virtual screen of its own, else it stays where it is. Its
    program's sound goes into a silent output (heard on the TV, not here). stop() puts everything back."""
    def __init__(self, address, hide, stop):
        self.win = clients().get(address)
        if not self.win: raise SystemExit("error: that window is gone")
        self.sel = f'window = "address:{address}"'
        self.made, self.moved, self.done = None, set(), threading.Event()
        self.sink = subprocess.Popen(PDS + ["pw-loopback", "-n", "hypr-cast-win", "-i", 'media.class=Audio/Sink node.name=hypr_cast_win node.description="Window cast"',
                                            "-o", "node.passive=true node.autoconnect=false"], stderr=subprocess.DEVNULL)
        for _ in range(50):   # it has to be there before pw-record asks for it, or the stream never starts
            if "hypr_cast_win" in subprocess.run(["pw-dump"], capture_output=True, text=True).stdout: break
            time.sleep(0.1)
        if hide:
            # a screen with that name takes no numbered workspace (hyprland.lua): it shows one of its own, "cast"
            self.made = "cast-window"
            hypr("eval", f'hl.workspace_rule({{ workspace = "name:cast", monitor = "{self.made}", default = true }})\n'
                         f'hl.monitor({{ output = "{self.made}", mode = "1920x1080@60", position = "auto-right", scale = 1 }})')
            hypr("output", "create", "headless", self.made)
            time.sleep(2)   # the workspaces are arranged 1.5s after a screen appears
            dispatch(f'hl.dsp.window.move({{ workspace = "name:cast", follow = false, {self.sel} }})')
            dispatch(f'hl.dsp.window.fullscreen({{ mode = "fullscreen", action = "set", {self.sel} }})')
            self.source = "out=" + self.made
        else:   # it keeps drawing while its workspace is not shown
            dispatch(f'hl.dsp.window.set_prop({{ prop = "render_unfocused", value = "1", {self.sel} }})')
            self.source = "id=" + self.win["stableId"]
        self.watcher = threading.Thread(target=self.watch, args=(address, stop), daemon=True); self.watcher.start()

    def watch(self, address, stop):
        """the sound of programs that start later, and the end of the cast when the window closes"""
        while not self.done.is_set():
            try:
                objs = json.loads(subprocess.run(["pw-dump"], capture_output=True, text=True).stdout)
                props = [(o["id"], (o.get("info") or {}).get("props") or {}) for o in objs if o.get("type", "").endswith("Node")]
                serial = next((p.get("object.serial") for _, p in props if p.get("node.name") == "hypr_cast_win"), None)
                pids = {o["id"]: ((o.get("info") or {}).get("props") or {}).get("pipewire.sec.pid") for o in objs if o.get("type", "").endswith("Client")}
                for i, p in props:
                    if serial is not None and i not in self.moved and p.get("media.class") == "Stream/Output/Audio" \
                            and descends(int(p.get("application.process.id") or pids.get(p.get("client.id")) or 0), self.win["pid"]):
                        subprocess.run(["pw-metadata", "-n", "default", str(i), "target.object", str(serial), "Spa:Id"], capture_output=True)
                        self.moved.add(i)
                if address not in clients(): stop.set()
            except Exception as e:
                print("note:", e, file=sys.stderr, flush=True)
            self.done.wait(1)

    def stop(self):
        self.done.set(); self.watcher.join(3)
        for i in self.moved:
            subprocess.run(["pw-metadata", "-n", "default", "-d", str(i), "target.object"], capture_output=True)
        if self.win["address"] in clients():
            if self.made:
                # out of full screen; a window that was maximized or full screen before is that again
                dispatch(f'hl.dsp.window.fullscreen({{ mode = "fullscreen", action = "unset", {self.sel} }})')
                if self.win["fullscreen"]:
                    dispatch(f'hl.dsp.window.fullscreen({{ mode = "{"maximized" if self.win["fullscreen"] == 1 else "fullscreen"}", action = "set", {self.sel} }})')
                w = self.win["workspace"]
                back = str(w["id"]) if w["id"] > 0 else w["name"] if w["name"].startswith("special:") else "name:" + w["name"]
                dispatch(f'hl.dsp.window.move({{ workspace = "{back}", follow = false, {self.sel} }})')
            else:
                dispatch(f'hl.dsp.window.set_prop({{ prop = "render_unfocused", value = "unset", {self.sel} }})')
        if self.made: hypr("output", "remove", self.made)
        self.sink.terminate()


def start(kind, name, addr, port, mode, arg):
    made = None
    if mode.startswith("monitor:"):   # a virtual screen next to the others
        before = {m["name"] for m in json.loads(hypr("monitors", "-j"))}
        hypr("output", "create", "headless")
        made = next(m["name"] for m in json.loads(hypr("monitors", "-j")) if m["name"] not in before)
        size = mode.split(":", 1)[1] or "1920x1080"
        hypr("eval", f'hl.monitor({{output="{made}", mode="{size}@60", position="auto-right", scale=1}})')
        mode = "screen:" + made
    stop = threading.Event()
    for sig in (signal.SIGTERM, signal.SIGINT):
        signal.signal(sig, lambda *a: stop.set())
    window = None
    if mode.startswith("window:"):   # window:ADDRESS:HIDE
        _, address, hide = mode.split(":")
        window = Window(address, hide == "1", stop)
        mode = "window:" + window.source
    threading.Thread(target=np_reader, daemon=True).start()
    local_ip.dev = None
    ip = local_ip(addr)
    own = kind == "chromecast" and not os.environ.get("CAST_HLS")   # our own receiver page, low latency
    srv, ctype = serve(mode, local_ip.dev, ip, kind == "chromecast", own, addr)
    url = f"http://{ip}:{srv.server_address[1]}/" + ("player.html" if own else "stream.mp3" if ctype == "audio/mpeg" else "live.m3u8")
    cleanup = lambda: None
    try:
        if kind == "chromecast":
            import pychromecast
            cast = pychromecast.get_chromecast_from_host((addr, port, None, None, name))
            cast.wait(timeout=15)
            TV["cast"] = cast
            report = TvStatus()
            cast.register_status_listener(report)
            report.new_cast_status(cast.status)
            if own:
                # our own registered receiver app when there is an app id (no DashCast boot screen), else DashCast
                app_id = ""
                try: app_id = open(os.path.join(os.path.dirname(CREDS), "cast-app-id")).read().strip()
                except Exception: pass
                if app_id:
                    from pychromecast.controllers import BaseController
                    class Hypr(BaseController):
                        def __init__(self): super().__init__("urn:x-cast:hypr.cast", app_id)
                        def receive_message(self, message, data): return True
                    ctl = Hypr(); cast.register_handler(ctl)
                    ready = threading.Event(); res = []
                    cast.socket_client.receiver_controller.launch_app(app_id, force_launch=True, callback_function=lambda ok, *a: (res.append(ok), ready.set()))
                    ready.wait(15); time.sleep(1)
                    if res and res[0]:
                        ctl.send_message({"url": url, "host": socket.gethostname()})
                    else:   # the device does not know the app (not registered / not active yet): DashCast instead
                        print("note: receiver app not available on this device, using DashCast", file=sys.stderr, flush=True)
                        app_id = ""
                if not app_id:
                    from pychromecast.controllers.dashcast import DashCastController
                    dc = DashCastController(); cast.register_handler(dc)
                    dc.load_url(url, force=True, reload_seconds=0)
                cleanup = lambda: (cast.quit_app(), cast.disconnect())
                print("casting", url, flush=True)
                stop.wait()
                return
            mc = cast.media_controller
            class L:
                def new_media_status(self, st):
                    print("state", st.player_state, flush=True)
                    if st.player_state == "IDLE" and st.idle_reason == "ERROR":
                        print(f"error: {name} could not play the stream", file=sys.stderr, flush=True)
                def load_media_failed(self, item, code):
                    print(f"error: {name} refused the stream (code {code})", file=sys.stderr, flush=True)
            mc.register_status_listener(L())
            mc.play_media(url, ctype, stream_type="LIVE"); mc.block_until_active(timeout=15)
            cleanup = lambda: (cast.quit_app(), cast.disconnect())
        elif kind == "dlna":
            meta = ('&lt;DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" xmlns:dc="http://purl.org/dc/elements/1.1/" '
                    'xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/"&gt;&lt;item id="0" parentID="-1" restricted="1"&gt;'
                    '&lt;dc:title&gt;hypr cast&lt;/dc:title&gt;&lt;upnp:class&gt;object.item.' + ("audioItem" if ctype.startswith("audio") else "videoItem") +
                    f'&lt;/upnp:class&gt;&lt;res protocolInfo="http-get:*:{ctype}:*"&gt;{url}&lt;/res&gt;&lt;/item&gt;&lt;/DIDL-Lite&gt;')
            dlna(arg, "SetAVTransportURI", CurrentURI=url, CurrentURIMetaData=meta)
            dlna(arg, "Play", Speed=1)
            cleanup = lambda: dlna(arg, "Stop")
        elif kind == "airplay":
            import pyatv
            loop = asyncio.new_event_loop()
            async def go():
                conf = (await pyatv.scan(loop, hosts=[addr], timeout=6))[0]
                from pyatv.const import Protocol
                for pname, cred in creds().get(addr, {}).items():
                    conf.set_credentials(Protocol[pname], cred)
                atv = await pyatv.connect(conf, loop)
                if ctype == "audio/mpeg":
                    task = asyncio.ensure_future(atv.stream.stream_file(url))
                else:
                    task = asyncio.ensure_future(atv.stream.play_url(url))
                ticks = 0
                while not stop.is_set() and not task.done():
                    await asyncio.sleep(0.5)
                    ticks += 1
                    if ticks == 4: print("casting", url, flush=True)   # still running after 2 s: it plays (the shell shows it as live)
                if not task.done(): task.cancel()
                try: await atv.remote_control.stop()
                except Exception: pass
                atv.close()
                return task
            t = loop.run_until_complete(go())
            if not stop.is_set() and t.done() and t.exception():
                print("error:", t.exception(), file=sys.stderr)
            stop.set()
        print("casting", url, flush=True)
        if not stop.wait(15) and not HITS:
            print(f"error: {name} never fetched the stream from {ip}:{srv.server_address[1]} "
                  "(firewall, or a VPN route such as tailscale's accept-routes failing the reverse-path check)", file=sys.stderr, flush=True)
        stop.wait()
    finally:
        try: cleanup()
        except Exception: pass
        srv.shutdown()
        if hasattr(srv, "stop_video"): srv.stop_video()
        if made: hypr("output", "remove", made)
        if window: window.stop()


if __name__ == "__main__":
    if sys.argv[1] == "scan":
        scan()
    elif sys.argv[1] == "pair":
        pair(sys.argv[2])
    elif sys.argv[1] == "start":
        # leave with the shell that started us (a restarted Quickshell would otherwise leave a cast running that holds the port)
        try:
            import ctypes; ctypes.CDLL("libc.so.6").prctl(1, signal.SIGTERM)
        except Exception: pass
        k, n, a, p, m = sys.argv[2:7]
        start(k, n, a, int(p), m, sys.argv[7] if len(sys.argv) > 7 else "")
