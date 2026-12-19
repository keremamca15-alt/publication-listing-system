# Publication Listing System

SE 2230 – Database Systems

## Group Members

- Kerem Amca
- Nil Gökdemir
- S. Mete Pınarcı
- Eren Bozer

## Requirements

- MySQL 8.4 LTS (tested with 8.4.13)
- Python 3.10 or later
- Flask
- MySQL Connector/Python

## Automatic Setup

- **macOS** — Double-click `Start.command` or run `./Start.command` in Terminal.
- **Windows (x64)** — Double-click `Start.cmd` or run `.\Start.cmd` in PowerShell.

Run the launcher from an extracted, writable project folder. The first run may
require internet access. If prompted, finish the Python or Microsoft Visual C++
installation. Both launchers create a Python environment in `.venv` and install
the packages in `app/requirements.txt`.

The launcher looks for MySQL 8.4 and downloads a private copy if needed. To
select an existing installation, set `MYSQL_BASEDIR` to the folder containing
`bin`. No system MySQL service is required. The private server uses a Unix
socket on macOS and a temporary port on 127.0.0.1 on Windows.

On first launch, the scripts load SQL files 01–06, generate local passwords and
check both roles. Later launches reuse the database in `.local/demo`. Keep
`.local/demo` private. The optional bonus script runs separately.

For setup and connection checks without opening the browser, run
`./Start.command --check` or `.\Start.cmd --check`. The private server stops
after the check. During a normal session, press Ctrl+C to stop both servers.

### Connecting to the Private MySQL Server

The launcher generates a root password on the first run and saves it in
`.local/demo/admin.cnf`. Open this file locally to find the password.

To connect through MySQL Workbench while the application is running, use
the username `root` and the generated password. On macOS, select
**Local Socket/Pipe** and use the socket path from the latest
`ready for connections` entry in `.local/demo.log`. On Windows, select
**Standard TCP/IP**, use `127.0.0.1` and the port listed in the same log entry.

The socket path or port may change when the launcher restarts.

## Manual Setup

### 1. Set up the database

Use this option to work with your own MySQL service. It has separate data
from the automatic setup.

Start a local MySQL 8 server. Connect as an administrator in MySQL Workbench and run the scripts in this order:

1. `sql/01_schema.sql`
2. `sql/02_data.sql`
3. `sql/03_queries.sql`
4. `sql/04_objects.sql`
5. `sql/05_roles.sql`
6. `sql/06_app.sql`

Run `sql/07_bonus_index.sql` to reproduce the bonus index comparison.

Use a clean database server. The schema script replaces any existing `PublicationListingSystem` database.

The application reads the database passwords automatically from `.local/db.ini`.

### 2. Install the Python packages and start the application

Run the following commands from the project directory.

**macOS**

```bash
python3 -m venv .venv
.venv/bin/python -m pip install -r app/requirements.txt
.venv/bin/python app/app.py
```

**Windows**

```powershell
py -3 -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r app\requirements.txt
.\.venv\Scripts\python.exe app\app.py
```

## Opening the Application

The application opens automatically in your browser. If it does not open,
use the URL printed in the terminal.

- **Windows** selects an available local port on each launch. The URL may change.
- **macOS** uses http://127.0.0.1:2230/.

Press `Ctrl+C` to stop the application.
