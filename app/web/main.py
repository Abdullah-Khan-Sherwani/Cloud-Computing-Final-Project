"""BlogBERT Cloud Security Edition web app."""

import hmac
import os
from pathlib import Path

from fastapi import Body, Depends, FastAPI, Header, HTTPException
from fastapi.responses import FileResponse, JSONResponse
from fastapi.staticfiles import StaticFiles

from .telemetry import configured_mode, get_telemetry
from .vault_client import VaultUnreachable, call_vault

STATIC = Path(__file__).with_name("static")
REQUIRED_FLAGS = {
    "BLOGBERT_PAID_PRODUCT_ENABLED": "0",
    "BLOGBERT_PUBLISH_ENABLED": "0",
    "BLOGBERT_ENV": "azure-demo",
}


def check_safety_flags():
    """Refuse to run with paid, publishing or non-demo settings."""
    wrong = [name for name, value in REQUIRED_FLAGS.items() if os.environ.get(name, value) != value]
    if wrong:
        raise RuntimeError(f"unsafe configuration for the demo: {', '.join(wrong)}")


check_safety_flags()
app = FastAPI(title="BlogBERT Cloud Security Edition", docs_url=None, redoc_url=None, openapi_url=None)
app.mount("/static", StaticFiles(directory=STATIC), name="static")


def require_operator(x_operator_token: str = Header(""), authorization: str = Header("")):
    expected = os.environ.get("BLOGBERT_OPERATOR_TOKEN", "")
    scheme, _, bearer = authorization.partition(" ")
    supplied = x_operator_token or (bearer if scheme.lower() == "bearer" else "")
    if not expected or not hmac.compare_digest(supplied.encode(), expected.encode()):
        raise HTTPException(401, "valid operator token required")


def proxy(method, path, body=None):
    status, payload, latency_ms = call_vault(method, path, body)
    return JSONResponse(payload, status, headers={"X-Vault-Latency-Ms": str(latency_ms)})


@app.exception_handler(VaultUnreachable)
def vault_unreachable(_, error):
    return JSONResponse(
        {"error": "vault_unreachable_or_quarantined", "detail": str(error),
         "hint": "Check nsg-data Priority 110 Deny-SOAR-Vault-CircuitBreaker"},
        503,
    )


@app.get("/")
def index():
    return FileResponse(STATIC / "index.html")


@app.get("/health")
def health():
    return {"status": "ok", "service": "blogbert-web", "mode": configured_mode()}


@app.get("/partner/status")
def partner_status():
    return {"status": "ok", "channel": "partner-dnat-8443"}


@app.get("/api/v1/topics")
def topics():
    return proxy("GET", "/api/v1/topics")


@app.get("/api/v1/vault/status")
def vault_status():
    return proxy("GET", "/api/v1/vault/status")


@app.post("/api/v1/topics", dependencies=[Depends(require_operator)])
def create_topic(body: dict = Body(...)):
    return proxy("POST", "/api/v1/topics", body)


@app.post("/api/v1/approve", dependencies=[Depends(require_operator)])
def approve(body: dict = Body(...)):
    return proxy("POST", "/api/v1/approve", body)


@app.get("/api/soc/telemetry")
def soc_telemetry():
    return get_telemetry()
