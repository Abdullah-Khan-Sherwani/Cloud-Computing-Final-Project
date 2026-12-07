"""Private content and synthetic merchant-token vault. Stdlib only: vm-data-01 has no internet."""

import json
import os
import socket
import sqlite3
import threading
from contextlib import closing
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

MAX_BODY = 16 * 1024
LIMITS = {"title": 200, "keyword": 100, "draft": 8000}
SEED = [
    ("How to choose steel drums for chemical export", "steel drums supplier",
     "Open-head or tight-head? Match gauge, lining and closure to the chemical before you order."),
    ("UN-certified LPG cylinders: a buyer's checklist", "UN certified LPG cylinders",
     "Check the UN mark, test pressure and requalification date on every cylinder batch."),
    ("HDPE jerry cans vs metal containers", "HDPE jerry cans wholesale",
     "HDPE resists corrosion and weighs less; metal wins on solvent compatibility and heat."),
]


def utc_now():
    return datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z")


def db_path():
    return Path(os.environ.get("VAULT_DB_PATH", "/var/lib/blogbert-vault/vault.db"))


def query(sql, args=()):
    with closing(sqlite3.connect(db_path(), timeout=5)) as db, db:
        db.row_factory = sqlite3.Row
        return [dict(row) for row in db.execute(sql, args)]


def init_db():
    db_path().parent.mkdir(parents=True, exist_ok=True)
    query("CREATE TABLE IF NOT EXISTS topics (id INTEGER PRIMARY KEY, title TEXT NOT NULL, keyword TEXT NOT NULL,"
          " draft TEXT NOT NULL DEFAULT '', status TEXT NOT NULL DEFAULT 'draft', approved_at TEXT)")
    if not query("SELECT 1 FROM topics LIMIT 1"):
        for row in SEED:
            query("INSERT INTO topics (title, keyword, draft) VALUES (?, ?, ?)", row)


def text_field(body, name, required=True):
    value = body.get(name, "")
    if not isinstance(value, str) or len(value) > LIMITS[name] or (required and not value.strip()):
        raise ValueError(f"'{name}' must be a {'non-empty ' if required else ''}string of at most {LIMITS[name]} chars")
    return value.strip()


def health(_):
    return 200, {"status": "ok", "service": "blogbert-vault", "host": socket.gethostname(), "utc": utc_now()}


def list_topics(_):
    return 200, {"topics": query("SELECT * FROM topics ORDER BY id")}


def vault_status(_):
    counts = query("SELECT COUNT(*) AS topics_count, COUNT(approved_at) AS approved_count FROM topics")[0]
    return 200, {"status": "ok", **counts, "token_vault_mode": "synthetic-demo", "utc": utc_now()}


def create_topic(body):
    values = (text_field(body, "title"), text_field(body, "keyword"), text_field(body, "draft", required=False))
    return 201, query("INSERT INTO topics (title, keyword, draft) VALUES (?, ?, ?) RETURNING *", values)[0]


def approve(body):
    topic_id = body.get("id")
    if type(topic_id) is not int or not 0 < topic_id < 2**63:
        raise ValueError("'id' must be a positive integer")
    draft = text_field(body, "draft", required=False) if "draft" in body else None
    rows = query("UPDATE topics SET status = 'approved', approved_at = ?, draft = COALESCE(?, draft)"
                 " WHERE id = ? RETURNING *", (utc_now(), draft, topic_id))
    return (200, rows[0]) if rows else (404, {"error": "topic_not_found"})


def probe(_):
    return 200, {"status": "ok", "port": 8081, "purpose": "nsg-inbound-deny-control"}


API_ROUTES = {
    ("GET", "/health"): health,
    ("GET", "/api/v1/topics"): list_topics,
    ("GET", "/api/v1/vault/status"): vault_status,
    ("POST", "/api/v1/topics"): create_topic,
    ("POST", "/api/v1/approve"): approve,
}
PROBE_ROUTES = {("GET", "/probe"): probe}


def make_handler(routes):
    class Handler(BaseHTTPRequestHandler):
        timeout = 10  # drop stalled clients

        def handle_request(self):
            route = routes.get((self.command, self.path.split("?")[0]))
            if not route:
                return self.reply(404, {"error": "not_found"})
            try:
                length = int(self.headers.get("Content-Length") or 0)
                if not 0 <= length <= MAX_BODY:
                    return self.reply(413, {"error": "body_too_large"})
                body = json.loads(self.rfile.read(length) or b"{}")
                if not isinstance(body, dict):
                    raise ValueError("body must be a JSON object")
                self.reply(*route(body))
            except ValueError as error:
                self.reply(400, {"error": "invalid_request", "detail": str(error)})

        def reply(self, status, payload):
            data = json.dumps(payload).encode()
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        do_GET = do_POST = handle_request

    return Handler


def main():
    init_db()
    api = ThreadingHTTPServer(("0.0.0.0", int(os.environ.get("VAULT_PORT", "5000"))), make_handler(API_ROUTES))
    side = ThreadingHTTPServer(("0.0.0.0", int(os.environ.get("PROBE_PORT", "8081"))), make_handler(PROBE_ROUTES))
    threading.Thread(target=side.serve_forever, daemon=True).start()
    print(f"blogbert-vault listening api={api.server_port} probe={side.server_port}", flush=True)
    api.serve_forever()


if __name__ == "__main__":
    main()
