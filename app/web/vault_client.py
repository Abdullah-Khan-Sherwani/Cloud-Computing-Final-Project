"""Vault calls over a brand-new TCP connection each time."""

import os
import time

import httpx


class VaultUnreachable(Exception):
    pass


def call_vault(method, path, body=None):
    """Return (status_code, json, latency_ms)."""
    base_url = os.environ.get("VAULT_BASE_URL", "http://10.11.2.4:5000")
    started = time.perf_counter()
    try:
        # No reuse: NSG rules are stateful, so an open flow would survive the SOAR quarantine.
        with httpx.Client(
            base_url=base_url,
            limits=httpx.Limits(max_keepalive_connections=0, max_connections=4),
            headers={"Connection": "close"},
            timeout=3.0,
            trust_env=False,
        ) as client:
            response = client.request(method, path, json=body)
            payload = response.json()
    except (httpx.HTTPError, ValueError) as error:
        raise VaultUnreachable(f"{type(error).__name__}: {error}") from error
    return response.status_code, payload, round((time.perf_counter() - started) * 1000)
