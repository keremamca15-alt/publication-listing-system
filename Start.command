#!/bin/zsh
# Double-click in Finder or run ./Start.command --check
set -eu
cd "${0:A:h}"
umask 077

usable() {
    [[ -x "$1" ]] && "$1" -c 'import sys, venv; sys.exit(sys.version_info < (3, 10))' >/dev/null 2>&1
}

for py in "$PWD/.venv/bin/python" "$(command -v python3 || true)" \
          /Library/Frameworks/Python.framework/Versions/Current/bin/python3 \
          /usr/local/bin/python3 /opt/homebrew/bin/python3 /usr/bin/python3; do
    # Avoid triggering the developer tools installer for the system stub.
    if [[ "$py" == /usr/bin/python3 ]] && ! xcode-select -p >/dev/null 2>&1; then
        continue
    fi
    if usable "$py"; then
        exec "$py" app/launcher.py "$@"
    fi
done

echo "Python 3.10 or later is required. Opening the Python installer."
tmpdir=$(mktemp -d /tmp/pls-python.XXXXXXXX)
pkg="$tmpdir/python.pkg"
trap 'rm -f "$pkg"; rmdir "$tmpdir"' EXIT
/usr/bin/curl -q -fL --proto '=https' --retry 2 -o "$pkg" \
    https://www.python.org/ftp/python/3.14.11/python-3.14.11-macos11.pkg
echo "ce89b7aaf6567e80fb08ff2e99626c5779ebf40cba81bcae477060a4b7eefbf9  $pkg" | /usr/bin/shasum -a 256 -c -
/usr/bin/open -W "$pkg"
py=/Library/Frameworks/Python.framework/Versions/3.14/bin/python3
usable "$py" || { echo "Finish installing Python, then run Start.command again."; exit 1; }
"$py" app/launcher.py "$@"
