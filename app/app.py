import os
import secrets
import webbrowser
from configparser import ConfigParser
from contextlib import closing
from pathlib import Path

from flask import Flask, abort, flash, redirect, render_template, request, session, url_for
import mysql.connector as mysql
from mysql.connector.constants import ClientFlag
from werkzeug.serving import make_server


app = Flask(__name__)
app.secret_key = secrets.token_bytes(32)
DB_USERS = {"reader": "pls_reader_demo", "editor": "pls_editor_demo"}
config = ConfigParser(interpolation=None)
config.read(Path(__file__).resolve().parents[1] / ".local" / "db.ini", encoding="utf-8")

# Each form value is passed separately from the SQL.
SEARCH = {
    "keyword": """
        SELECT publication_id, title, publication_year FROM v_publications_by_keyword
        WHERE keyword_text = %s ORDER BY publication_id
    """,
    "author": """
        SELECT publication_id, title, publication_year FROM v_publications_by_author
        WHERE author_id = %s ORDER BY publication_id
    """,
    "institution": """
        SELECT publication_id, title, publication_year FROM v_publications_by_institution
        WHERE institution_id = %s ORDER BY publication_id
    """,
}


def connect(role):
    user = DB_USERS[role]
    password = os.getenv(f"PLS_{role.upper()}_PASSWORD")
    if role == "editor" and not password:
        password = os.getenv("PLS_DB_PASSWORD")
    if not password:
        password = config.get("passwords", role, fallback=None)
    if not password:
        raise mysql.InterfaceError(f"Configure the {role} account in .local/db.ini.")
    options = {}
    if os.getenv("PLS_DB_SOCKET"):
        options["unix_socket"] = os.environ["PLS_DB_SOCKET"]
    return mysql.connect(
        host="localhost", database="PublicationListingSystem", user=user,
        password=password, autocommit=True, connection_timeout=5, **options,
        client_flags=[ClientFlag.FOUND_ROWS],  # UPDATE counts matching IDs.
    )


def database_message(error, operation=None):
    if error.errno in (1142, 1143, 1370):
        action = {
            "keyword": "search by keyword",
            "author": "search by author",
            "institution": "search by institution",
            "catalog": "check whether the catalog is empty",
            "add": "add publications",
            "update": "update publications",
            "delete": "delete publications",
        }.get(operation, "perform this action")
        return f"This database account does not have permission to {action} (MySQL {error.errno})."
    if error.errno == 1146:
        if operation in SEARCH:
            return f"The database view for {operation} search is missing (MySQL 1146)."
        return "A required database table is missing (MySQL 1146)."
    if error.errno == 1305:
        if operation in ("add", "delete"):
            return f"The procedure used to {operation} publications is missing (MySQL 1305)."
        return "A required database routine is missing (MySQL 1305)."
    if error.errno == 1054:
        return "A required column is missing. Check that the database schema matches the app (MySQL 1054)."
    if error.errno == 1356:
        return "MySQL cannot read this view. Check its source tables, columns and access rights (MySQL 1356)."
    if error.errno == 1449:
        return "The MySQL account that owns this view or routine no longer exists (MySQL 1449)."
    if error.errno == 1045:
        return "MySQL rejected the account. Check .local/db.ini or the environment variables."
    if error.errno == 1044:
        return "This account cannot access the publication database."
    if error.errno in (2002, 2003):
        return "Start the local MySQL server and try again."
    if error.errno == 1452:
        return "The author or venue ID does not exist. The publication was not saved."
    if error.errno in (-1, 1644):
        return error.msg  # Message from setup, a project procedure or a trigger.
    return f"MySQL error {error.errno}: {error.msg}"


@app.before_request
def check_form_token():
    if request.method == "POST":
        if not session.get("token") or request.form.get("token") != session["token"]:
            abort(403)


@app.post("/role")
def select_role():
    role = request.form.get("role")
    if role not in DB_USERS and role != "switch":
        abort(400)
    session.clear()
    if role in DB_USERS:
        session["role"] = role
    return redirect(url_for("home"))


@app.get("/")
def home():
    if "token" not in session:
        session["token"] = secrets.token_urlsafe(24)
    role = session.get("role")
    if role not in DB_USERS:
        return render_template("roles.html")
    kind = request.args.get("kind", "keyword")
    if kind not in SEARCH:
        abort(400)
    term = request.args.get("term", "SQL" if kind == "keyword" else "").strip()
    rows = []
    empty_catalog = False
    problem = ""
    if term:
        operation = kind
        try:
            value = term if kind == "keyword" else int(term)
            with closing(connect(role)) as conn, closing(conn.cursor()) as cur:
                cur.execute(SEARCH[kind], (value,))
                rows = cur.fetchall()
                # Only the editor has direct access to publication IDs.
                if not rows and role == "editor":
                    operation = "catalog"
                    cur.execute("SELECT publication_id FROM publication LIMIT 1")
                    empty_catalog = cur.fetchone() is None
        except ValueError:
            problem = "Enter a number for the author or institution ID."
        except mysql.Error as error:
            problem = database_message(error, operation)
    return render_template("index.html", role=role, kind=kind, term=term, rows=rows,
                           empty_catalog=empty_catalog, problem=problem)


@app.post("/change/<action>")
def change(action):
    if session.get("role") != "editor":
        abort(403, description="Only the Editor role can add, update or delete publications.")
    form = request.form
    if action not in ("add", "update", "delete"):
        abort(404)

    try:
        if action == "delete" and form.get("confirm") != "yes":
            raise ValueError("Confirm deletion before removing a publication.")
        if action in ("update", "delete"):
            publication_id = form.get("id", type=int)
            if publication_id is None:
                raise ValueError("Enter a numeric publication ID.")
        if action in ("add", "update"):
            title = form.get("title", "").strip()
            year = form.get("year", type=int)
            if not title or len(title) > 255 or year is None or not 1 <= year <= 9999:
                raise ValueError("Enter a title and a year between 1 and 9999.")
        with closing(connect("editor")) as conn, closing(conn.cursor()) as cur:
            if action == "add":
                venue_id = form.get("venue", type=int)
                author_id = form.get("author", type=int)
                if venue_id is None or author_id is None:
                    raise ValueError("Enter numeric venue and author IDs.")
                # The procedure commits the publication, subtype and author together.
                result = cur.callproc("sp_add_publication", (
                    title, year, venue_id, form.get("type", ""), author_id, 0
                ))
                flash(f"Created publication {result[-1]}.")
            elif action == "update":
                cur.execute(
                    "UPDATE publication SET title = %s, publication_year = %s "
                    "WHERE publication_id = %s",
                    (title, year, publication_id),
                )
                if cur.rowcount:
                    flash("Publication updated.")
                else:
                    flash("Publication ID not found.", "error")
            else:
                cur.callproc("sp_delete_publication", (publication_id,))
                flash("Publication deleted.")
    except ValueError as error:
        flash(str(error), "error")
    except mysql.Error as error:
        flash(database_message(error, action), "error")
    return redirect(url_for("home"))


def start_local():
    # Bind the port before opening the browser so the first page is ready.
    with make_server("127.0.0.1", 2230, app) as server:
        url = f"http://127.0.0.1:{server.server_port}/"
        print(f"Publication Listing: {url}\nKapatmak icin Ctrl+C.", flush=True)
        webbrowser.open(url)
        server.serve_forever()


if __name__ == "__main__":
    try:
        start_local()
    except KeyboardInterrupt:
        pass
