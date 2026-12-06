import base64
import http.cookiejar
import json
import pathlib
import time
import urllib.request
from urllib.parse import urlsplit


def main():
    root = pathlib.Path("/etc/devops/secrets")
    deadline = time.monotonic() + 4200
    while not pathlib.Path("/var/log/devops-bootstrap-success").exists():
        if time.monotonic() > deadline:
            raise SystemExit("Jenkins bootstrap timed out")
        time.sleep(10)
    auth = "Basic " + base64.b64encode(("admin:" + (root / "admin").read_text()).encode()).decode()
    opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(http.cookiejar.CookieJar()))
    def request(path, post=False, crumb=None):
        req = urllib.request.Request("http://127.0.0.1:8080" + path, data=b"" if post else None)
        req.add_header("Authorization", auth)
        if crumb:
            req.add_header(crumb["crumbRequestField"], crumb["crumb"])
        return opener.open(req, timeout=30)
    def get(path):
        with request(path) as response:
            return json.load(response)
    job = "/job/devops-platform"
    marker = root / "initial-build-success"
    if marker.exists():
        raise SystemExit(0)
    crumb = get("/crumbIssuer/api/json")
    state = get(job + "/api/json")
    if state.get("lastBuild") or state.get("inQueue"):
        raise SystemExit("Existing build requires inspection; refusing duplicate trigger")
    with request(job + "/enable", True, crumb):
        pass
    with request(job + "/build", True, crumb) as response:
        path = urlsplit(response.headers.get("Location", "")).path
    if not path.startswith("/queue/item/"):
        raise SystemExit("Missing queue identifier")
    deadline = time.monotonic() + 4200
    while time.monotonic() < deadline:
        item = get(path.rstrip("/") + "/api/json")
        if item.get("cancelled"):
            raise SystemExit("Build cancelled")
        if item.get("executable"):
            number = int(item["executable"]["number"])
            break
        time.sleep(5)
    else:
        raise SystemExit("Queue timeout")
    while time.monotonic() < deadline:
        build = get(f"{job}/{number}/api/json")
        if not build.get("building"):
            if build.get("result") != "SUCCESS":
                raise SystemExit("Build failed: " + str(build.get("result")))
            marker.write_text(str(number))
            print("Initial build succeeded:", number)
            break
        time.sleep(10)
    else:
        raise SystemExit("Build timeout")


if __name__ == '__main__':
    main()
