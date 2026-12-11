"""On-demand dashboard passwords: encrypted SSM output, Windows clipboard only."""
import base64
import ctypes
from ctypes import wintypes
import json
import os
import shlex
import sys
import time

from botocore.exceptions import ClientError

LOGIN = {"jenkins": "1", "sonarqube": "2", "grafana": "3"}
CLIPBOARD_SECONDS = 30


def encrypted_command(name, public_der, region, cluster):
    if name not in LOGIN:
        raise ValueError("Unsupported credential")
    # Public key only in Run Command parameters. Password travels from the
    # protected source to OpenSSL over stdin, never through shell arguments.
    source = {
        "jenkins": "/etc/devops/secrets/admin",
        "sonarqube": "/etc/devops/secrets/sonar-admin",
    }
    if name == "grafana":
        read = (
            'raw = subprocess.check_output(["/usr/local/bin/kubectl", "-n", "monitoring", '
            '"get", "secret", "devops-grafana-admin", "-o", '
            '"jsonpath={.data.admin-password}"], stderr=subprocess.DEVNULL, timeout=20)\n'
            'password = base64.b64decode(raw, validate=True)\n'
        )
        context = (
            f"export KUBECONFIG=/root/.kube/config AWS_REGION={shlex.quote(region)} "
            f"EKS_CLUSTER={shlex.quote(cluster)}\n"
            "bash /opt/eks-bootstrap/scripts/verify-eks-context.sh >/dev/null 2>&1\n"
        )
    else:
        read = f"password = pathlib.Path({source[name]!r}).read_bytes()\n"
        context = ""
    public = base64.b64encode(public_der).decode("ascii")
    body = (
        "import base64, pathlib, subprocess, tempfile, sys\n"
        + read
        + "if not 1 <= len(password) <= 128 or any(c < 33 or c > 126 for c in password):\n"
          "    sys.exit('Credential source format invalid')\n"
          "with tempfile.TemporaryDirectory() as directory:\n"
          "    key = pathlib.Path(directory) / 'public.der'\n"
        + f"    key.write_bytes(base64.b64decode({public!r}, validate=True))\n"
          "    encrypted = subprocess.run(['openssl', 'pkeyutl', '-encrypt', '-pubin', "
          "'-keyform', 'DER', '-inkey', str(key), '-pkeyopt', 'rsa_padding_mode:oaep', "
          "'-pkeyopt', 'rsa_oaep_md:sha256', '-pkeyopt', 'rsa_mgf1_md:sha256'], "
          "input=password, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, "
          "timeout=15, check=True).stdout\n"
          "print(base64.b64encode(encrypted).decode('ascii'))\n"
    )
    # No shell tracing, no secret file copy, no plaintext error trace. Only
    # ciphertext on stdout; suppress all Python stderr, including errors.
    return "set +x\nset -eu\n" + context + "python3 - 2>/dev/null <<'DEVOPS_ENCRYPT'\n" + body + "DEVOPS_ENCRYPT\n"


def retrieve(ssm, name, region, cluster, targets, deadline):
    # Import lazily: normal tunnel use remains available without this dependency.
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.primitives.asymmetric import padding, rsa

    key = rsa.generate_private_key(public_exponent=65537, key_size=3072)
    public = key.public_key().public_bytes(
        serialization.Encoding.DER, serialization.PublicFormat.SubjectPublicKeyInfo
    )
    target = targets["bootstrap" if name == "grafana" else "jenkins"]
    command_id = None
    terminal = False
    try:
        if time.monotonic() >= deadline:
            raise RuntimeError("Dashboard session expired")
        result = ssm.send_command(
            InstanceIds=[target], DocumentName="AWS-RunShellScript",
            Comment="Encrypt requested dashboard credential for authorized operator",
            TimeoutSeconds=60,
            CloudWatchOutputConfig={"CloudWatchOutputEnabled": False},
            Parameters={"commands": [encrypted_command(name, public, region, cluster)],
                        "executionTimeout": ["60"]},
        )
        command_id = result["Command"]["CommandId"]
        deadline = min(deadline, time.monotonic() + 90)
        while time.monotonic() < deadline:
            try:
                invocation = ssm.get_command_invocation(CommandId=command_id, InstanceId=target)
            except ClientError as exc:
                if exc.response["Error"]["Code"] != "InvocationDoesNotExist":
                    raise
                time.sleep(1)
                continue
            status = invocation["Status"]
            if status == "Success":
                terminal = True
                if invocation.get("ResponseCode") != 0:
                    raise RuntimeError("Credential encryption failed")
                encrypted = base64.b64decode(invocation["StandardOutputContent"].strip(), validate=True)
                if len(encrypted) != 384:
                    raise RuntimeError("Invalid encrypted credential response")
                password = key.decrypt(encrypted, padding.OAEP(
                    mgf=padding.MGF1(algorithm=hashes.SHA256()),
                    algorithm=hashes.SHA256(), label=None))
                if not 1 <= len(password) <= 128 or any(c < 33 or c > 126 for c in password):
                    raise RuntimeError("Invalid credential format")
                return password.decode("ascii")
            if status not in ("Pending", "InProgress", "Delayed", "Cancelling"):
                terminal = True
                raise RuntimeError("Credential retrieval failed")
            time.sleep(1)
        raise RuntimeError("Credential retrieval timed out")
    finally:
        if command_id and not terminal:
            try:
                ssm.cancel_command(CommandId=command_id, InstanceIds=[target])
            except Exception:
                # Only ciphertext could be returned; command execution is bounded.
                print("Credential command cleanup not confirmed; inspect SSM commands.", file=sys.stderr)


class WindowsClipboard:
    """Use native clipboard formats to exclude history/cloud sync; clear if unchanged."""

    def __init__(self):
        if os.name != "nt":
            raise RuntimeError("Secure clipboard is available on Windows only")
        self.user = ctypes.WinDLL("user32", use_last_error=True)
        self.kernel = ctypes.WinDLL("kernel32", use_last_error=True)
        self.sequence = None
        self.expires = 0
        # Explicit pointer-sized types are important on 64-bit Windows.
        signatures = [
            (self.user, "CreateWindowExW", [wintypes.DWORD, wintypes.LPCWSTR, wintypes.LPCWSTR,
             wintypes.DWORD, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int,
             wintypes.HWND, wintypes.HMENU, wintypes.HINSTANCE, ctypes.c_void_p], wintypes.HWND),
            (self.user, "DestroyWindow", [wintypes.HWND], wintypes.BOOL),
            (self.user, "OpenClipboard", [wintypes.HWND], wintypes.BOOL),
            (self.user, "CloseClipboard", [], wintypes.BOOL),
            (self.user, "EmptyClipboard", [], wintypes.BOOL),
            (self.user, "RegisterClipboardFormatW", [wintypes.LPCWSTR], wintypes.UINT),
            (self.user, "SetClipboardData", [wintypes.UINT, wintypes.HANDLE], wintypes.HANDLE),
            (self.user, "GetClipboardSequenceNumber", [], wintypes.DWORD),
            (self.kernel, "GlobalAlloc", [wintypes.UINT, ctypes.c_size_t], wintypes.HGLOBAL),
            (self.kernel, "GlobalLock", [wintypes.HGLOBAL], ctypes.c_void_p),
            (self.kernel, "GlobalUnlock", [wintypes.HGLOBAL], wintypes.BOOL),
            (self.kernel, "GlobalFree", [wintypes.HGLOBAL], wintypes.HGLOBAL),
        ]
        for library, name, args, result in signatures:
            fn = getattr(library, name)
            fn.argtypes, fn.restype = args, result
        # A hidden real window provides a clipboard owner even under VS Code ConPTY.
        self.hwnd = self.user.CreateWindowExW(
            0, "STATIC", "DevOps clipboard", 0, 0, 0, 0, 0, None, None, None, None)
        if not self.hwnd:
            raise RuntimeError("Could not initialize secure clipboard")

    def _open(self):
        for _ in range(20):
            if self.user.OpenClipboard(self.hwnd):
                return
            time.sleep(0.05)
        raise RuntimeError("Clipboard is busy")

    def _set(self, fmt, data):
        handle = self.kernel.GlobalAlloc(0x0002, len(data))
        if not handle:
            raise RuntimeError("Clipboard allocation failed")
        transferred = False
        try:
            address = self.kernel.GlobalLock(handle)
            if not address:
                raise RuntimeError("Clipboard lock failed")
            try:
                ctypes.memmove(address, data, len(data))
            finally:
                self.kernel.GlobalUnlock(handle)
            if not self.user.SetClipboardData(fmt, handle):
                raise RuntimeError("Clipboard write failed")
            transferred = True
        finally:
            if not transferred:
                self.kernel.GlobalFree(handle)

    def copy(self, password):
        self._open()
        try:
            if not self.user.EmptyClipboard():
                raise RuntimeError("Clipboard could not be cleared")
            try:
                # Set exclusion flags before writing the password, fail closed.
                for name in ("ExcludeClipboardContentFromMonitorProcessing",
                             "CanIncludeInClipboardHistory", "CanUploadToCloudClipboard"):
                    fmt = self.user.RegisterClipboardFormatW(name)
                    if not fmt:
                        raise RuntimeError("Clipboard privacy format unavailable")
                    self._set(fmt, b"\x00" * 4)
                self._set(13, (password + "\0").encode("utf-16-le"))
                self.sequence = self.user.GetClipboardSequenceNumber()
                self.expires = time.monotonic() + CLIPBOARD_SECONDS
            except Exception:
                self.user.EmptyClipboard()
                raise
        finally:
            self.user.CloseClipboard()

    def clear(self, force=False):
        if self.sequence is None or (not force and time.monotonic() < self.expires):
            return
        self._open()
        try:
            if self.user.GetClipboardSequenceNumber() == self.sequence:
                if not self.user.EmptyClipboard():
                    raise RuntimeError("Clipboard cleanup failed")
            # Never erase newer unrelated clipboard content.
            self.sequence = None
        finally:
            self.user.CloseClipboard()

    def close(self):
        try:
            self.clear(force=True)
        finally:
            self.user.DestroyWindow(self.hwnd)


def show_menu(names, urls):
    print("\n===== DASHBOARD ACCESS =====")
    for name in names:
        login = "admin | password: ******** (copy on demand)" if name in LOGIN else "No separate login"
        print(f"{name:12} {urls[name]} | {login}")
    for name in names:
        if name in LOGIN:
            print(f"[{LOGIN[name]}] Copy {name} password")
    print("[4] Show URLs  [0] Close tunnels")
    print("Select a key (no Enter needed). Ctrl+C also closes tunnels.", flush=True)


def run_menu(tunnels, ssm, region, cluster, targets, names, urls, deadline):
    """Windows console menu; don't block timeout/clipboard cleanup on input()."""
    import msvcrt

    clipboard = WindowsClipboard()
    try:
        show_menu(names, urls)
        while time.monotonic() < deadline:
            if any(p.poll() is not None for p in tunnels.processes):
                raise RuntimeError("A tunnel closed; rerun to reconnect")
            try:
                clipboard.clear()
            except RuntimeError:
                # Clipboard may be briefly locked by another process. Retry.
                pass
            if not msvcrt.kbhit():
                time.sleep(0.2)
                continue
            choice = msvcrt.getwch()
            if choice in ("\x00", "\xe0"):
                msvcrt.getwch()
                continue
            if choice == "0":
                return
            if choice == "4":
                show_menu(names, urls)
                continue
            name = next((n for n in names if LOGIN.get(n) == choice), None)
            if not name:
                continue
            try:
                clipboard.clear(force=True)
                password = retrieve(ssm, name, region, cluster, targets, deadline)
                try:
                    if time.monotonic() >= deadline:
                        raise RuntimeError("Dashboard session expired")
                    clipboard.copy(password)
                finally:
                    del password
                print(f"{name}: password copied. Paste into login within {CLIPBOARD_SECONDS} seconds.", flush=True)
            except ImportError:
                print("Install the local credential dependency: python -m pip install cryptography", file=sys.stderr)
            except Exception as exc:
                # Do not echo exception messages, API response bodies or plaintext.
                print(f"Credential access failed ({type(exc).__name__}); tunnels remain active.", file=sys.stderr)
    finally:
        try:
            clipboard.close()
        except Exception:
            print("Clipboard cleanup could not be confirmed; overwrite clipboard manually.", file=sys.stderr)
