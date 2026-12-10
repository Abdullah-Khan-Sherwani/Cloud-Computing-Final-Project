# app/deploy/AGENTS.md

Adds to `app/AGENTS.md` for this folder. How the install works: `docs/README.md`.

- `install.sh` is the only way the app reaches a VM. `infra/app.bicep` runs it as root through a
  managed run command; never install by hand over SSH.
- POSIX `sh`, LF line endings (`.gitattributes`), idempotent: a re-run must leave the same state.
- It must work on `vm-data-01`, which has no internet: no `apt`, `pip` or downloads in the `vault` role.
- Inputs arrive as environment variables. Never pass a secret this way; secrets come from Key Vault
  at boot (`app/web/fetch-secrets.sh`).
- `APP_TGZ_B64` must stay under the `@maxLength` in `infra/app.bicep` (Linux 128 KiB per variable).
