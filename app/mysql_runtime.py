"""Locate MySQL 8.4 or unpack an official binary archive inside the project."""

import hashlib
import os
import platform
import re
import shutil
import subprocess
import tempfile
import zipfile
from pathlib import Path

WINDOWS = os.name == "nt"
VERSION = "8.4.13.1"
PROGRAMS = ("mysqld", "mysql", "mysqladmin")


def executable(base, name):
    return base / "bin" / (name + ".exe" if WINDOWS else name)


def candidates(local):
    yield local / "mysql-8.4"
    if WINDOWS:
        for key in ("ProgramW6432", "ProgramFiles"):
            if os.getenv(key):
                yield Path(os.environ[key]) / "MySQL" / "MySQL Server 8.4"
        yield Path("C:/mysql")
    else:
        # Finder may omit installation directories from PATH.
        yield Path("/opt/homebrew/opt/mysql@8.4")
        yield Path("/usr/local/opt/mysql@8.4")
        yield Path("/usr/local/mysql")
        yield from sorted(Path("/usr/local").glob("mysql-8.4.*"), reverse=True)
    server = shutil.which("mysqld")
    if server:
        yield Path(server).resolve().parent.parent


def version(base):
    if not all(executable(base, name).is_file() for name in PROGRAMS):
        return None
    try:
        output = subprocess.check_output(
            [executable(base, "mysqld"), "--no-defaults", "--version"],
            stderr=subprocess.STDOUT, text=True, errors="replace", timeout=10)
    except (OSError, subprocess.SubprocessError):
        return None
    match = re.search(r"\bVer\s+(8\.4\.\d+(?:\.\d+)?)\b", output)
    return match[1] if match else None


def windows_runtime():
    # The MySQL ZIP does not install the Microsoft C++ runtime.
    import ctypes
    for dll in ("vcruntime140_1.dll", "msvcp140.dll"):
        try:
            ctypes.WinDLL(dll)
        except OSError:
            print("Opening the Microsoft Visual C++ x64 runtime installer.")
            subprocess.run(["powershell.exe", "-NoProfile", "-Command", """
                $ErrorActionPreference = 'Stop'
                $ProgressPreference = 'SilentlyContinue'
                $exe = Join-Path $env:TEMP ([guid]::NewGuid().ToString()+'.exe')
                try {
                    Invoke-WebRequest -UseBasicParsing https://aka.ms/vc14/vc_redist.x64.exe -OutFile $exe
                    $sig = Get-AuthenticodeSignature $exe
                    if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notlike '*Microsoft Corporation*') {
                        throw 'Invalid Microsoft installer signature.'
                    }
                    $p = Start-Process $exe -Wait -PassThru
                    if ($p.ExitCode -eq 3010) { throw 'Restart Windows and run Start.cmd again.' }
                    if ($p.ExitCode -ne 0) { throw 'Visual C++ installation failed.' }
                } finally { Remove-Item $exe -ErrorAction SilentlyContinue }
            """], check=True)
            break


def download_mysql(local):
    dest = local / "mysql-8.4"
    if dest.exists():
        raise RuntimeError(f"Cannot use {dest}. Check its contents or set MYSQL_BASEDIR.")
    suffix = "winx64.zip" if WINDOWS else f"macos15-{platform.machine()}.tar.gz"
    filename = f"mysql-{VERSION}-{suffix}"
    print(f"Downloading {filename} from MySQL Community Downloads.", flush=True)
    with tempfile.TemporaryDirectory(dir=local) as temp:
        folder = Path(temp)
        archive = folder / filename
        curl = "curl.exe" if WINDOWS else "/usr/bin/curl"
        for url in ("https://cdn.mysql.com/Downloads/MySQL-8.4/",
                    "https://downloads.mysql.com/archives/get/p/23/file/"):
            if subprocess.run([curl, "-q", "-fL", "--proto", "=https", "--retry", "2",
                               "-o", archive, url + filename]).returncode == 0:
                break
        else:
            raise RuntimeError("Download failed. Install MySQL 8.4 and set MYSQL_BASEDIR to its folder.")

        # Oracle publishes these archive checksums for transfer integrity.
        checksum = {"winx64.zip": "d05e97a33b1bb0f49d88f09447bc3f9c",
                    "macos15-arm64.tar.gz": "caf8e9207d6a99585448690cd3802599"}.get(suffix)
        if checksum:
            digest = hashlib.md5(usedforsecurity=False)
            with archive.open("rb") as stream:
                for block in iter(lambda: stream.read(1024 * 1024), b""):
                    digest.update(block)
            if digest.hexdigest() != checksum:
                raise RuntimeError("MySQL archive checksum mismatch.")
        if WINDOWS:
            with zipfile.ZipFile(archive) as bundle:
                bundle.extractall(folder)
        else:
            subprocess.run(["/usr/bin/tar", "-xzf", archive, "-C", folder], check=True)
        root = next((p for p in folder.iterdir() if p.is_dir() and (p / "bin").is_dir()), None)
        if not root:
            raise RuntimeError("The MySQL archive has no bin directory.")
        if not WINDOWS:
            for name in PROGRAMS:
                subprocess.run(["/usr/bin/codesign", "--verify",
                                '-R=anchor apple generic and certificate leaf[subject.OU] = "VB5E2TV963"',
                                executable(root, name)], check=True)
        if not version(root):
            raise RuntimeError("Cannot start the downloaded MySQL 8.4 binaries on this computer.")
        root.rename(dest)
    return dest


def locate_mysql(local):
    if WINDOWS:
        windows_runtime()
    override = os.getenv("MYSQL_BASEDIR")
    if override:
        base = Path(override).expanduser().resolve()
        if not version(base):
            raise RuntimeError(f"MYSQL_BASEDIR must point to a complete MySQL 8.4 installation: {base}")
        return base
    for base in candidates(local):
        if version(base):
            return base
    return download_mysql(local)
