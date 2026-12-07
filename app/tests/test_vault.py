import httpx

from .conftest import start_vault, stop_vault


def test_endpoints(vault):
    with httpx.Client(base_url=vault.api, trust_env=False) as client:
        assert client.get("/health").json()["service"] == "blogbert-vault"
        assert len(client.get("/api/v1/topics").json()["topics"]) == 3

        created = client.post("/api/v1/topics", json={"title": "Drum liners", "keyword": "drum liners"})
        assert created.status_code == 201
        approved = client.post("/api/v1/approve", json={"id": created.json()["id"], "draft": "Final"}).json()
        assert (approved["status"], approved["draft"]) == ("approved", "Final")
        assert approved["approved_at"].endswith("Z")

        status = client.get("/api/v1/vault/status").json()
        assert (status["topics_count"], status["approved_count"]) == (4, 1)
        assert status["token_vault_mode"] == "synthetic-demo"


def test_rejects_bad_input(vault):
    with httpx.Client(base_url=vault.api, trust_env=False) as client:
        for body in ({"title": " ", "keyword": "k"}, {"title": "t"}, {"title": "t", "keyword": 5}, []):
            assert client.post("/api/v1/topics", json=body).status_code == 400
        assert client.post("/api/v1/topics", content=b"{not json").status_code == 400
        assert client.post("/api/v1/topics", content=b"x" * 20_000).status_code == 413
        for topic_id in ("1", True, 2**70, None):
            assert client.post("/api/v1/approve", json={"id": topic_id}).status_code == 400
        assert client.post("/api/v1/approve", json={"id": 999}).status_code == 404
        assert client.get("/probe").status_code == 404


def test_probe_listener(vault):
    response = httpx.get(f"{vault.probe}/probe", trust_env=False)
    assert response.json() == {"status": "ok", "port": 8081, "purpose": "nsg-inbound-deny-control"}
    assert httpx.get(f"{vault.probe}/api/v1/topics", trust_env=False).status_code == 404


def test_persists_across_restart(tmp_path):
    first = start_vault(tmp_path / "vault.db")
    httpx.post(f"{first.api}/api/v1/topics", json={"title": "Kept", "keyword": "kept"}, trust_env=False)
    stop_vault(first)
    second = start_vault(tmp_path / "vault.db")
    titles = [t["title"] for t in httpx.get(f"{second.api}/api/v1/topics", trust_env=False).json()["topics"]]
    stop_vault(second)
    assert len(titles) == 4 and titles[-1] == "Kept"
