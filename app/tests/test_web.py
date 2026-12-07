import json
import socket
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import pytest
from fastapi.testclient import TestClient

from app.web import main, telemetry
from app.web.vault_client import call_vault

TOKEN = "unit-test-token"
NEW_TOPIC = {"title": "Pail closures", "keyword": "pail closures"}


@pytest.fixture
def client(monkeypatch):
    monkeypatch.setenv("BLOGBERT_OPERATOR_TOKEN", TOKEN)
    monkeypatch.delenv("BLOGBERT_MODE", raising=False)
    monkeypatch.setitem(telemetry._cache, "data", None)
    return TestClient(main.app)


def test_read_routes(client, vault, monkeypatch):
    monkeypatch.setenv("VAULT_BASE_URL", vault.api)
    assert client.get("/health").json() == {"status": "ok", "service": "blogbert-web", "mode": "replay"}
    assert client.get("/partner/status").json() == {"status": "ok", "channel": "partner-dnat-8443"}
    assert "Editorial Workspace" in client.get("/").text
    for asset in ("app.js", "styles.css", "blogbert-mark.webp", "inferya-mark.png"):
        assert client.get(f"/static/{asset}").status_code == 200
    topics = client.get("/api/v1/topics")
    assert len(topics.json()["topics"]) == 3 and "X-Vault-Latency-Ms" in topics.headers
    assert client.get("/api/v1/vault/status").json()["token_vault_mode"] == "synthetic-demo"


@pytest.mark.parametrize("headers", [
    {}, {"X-Operator-Token": "wrong"}, {"Authorization": "Bearer wrong"}, {"Authorization": TOKEN},
    {"X-Operator-Token": b"\xff"},
])
def test_writes_reject_bad_token(client, headers):
    for path in ("/api/v1/topics", "/api/v1/approve"):
        assert client.post(path, json=NEW_TOPIC, headers=headers).status_code == 401


def test_writes_fail_closed_without_configured_token(client, monkeypatch):
    monkeypatch.delenv("BLOGBERT_OPERATOR_TOKEN")
    for headers in ({}, {"X-Operator-Token": ""}, {"Authorization": "Bearer "}):
        assert client.post("/api/v1/topics", json=NEW_TOPIC, headers=headers).status_code == 401


@pytest.mark.parametrize("headers", [{"X-Operator-Token": TOKEN}, {"Authorization": f"Bearer {TOKEN}"}])
def test_writes_proxy_to_vault(client, vault, monkeypatch, headers):
    monkeypatch.setenv("VAULT_BASE_URL", vault.api)
    created = client.post("/api/v1/topics", json=NEW_TOPIC, headers=headers)
    assert created.status_code == 201
    approved = client.post("/api/v1/approve", json={"id": created.json()["id"]}, headers=headers)
    assert approved.status_code == 200 and approved.json()["status"] == "approved"
    assert client.post("/api/v1/topics", json={"title": ""}, headers=headers).status_code == 400


def test_vault_client_opens_a_new_connection_per_call(monkeypatch):
    """A kept-alive connection would survive the stateful NSG quarantine."""
    seen = []

    class Recorder(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"  # would permit reuse if the client asked for it

        def do_GET(self):
            seen.append((self.client_address[1], self.headers["Connection"]))
            self.send_response(200)
            self.send_header("Content-Length", "2")
            self.end_headers()
            self.wfile.write(b"{}")

        def log_message(self, *args):
            pass

    server = ThreadingHTTPServer(("127.0.0.1", 0), Recorder)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    monkeypatch.setenv("VAULT_BASE_URL", f"http://127.0.0.1:{server.server_port}")
    try:
        for _ in range(3):
            call_vault("GET", "/")
    finally:
        server.shutdown()
        server.server_close()
    assert len({port for port, _ in seen}) == 3
    assert {connection for _, connection in seen} == {"close"}


def test_closed_vault_port_returns_503(client, monkeypatch):
    with socket.socket() as probe:
        probe.bind(("127.0.0.1", 0))
        port = probe.getsockname()[1]
    monkeypatch.setenv("VAULT_BASE_URL", f"http://127.0.0.1:{port}")
    for response in (
        client.get("/api/v1/topics"),
        client.post("/api/v1/approve", json={"id": 1}, headers={"X-Operator-Token": TOKEN}),
    ):
        assert response.status_code == 503
        assert response.json()["error"] == "vault_unreachable_or_quarantined"
        assert "Priority 110" in response.json()["hint"]


def test_replay_mode(client):
    data = client.get("/api/soc/telemetry").json()
    assert data["mode"] == "VERIFIED_REPLAY"
    assert data["status"] in ("pending_live_capture", "captured")
    assert data["fallback_reason"] is None


def test_replay_snapshot_is_masked(client, monkeypatch, tmp_path):
    snapshot = tmp_path / "snapshot.json"
    snapshot.write_text(json.dumps({
        "status": "captured", "captured_at": "2026-01-01T00:00:00Z", "source": "test",
        "firewall_logs": [{"rule": "deny-exfil-fqdns", "source": "8.8.4.4"}], "incidents": [],
    }))
    monkeypatch.setattr(telemetry, "SNAPSHOT_PATH", snapshot)
    data = client.get("/api/soc/telemetry").json()
    assert data["firewall_logs"] == [{"rule": "deny-exfil-fqdns", "source": "8.8.x.x", "mitre": "T1041"}]
    assert data["captured_at"] == "2026-01-01T00:00:00Z"


def test_live_telemetry_masks_public_ips(client, monkeypatch):
    monkeypatch.setenv("BLOGBERT_MODE", "live")
    rows = [{"rule": "dnat-blogbert-ui", "source": "203.0.113.77", "destination": "10.11.1.4"}]
    incidents = [{"title": "Probe from 198.51.100.9 to 172.16.5.5 and 192.168.1.1 via 172.32.0.1"}]
    monkeypatch.setattr(telemetry, "_query", lambda kql: rows if "AZFW" in kql else incidents)
    monkeypatch.setattr(telemetry, "_network", lambda: {"routes": [{"prefix": "0.0.0.0/0"}]})
    response = client.get("/api/soc/telemetry")
    data = response.json()
    assert data["mode"] == "live"
    assert data["firewall_logs"][0]["source"] == "203.0.x.x"
    assert data["firewall_logs"][0]["destination"] == "10.11.1.4"
    assert data["incidents"][0]["title"] == "Probe from 198.51.x.x to 172.16.5.5 and 192.168.1.1 via 172.32.x.x"
    assert data["network"]["routes"][0]["prefix"] == "0.0.0.0/0"
    assert "203.0.113.77" not in response.text


def test_live_failure_falls_back_without_leaking_details(client, monkeypatch):
    monkeypatch.setenv("BLOGBERT_MODE", "live")

    def fail(kql):
        raise ConnectionError("workspace 1111-secret unreachable")

    monkeypatch.setattr(telemetry, "_query", fail)
    response = client.get("/api/soc/telemetry")
    assert response.json()["mode"] == "VERIFIED_REPLAY"
    assert response.json()["fallback_reason"] == "ConnectionError"
    assert "1111-secret" not in response.text


def test_only_expected_write_routes(client):
    writes = {route.path for route in main.app.routes if getattr(route, "methods", set()) - {"GET", "HEAD"}}
    assert writes == {"/api/v1/topics", "/api/v1/approve"}


def test_unsafe_flags_refuse_startup(monkeypatch):
    monkeypatch.setenv("BLOGBERT_PUBLISH_ENABLED", "1")
    with pytest.raises(RuntimeError):
        main.check_safety_flags()
