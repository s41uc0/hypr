"""Stand-in for pychromecast in the demo (scripts/hypr-demo): no Chromecast on the network, the "TV" is a
kiosk browser on the demo's second screen. cast.py uses get_chromecast_from_host, the DashCast controller and
quit_app/disconnect; everything else it touches is accepted and ignored."""
import os, signal


def tv_pids():
    for p in os.listdir("/proc"):
        if p.isdigit():
            try:
                if b"demo-tv" in open(f"/proc/{p}/cmdline", "rb").read():
                    yield int(p)
            except OSError:
                pass


class _Anything:
    def __getattr__(self, name):
        return lambda *a, **k: None


class Cast:
    status = None    # no volume of its own

    def register_status_listener(self, listener):
        pass

    def __init__(self):
        self.socket_client = _Anything()
        self.socket_client.receiver_controller = _Anything()
        self.media_controller = _Anything()

    def wait(self, timeout=None):
        pass

    def register_handler(self, handler):
        pass

    def quit_app(self):
        for pid in tv_pids():
            try:
                os.kill(pid, signal.SIGTERM)
            except OSError:
                pass

    def disconnect(self):
        pass


def get_chromecast_from_host(host, *a, **k):
    return Cast()
