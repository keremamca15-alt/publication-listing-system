#!/bin/zsh
# Local demo on macOS. Never connect to the system MySQL instance.
set -eu
unsetopt BG_NICE
unset MYSQL_PWD MYSQL_HOST MYSQL_TCP_PORT MYSQL_UNIX_PORT MYSQL_TEST_LOGIN_FILE
cd "${0:A:h}"
umask 077
# Finder launches .command files with a restricted PATH on some Macs.
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

if [[ $# -gt 1 || ( $# -eq 1 && "$1" != "--check" ) ]]; then
    echo "Usage: ./BASLAT.command [--check]"
    exit 2
fi
check_only=0
[[ ${1:-} == --check ]] && check_only=1

for file in app/app.py app/requirements.txt sql/01_schema.sql sql/02_data.sql sql/03_queries.sql sql/04_objects.sql sql/05_roles.sql sql/06_app.sql; do
    if [[ ! -f "$file" ]]; then
        echo "Missing project file: $file"
        exit 1
    fi
done

need_brew() {
    if ! command -v brew >/dev/null 2>&1; then
        echo "Homebrew is needed to install a missing dependency."
        echo "Install it from https://brew.sh, then run BASLAT.command again."
        exit 1
    fi
}

python_usable() {
    [[ -x "$1" ]] && "$1" -c 'import sys, venv; sys.exit(sys.version_info < (3, 10))' >/dev/null 2>&1
}

echo "1/4  Checking Python and project dependencies."
if ! python_usable "$PWD/.venv/bin/python"; then
    python_bin=""
    for candidate in "$(command -v python3 2>/dev/null || true)"         /opt/homebrew/bin/python3 /usr/local/bin/python3; do
        if [[ -n "$candidate" ]] && python_usable "$candidate"; then
            python_bin="$candidate"
            break
        fi
    done
    if [[ -z "$python_bin" ]]; then
        need_brew
        brew install python@3.13
        python_bin="$(brew --prefix python@3.13)/bin/python3.13"
    fi
    python_usable "$python_bin" || { echo "Python 3.10 or newer is required."; exit 1; }
    if [[ -e .venv || -L .venv ]]; then
        backup=".venv.backup.$(date +%Y%m%d%H%M%S).$$"
        echo "Preserving incompatible virtual environment as $backup"
        mv .venv "$backup"
    fi
    "$python_bin" -m venv .venv
fi
py="$PWD/.venv/bin/python"
"$py" -m pip --disable-pip-version-check --no-input install -r app/requirements.txt

mysql_usable() {
    [[ -n "$1" && -x "$1/bin/mysqld" && -x "$1/bin/mysql" && -x "$1/bin/mysqladmin" ]]
}

# Prefer MySQL 8.4 LTS when installed via Homebrew. Reuse an existing
# complete MySQL installation if available; never start its system service.
base=${MYSQL_BASEDIR:-}
if [[ -n "$base" ]]; then
    mysql_usable "$base" || { echo "Invalid MYSQL_BASEDIR: $base"; exit 1; }
else
    brew_mysql=""
    if command -v brew >/dev/null 2>&1; then
        brew_mysql="$(brew --prefix mysql@8.4 2>/dev/null || true)"
    fi
    for candidate in "$brew_mysql" /usr/local/mysql         /opt/homebrew/opt/mysql@8.4 /usr/local/opt/mysql@8.4         /opt/homebrew/opt/mysql /usr/local/opt/mysql; do
        if mysql_usable "$candidate"; then
            base="$candidate"
            break
        fi
    done
    if [[ -z "$base" ]]; then
        need_brew
        brew install mysql@8.4
        base="$(brew --prefix mysql@8.4)"
    fi
fi
mysql_usable "$base" || { echo "MySQL server or client binaries not found."; exit 1; }
"$base/bin/mysqld" --version

echo "2/4  Projeye özel MySQL başlatılıyor."
mkdir -p .local
chmod 700 .local
db="$PWD/.local/demo"
log="$PWD/.local/demo.log"
fresh=0
if [[ ! -d "$db" ]]; then
    mkdir "$db"
    fresh=1
elif [[ ! -f "$db/ready" || ! -d "$db/data/mysql" || ! -s "$db/reader" || ! -s "$db/editor" ]]; then
    echo "Önceki kurulum tamamlanmamış. Veri korunuyor. Ayrıntılar: $log"
    exit 1
fi
run=$(mktemp -d /tmp/pls.XXXXXXXX)
export PLS_DB_SOCKET="$run/mysql.sock"
server_pid=''
cleanup() {
    if [[ -n "$server_pid" ]]; then
        kill -TERM "$server_pid" 2>/dev/null || true
        wait "$server_pid" 2>/dev/null || true
    fi
    rmdir "$run" 2>/dev/null || true
    if [[ "$fresh" == 1 && ! -f "$db/ready" ]]; then
        mv "$db" "$db.failed.$$"
        echo "Kurulum tamamlanamadı. MySQL günlüğü: $log"
        tail -12 "$log" 2>/dev/null || true
    fi
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP

opts=(--no-defaults --basedir="$base" --datadir="$db/data" --log-error="$log"
      --skip-log-bin --secure-file-priv=NULL)
if [[ "$fresh" == 1 ]]; then
    "$base/bin/mysqld" "${opts[@]}" --initialize-insecure
fi
"$base/bin/mysqld" "${opts[@]}" --skip-networking --mysqlx=OFF \
    --socket="$PLS_DB_SOCKET" --pid-file="$run/mysql.pid" &
server_pid=$!
for i in {1..150}; do
    [[ -S "$PLS_DB_SOCKET" ]] && "$base/bin/mysqladmin" --no-defaults --no-login-paths \
        --protocol=socket --socket="$PLS_DB_SOCKET" -uroot --silent ping >/dev/null 2>&1 && break
    if ! kill -0 "$server_pid" 2>/dev/null || [[ "$i" == 150 ]]; then
        echo "MySQL başlatılamadı. Ayrıntılar: $log"
        exit 1
    fi
    sleep 0.2
done

if [[ "$fresh" == 1 ]]; then
    echo "3/4  Boş demo veritabanına SQL dosyaları yükleniyor."
    client=("$base/bin/mysql" --no-defaults --no-login-paths --protocol=socket
        --socket="$PLS_DB_SOCKET" --user=root --default-character-set=utf8mb4)
    for file in sql/01_schema.sql sql/02_data.sql sql/03_queries.sql sql/04_objects.sql sql/05_roles.sql sql/06_app.sql; do
        echo "     $file"
        "${client[@]}" < "$file" > /dev/null
    done
    admin=$("$py" -c 'import secrets; print(secrets.token_hex(24))')
    reader=$("$py" -c 'import secrets; print(secrets.token_hex(24))')
    editor=$("$py" -c 'import secrets; print(secrets.token_hex(24))')
    printf '%s\n' "$reader" > "$db/reader"
    printf '%s\n' "$editor" > "$db/editor"
    printf '[client]\nuser=root\npassword=%s\n' "$admin" > "$db/admin.cnf"
    "${client[@]}" <<SQL
ALTER USER 'pls_reader_demo'@'localhost' IDENTIFIED BY '$reader';
ALTER USER 'pls_editor_demo'@'localhost' IDENTIFIED BY '$editor';
ALTER USER 'root'@'localhost' IDENTIFIED BY '$admin';
SQL
    unset admin reader editor
    touch "$db/ready"
else
    echo "3/4  Kayıtlı demo veritabanı kullanılacak."
fi
export PLS_READER_PASSWORD=$(<"$db/reader")
export PLS_EDITOR_PASSWORD=$(<"$db/editor")

echo "4/4  Checking Reader and Editor database connections."
"$py" - <<'PYTHON'
import sys
from contextlib import closing
sys.path.insert(0, "app")
from app import connect

for role in ("reader", "editor"):
    with closing(connect(role)) as conn, closing(conn.cursor()) as cur:
        cur.execute("SELECT COUNT(*) FROM v_publications_by_keyword")
        count, = cur.fetchone()
        print(f"  {role.capitalize()}: connected ({count} keyword links).")
        if role == "editor":
            for table in ("author", "keyword", "venue"):
                cur.execute(f"SELECT COUNT({table}_id) FROM {table}")
                cur.fetchone()
PYTHON

if [[ "$check_only" == 1 ]]; then
    echo "Installation check successful. The web server was not started."
    exit 0
fi

echo "Choose Reader or Editor in your browser."
echo "Press Ctrl+C to stop the app and the private MySQL instance."
"$py" app/app.py
