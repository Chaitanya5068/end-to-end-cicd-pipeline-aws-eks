import argparse
import base64
import http.cookiejar
import json
import pathlib
import time
import urllib.request
import urllib.error
from urllib.parse import urlsplit


def read_status(opener, req):
    # Only retry read-only requests. A failed POST may already have been accepted.
    for attempt in range(4):
        try:
            with opener.open(req, timeout=30) as response:
                return json.load(response)
        except urllib.error.HTTPError as exc:
            if exc.code not in (502, 503, 504) or attempt == 3:
                raise
        except (urllib.error.URLError, TimeoutError, ConnectionError):
            if attempt == 3:
                raise
        print("Temporary Jenkins status request failure; retrying")
        time.sleep(2 ** attempt)


def main(retry_failed=None):
    root = pathlib.Path("/etc/devops/secrets")
    deadline = time.monotonic() + 6000
    while not pathlib.Path("/var/log/devops-bootstrap-success").exists():
        if pathlib.Path("/var/log/devops-bootstrap-failed").exists():
            raise SystemExit("Jenkins bootstrap failed; inspect cloud-init logs")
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
        req = urllib.request.Request("http://127.0.0.1:8080" + path)
        req.add_header("Authorization", auth)
        return read_status(opener, req)
    job = "/job/devops-platform"
    marker = root / "initial-build-success"
    if marker.exists():
        if retry_failed is not None:
            raise SystemExit("Initial build already succeeded; retry refused")
        raise SystemExit(0)
    crumb = get("/crumbIssuer/api/json")
    state = get(job + "/api/json")
    if state.get("inQueue"):
        raise SystemExit("A build is queued; refusing duplicate trigger")
    last = state.get("lastBuild")
    number = int(last["number"]) if last else None
    if retry_failed is not None:
        if number != retry_failed:
            raise SystemExit("Retry build number does not match the latest build")
        previous = get(f"{job}/{number}/api/json")
        if previous.get("building") or previous.get("result") not in {"FAILURE", "ABORTED", "UNSTABLE"}:
            raise SystemExit("Only the specified completed failed build may be retried")
        # Recheck immediately before sending a new build request.
        current = get(job + "/api/json")
        if current.get("inQueue") or current.get("lastBuild", {}).get("number") != number:
            raise SystemExit("Build state changed; retry refused")
        number = None
    deadline = time.monotonic() + 4200
    if number is None:
        with request(job + "/enable", True, crumb):
            pass
        try:
            with request(job + "/build", True, crumb) as response:
                path = urlsplit(response.headers.get("Location", "")).path
        except (urllib.error.URLError, TimeoutError, ConnectionError):
            raise SystemExit("Build submission uncertain; inspect Jenkins queue before retry") from None
        if not path.startswith("/queue/item/"):
            raise SystemExit("Missing queue identifier")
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
    else:
        print("Resuming observation of existing build:", number)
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
    parser = argparse.ArgumentParser()
    parser.add_argument("--retry-failed", type=int, metavar="BUILD_NUMBER",
                        help="Explicitly authorize one retry of this completed failed build")
    main(parser.parse_args().retry_failed)
