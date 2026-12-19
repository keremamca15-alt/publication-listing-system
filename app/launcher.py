"""Shared startup for Start.command and Start.cmd. Run with Python 3.10+."""

import argparse
import hashlib
import os
import secrets
import signal
import socket
import subprocess
import sys
import tempfile
import time
from contextlib import closing, contextmanager
from pathlib import Path

from mysql_runtime import WINDOWS, executable, locate_mysql, version

ROOT = Path(__file__).resolve().parents[1]
LOCAL = ROOT / ".local"
DB = LOCAL / "demo"
LOG = LOCAL / "demo.log"
VENV = ROOT / ".venv"
SQL = ["01_schema.sql", "02_data.sql", "03_queries.sql",
       "04_objects.sql", "05_roles.sql", "06_app.sql"]


def prepare_python():
    if Path(sys.prefix).resolve() != VENV.resolve():
        if VENV.exists() or VENV.is_symlink():
            backup = ROOT / f".venv.backup.{time.time_ns()}"
            VENV.rename(backup)
            print(f"Preserved the incompatible Python environment at {backup}.")
        subprocess.run([sys.executable, "-m", "venv", VENV], check=True)
        py = VENV / ("Scripts/python.exe" if WINDOWS else "bin/python")
        args = [str(py), *sys.argv]
        if WINDOWS:
            # Ctrl+C goes to both Python processes. Let the child stop MySQL.
            with subprocess.Popen(args) as child:
                try:
                    raise SystemExit(child.wait())
                except KeyboardInterrupt:
                    raise SystemExit(child.wait())
        os.execv(py, args)


def install_dependencies():
    digest = hashlib.sha256((ROOT / "app/requirements.txt").read_bytes()).hexdigest()
    stamp = VENV / ".pls-requirements"
    if stamp.is_file() and stamp.read_text(encoding="ascii") == digest:
        try:
            import flask, mysql.connector, werkzeug
            return
        except ImportError:
            pass
    subprocess.run([sys.executable, "-m", "pip", "--disable-pip-version-check",
                    "--no-input", "install", "-q", "-r", "app/requirements.txt"], check=True)
    stamp.write_text(digest, encoding="ascii")


@contextmanager
def project_lock():
    # OS locks are released even if the launcher exits unexpectedly.
    with (LOCAL / "launcher.lock").open("a+b") as lock:
        try:
            if WINDOWS:
                import msvcrt
                lock.seek(0)
                msvcrt.locking(lock.fileno(), msvcrt.LK_NBLCK, 1)
            else:
                import fcntl
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError as error:
            raise RuntimeError("The project is already running. Stop it before restarting.") from error
        yield


def connection_options(run):
    os.environ.pop("PLS_DB_SOCKET", None)
    os.environ.pop("PLS_DB_PORT", None)
    if WINDOWS:
        with socket.socket() as sock:
            sock.bind(("127.0.0.1", 0))
            port = str(sock.getsockname()[1])
        os.environ["PLS_DB_PORT"] = port
        return (["--bind-address=127.0.0.1", f"--port={port}"],
                ["--protocol=tcp", "--host=127.0.0.1", f"--port={port}"])
    path = str(run / "mysql.sock")
    os.environ["PLS_DB_SOCKET"] = path
    return (["--skip-networking", f"--socket={path}"], ["--protocol=socket", f"--socket={path}"])


def wait_for_database(server, client):
    deadline = time.monotonic() + 60
    while time.monotonic() < deadline and server.poll() is None:
        result = subprocess.run([*client, "--batch", "--raw", "--skip-column-names",
                                 "--execute=SELECT @@datadir"], capture_output=True, timeout=10)
        if result.returncode == 0:
            datadir = Path(result.stdout.decode("utf-8").strip())
            if not datadir.is_absolute() or not datadir.samefile(DB / "data"):
                raise RuntimeError("Refusing to use a MySQL server outside the project.")
            return
        time.sleep(0.3)
    raise RuntimeError(f"Cannot connect to the private MySQL server. See {LOG}")


def load_schema(client):
    for name in SQL:
        print(f"     {name}", flush=True)
        with (ROOT / "sql" / name).open("rb") as sql:
            subprocess.run(client, stdin=sql, stdout=subprocess.DEVNULL, check=True)

    # Replace the SQL sample accounts' initial passwords with project-local ones.
    changes = []
    for role in ("reader", "editor"):
        password = secrets.token_hex(24)
        (DB / role).write_text(password + "\n", encoding="ascii")
        changes.append(f"ALTER USER 'pls_{role}_demo'@'localhost' IDENTIFIED BY '{password}';")
    subprocess.run(client, input="\n".join(changes).encode("ascii"), check=True,
                   stderr=subprocess.PIPE)
    (DB / "ready").touch()


def stop_mysql(server, admin, verified):
    if server.poll() is not None:
        return
    if WINDOWS and verified:
        try:
            subprocess.run([*admin, "shutdown"], timeout=30, check=True)
        except (OSError, subprocess.SubprocessError):
            print("MySQL shutdown did not complete. Waiting for the project process.")
    elif not WINDOWS:
        server.terminate()  # SIGTERM requests a clean shutdown on macOS.
    try:
        server.wait(timeout=30 if verified else 3)
    except subprocess.TimeoutExpired:
        print("Stopping the unresponsive project MySQL process.")
        server.kill()
        server.wait()


@contextmanager
def private_database(base):
    fresh = not DB.exists()
    if not fresh and not ((DB / "ready").is_file() and (DB / "data/mysql").is_dir()
                          and all((DB / item).is_file() and (DB / item).stat().st_size
                                  for item in ("reader", "editor", "admin.cnf"))):
        raise RuntimeError(f"Previous setup is incomplete. Files preserved in {DB}. See {LOG}")
    if DB.is_symlink() or (DB / "data").is_symlink():
        raise RuntimeError("The project database must be a local directory.")
    with tempfile.TemporaryDirectory(prefix="pls-", dir=None if WINDOWS else "/tmp") as tmp:
        run = Path(tmp)
        listener, endpoint = connection_options(run)
        opts = [executable(base, "mysqld"), "--no-defaults", f"--basedir={base}",
                f"--datadir={DB / 'data'}", f"--log-error={LOG}",
                "--skip-log-bin", "--secure-file-priv=NULL"]
        auth = [f"--defaults-file={DB / 'admin.cnf'}", "--no-login-paths",
                *endpoint, "--connect-timeout=3"]
        client = [executable(base, "mysql"), *auth, "--default-character-set=utf8mb4"]
        server = None
        verified = False
        if fresh:
            DB.mkdir(mode=0o700)
        try:
            if fresh:
                subprocess.run([*opts, "--initialize-insecure"], check=True)
                # Set root's password before the new server accepts client connections.
                password = secrets.token_hex(24)
                (DB / "admin.cnf").write_text(
                    f"[client]\nuser=root\npassword={password}\n", encoding="ascii")
                init = run / "init.sql"
                init.write_text(f"ALTER USER 'root'@'localhost' IDENTIFIED BY '{password}';\n",
                                encoding="ascii")
                opts.append(f"--init-file={init}")
            server = subprocess.Popen([*opts, "--mysqlx=OFF", *listener, f"--pid-file={run / 'mysql.pid'}"],
                                      creationflags=subprocess.CREATE_NEW_PROCESS_GROUP if WINDOWS else 0,
                                      start_new_session=not WINDOWS)
            wait_for_database(server, client)
            verified = True
            if fresh:
                init.unlink()
                print("3/4  Loading the sample database.")
                load_schema(client)
            else:
                print("3/4  Reusing the saved project database.")
            for role in ("reader", "editor"):
                os.environ[f"PLS_{role.upper()}_PASSWORD"] = (DB / role).read_text(encoding="ascii").strip()
            yield
        finally:
            if server is not None:
                stop_mysql(server, [executable(base, "mysqladmin"), *auth], verified)
            if fresh and not (DB / "ready").exists():
                failed = LOCAL / f"demo.failed.{time.time_ns()}"
                DB.rename(failed)
                print(f"Setup did not finish. Files preserved at {failed}. See {LOG}")


def run_application(check_only):
    from app import connect, start_local
    import mysql.connector

    print("4/4  Checking Reader and Editor access.")
    try:
        for role in ("reader", "editor"):
            with closing(connect(role)) as conn, closing(conn.cursor()) as cur:
                cur.execute("SELECT VERSION(), COUNT(*) FROM v_publications_by_keyword")
                db_version, count = cur.fetchone()
                if role == "editor":
                    for table in ("author", "keyword", "venue"):
                        cur.execute(f"SELECT COUNT({table}_id) FROM {table}")
                        cur.fetchone()
                print(f"     {role.capitalize()} connected to MySQL {db_version} ({count} keyword links).")
    except mysql.connector.Error as error:
        raise RuntimeError(f"Database check failed: {error}") from error
    if check_only:
        print("Setup check passed. The web server was not started.")
    else:
        print("Select Reader or Editor in your browser. Press Ctrl+C to stop the app and MySQL.")
        start_local()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Set up and verify the database without opening a browser.")
    args = parser.parse_args()
    os.chdir(ROOT)
    os.umask(0o077)
    for key in ("MYSQL_PWD", "MYSQL_HOST", "MYSQL_TCP_PORT", "MYSQL_UNIX_PORT", "MYSQL_TEST_LOGIN_FILE"):
        os.environ.pop(key, None)
    for item in ["app/app.py", "app/requirements.txt", *("sql/" + name for name in SQL)]:
        if not Path(item).is_file():
            raise RuntimeError(f"Missing project file: {item}")
    LOCAL.mkdir(exist_ok=True)
    if not WINDOWS:
        LOCAL.chmod(0o700)
    print("1/4  Checking Python and project dependencies.", flush=True)
    prepare_python()
    with project_lock():
        if not WINDOWS and not args.check:
            with socket.socket() as sock:
                if sock.connect_ex(("127.0.0.1", 2230)) == 0:
                    raise RuntimeError("Port 2230 is in use. Close the running app and try again.")
        install_dependencies()
        base = locate_mysql(LOCAL)
        print(f"2/4  Starting private MySQL {version(base)} from {base}.", flush=True)
        with private_database(base):
            run_application(args.check)


def interrupt(signum, frame):
    raise KeyboardInterrupt


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, interrupt)
    if not WINDOWS:
        signal.signal(signal.SIGHUP, interrupt)
    try:
        main()
    except KeyboardInterrupt:
        print("Stopped.")
    except (OSError, RuntimeError, subprocess.SubprocessError) as error:
        sys.exit(f"Startup failed: {error}")
