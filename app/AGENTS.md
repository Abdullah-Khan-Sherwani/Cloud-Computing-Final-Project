# app/AGENTS.md

Adds to the root `AGENTS.md` for this folder. How to run and test: `docs/README.md`.

## Layout
- `vault/`: private content service for `vm-data-01`.
- `web/`: FastAPI app, static UI, Nginx and systemd config for `vm-app-01`.
- `tests/`: pytest suite for both.

## Rules
- `vault/` is Python 3.12 stdlib only: `vm-data-01` has no internet and no pip.
- Vault calls go through `web/vault_client.py`, one new TCP connection per call. Never pool:
  the NSG quarantine only blocks new flows.
- Every write route depends on `require_operator`. The SOC view stays read-only: no routes or
  buttons that change Azure or generate attack traffic.
- Everything leaving `/api/soc/telemetry` passes through `mask()`; never return exception messages there.
- UI: no Node, no build step, no CDN. Render data with `textContent`, never `innerHTML`.
- The operator token is held in memory only (no `localStorage`).
- Data is synthetic. No real credentials, merchant data, paid calls or publishing.
