import subprocess


class DashCastController:
    """"loads" the page on the TV: the demo-tv script opens it full screen on the demo's second screen"""

    def load_url(self, url, force=False, reload_seconds=0):
        subprocess.Popen(["demo-tv", url], start_new_session=True)
