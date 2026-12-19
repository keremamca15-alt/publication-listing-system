import json
import os
import secrets
import unicodedata
import webbrowser
from collections import Counter
from configparser import ConfigParser
from contextlib import closing
from difflib import get_close_matches
from pathlib import Path

from flask import Flask, abort, flash, jsonify, redirect, render_template, request, session, url_for
import mysql.connector as mysql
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

# Every publication has an author, even when it has no keywords. DISTINCT
# collapses coauthors. INSTR treats % and _ as literal search characters.
TITLE_SEARCH = """
    SELECT DISTINCT publication_id, title, publication_year
    FROM v_publications_by_author
    WHERE INSTR(LOWER(title), LOWER(%s)) > 0
    ORDER BY publication_id
"""

# Only suggest entries that have publications visible through the role's views.
CHOICES = {
    "keyword": "SELECT DISTINCT keyword_text FROM v_publications_by_keyword ORDER BY keyword_text",
    "author": "SELECT DISTINCT full_name, author_id FROM v_publications_by_author ORDER BY full_name, author_id",
    "institution": """SELECT DISTINCT institution_name, institution_id
                      FROM v_publications_by_institution ORDER BY institution_name, institution_id""",
}


def search_key(text):
    text = " ".join(text.lower().replace("ı", "i").split())
    return "".join(c for c in unicodedata.normalize("NFD", text) if not unicodedata.combining(c))


def search_choices(cur, kind):
    """Map visible labels to exact SQL values, distinguishing namesakes by ID."""
    cur.execute(CHOICES[kind])
    records = cur.fetchall()
    if kind == "keyword":
        return {row[0]: row[0] for row in records}
    counts = Counter(search_key(name) for name, _ in records)
    return {
        (f"{name} (ID {key})" if counts[search_key(name)] > 1 else name): key
        for name, key in records
    }


def resolve_search(kind, term, choices):
    """Return the selected label, possible alternatives and whether they are guesses."""
    if term in choices:
        return term, [], False
    query = search_key(term)
    if not query:
        return None, [], False
    # Existing links with numeric IDs still identify a single author or institution.
    if kind != "keyword" and query.isdecimal():
        return next((name for name, key in choices.items() if str(key) == query), None), [], False

    names = {name: search_key(name) for name in choices}
    matches = [name for name, key in names.items() if key == query]
    if not matches:
        matches = [name for name, key in names.items() if query in key]
        matches.sort(key=lambda name: not names[name].startswith(query))
    if len(matches) == 1:
        return matches[0], [], False
    if matches:
        return None, matches, False

    # A spelling suggestion always needs a click before searching for it.
    # Swapping two letters in a short acronym (TPC → TCP) leaves only 2/3 in order.
    cutoff = 0.66 if kind == "keyword" and len(query) == 3 else 0.75
    near = get_close_matches(query, set(names.values()), n=3, cutoff=cutoff)
    return None, [name for key in near for name in names if names[name] == key], bool(near)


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
    elif os.getenv("PLS_DB_PORT"):
        options["port"] = int(os.environ["PLS_DB_PORT"])
    return mysql.connect(
        host="127.0.0.1" if "port" in options else "localhost",
        database="PublicationListingSystem", user=user,
        password=password, autocommit=True, connection_timeout=5, **options,
    )


def database_message(error, operation=None):
    if error.errno == 1062 and operation == "add":
        return "Each author and keyword can appear only once. The publication was not saved."
    if error.errno == 1318 and operation == "add":
        return "The database needs the updated publication procedure with keyword support."
    if error.errno in (1142, 1143, 1370):
        action = {
            "keyword": "search by keyword or title",
            "author": "search by author",
            "institution": "search by institution",
            "catalog": "check whether the catalog is empty",
            "list_keywords": "list available keywords",
            "list_venues": "list available venues",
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
        return "An author, venue or keyword does not exist. The publication was not saved."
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


@app.get("/suggestions/<kind>")
def suggestions(kind):
    role = session.get("role")
    if role not in DB_USERS:
        abort(403)
    if kind not in CHOICES:
        abort(400)
    try:
        with closing(connect(role)) as conn, closing(conn.cursor()) as cur:
            return jsonify(list(search_choices(cur, kind)))
    except mysql.Error as error:
        return jsonify(error=database_message(error, kind)), 503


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
    term = request.args.get("term", "").strip()
    rows = []
    title_rows = []
    selected = None
    empty_catalog = False
    problem = ""
    choices = {}
    authors = []
    author_error = ""
    keywords = []
    keyword_error = ""
    venues = []
    venue_error = ""
    alternatives = []
    guessed = False
    operation = kind
    try:
        with closing(connect(role)) as conn, closing(conn.cursor()) as cur:
            choices = search_choices(cur, kind)
            if term:
                selected, alternatives, guessed = resolve_search(kind, term, choices)
                if kind == "keyword":
                    # A partial keyword may expand to a longer label. Search titles
                    # with the original input, even if several keywords match.
                    if not alternatives:
                        cur.execute(SEARCH[kind], (selected or term,))
                        rows = cur.fetchall()
                    matched_publication_ids = {row[0] for row in rows}
                    cur.execute(TITLE_SEARCH, (term,))
                    title_rows = [row for row in cur.fetchall() if row[0] not in matched_publication_ids]
                elif selected is not None:
                    term = selected
                    cur.execute(SEARCH[kind], (choices[selected],))
                    rows = cur.fetchall()
                # Only the editor has direct access to publication IDs.
                if not rows and not title_rows and not choices and role == "editor":
                    operation = "catalog"
                    cur.execute("SELECT publication_id FROM publication LIMIT 1")
                    empty_catalog = cur.fetchone() is None
            if role == "editor":
                try:
                    cur.execute("SELECT author_id, full_name FROM author ORDER BY full_name, author_id")
                    authors = cur.fetchall()
                except mysql.Error as error:
                    if error.errno in (1142, 1143):
                        author_error = "The editor needs permission to list authors."
                    else:
                        author_error = database_message(error)
                try:
                    # The search view omits keywords that have no publications yet.
                    cur.execute("SELECT keyword_id, keyword_text FROM keyword ORDER BY keyword_text")
                    keywords = cur.fetchall()
                except mysql.Error as error:
                    keyword_error = database_message(error, "list_keywords")
                try:
                    cur.execute("SELECT venue_id, venue_name FROM venue ORDER BY venue_name, venue_id")
                    records = cur.fetchall()
                    counts = Counter(search_key(name) for _, name in records)
                    venues = [
                        (key, f"{name} (ID {key})" if counts[search_key(name)] > 1 else name)
                        for key, name in records
                    ]
                except mysql.Error as error:
                    venue_error = database_message(error, "list_venues")
    except mysql.Error as error:
        problem = database_message(error, operation)
    return render_template("index.html", role=role, kind=kind, term=term, rows=rows,
                           title_rows=title_rows, selected=selected,
                           authors=authors, author_error=author_error,
                           keywords=keywords, keyword_error=keyword_error,
                           venues=venues, venue_error=venue_error,
                           choices=list(choices), alternatives=alternatives, guessed=guessed,
                           empty_catalog=empty_catalog, problem=problem)


def selected_ids(form, field):
    # Read all values before converting so invalid IDs cannot silently disappear.
    values = form.getlist(field)
    if field == "author" and not values:
        raise ValueError("Choose at least one author.")
    ids = []
    for value in values:
        if not value.isdecimal() or len(value) > 10 or not 1 <= int(value) <= 2147483647:
            raise ValueError(f"Invalid {field} ID.")
        ids.append(int(value))
    if len(set(ids)) != len(ids):
        raise ValueError(f"Each {field} can appear only once.")
    return ids


def update_publication(cur, publication_id, title, year):
    # Write only the supplied columns. The editor can read only the ID directly.
    if title and year is not None:
        cur.execute(
            "UPDATE publication SET title = %s, publication_year = %s WHERE publication_id = %s",
            (title, year, publication_id),
        )
    elif title:
        cur.execute("UPDATE publication SET title = %s WHERE publication_id = %s",
                    (title, publication_id))
    else:
        cur.execute("UPDATE publication SET publication_year = %s WHERE publication_id = %s",
                    (year, publication_id))

    # MySQL's default row count includes only rows whose values changed.
    if cur.rowcount > 0:
        flash("Publication updated.")
        return
    cur.execute("SELECT publication_id FROM publication WHERE publication_id = %s", (publication_id,))
    if cur.fetchone() is None:
        flash("Publication ID not found.", "error")
    else:
        flash("No changes made. The entered values already match this publication.", "info")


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
            if publication_id is None or publication_id < 1:
                raise ValueError("Enter a positive publication ID.")
        if action in ("add", "update"):
            title = form.get("title", "").strip()
            year_text = form.get("year", "").strip()
            year = form.get("year", type=int) if year_text else None
            if len(title) > 255:
                raise ValueError("The title must be at most 255 characters long.")
            if year_text and (year is None or not 1 <= year <= 9999):
                raise ValueError("Enter a whole number between 1 and 9999 for the year.")
            if action == "add" and (not title or year is None):
                raise ValueError("Enter a title and a year between 1 and 9999.")
            if action == "update" and not title and year is None:
                raise ValueError("Enter a new title, a new year, or both.")
        if action == "add":
            venue_id = form.get("venue", type=int)
            if venue_id is None or not 1 <= venue_id <= 2147483647:
                raise ValueError("Please select a valid venue.")
            author_ids = selected_ids(form, "author")
            keyword_ids = selected_ids(form, "keyword")
        with closing(connect("editor")) as conn, closing(conn.cursor()) as cur:
            if action == "add":
                result = cur.callproc("sp_add_publication", (
                    title, year, venue_id, form.get("type", ""),
                    json.dumps(author_ids), json.dumps(keyword_ids), 0
                ))
                flash(f"Created publication {result[-1]}.")
                return redirect(url_for("home", kind="author", term=author_ids[0]))
            elif action == "update":
                update_publication(cur, publication_id, title, year)
            else:
                cur.callproc("sp_delete_publication", (publication_id,))
                flash("Publication deleted.")
    except ValueError as error:
        flash(str(error), "error")
    except mysql.Error as error:
        flash(database_message(error, action), "error")
    return redirect(url_for("home"))


def start_local():
    # Port 0 lets Windows assign an available port when the server binds.
    port = 0 if os.name == "nt" else 2230
    with make_server("127.0.0.1", port, app) as server:
        url = f"http://127.0.0.1:{server.server_port}/"
        print(f"Publication Listing: {url}\nPress Ctrl+C to stop.", flush=True)
        webbrowser.open(url)
        server.serve_forever()


if __name__ == "__main__":
    try:
        start_local()
    except KeyboardInterrupt:
        pass
