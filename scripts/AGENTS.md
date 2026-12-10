# AGENTS.md — `scripts/`

Scoped rules for `scripts/`, extending the root `AGENTS.md`. Usage for each script is in
[docs/README.md](docs/README.md).

## Purpose
Operator scripts for the Task 11 demo: start and stop the billable firewall and VMs, check usage,
run phased Bicep deployments, store the Key Vault secrets, lift the SOAR quarantine, tear down for the recreate proof, export
evidence, and prove allowed vs. denied traffic. Nothing here is application code.

## Hard rules
- **Names are contract.** Every resource name, port, rule name and tag comes from
  `Interface Contract v1.0`. Change a name only in `blogbert-common.ps1` (PowerShell) or the
  constants block at the top of the script (bash, Python, lift-quarantine), never in one call site.
- **Cost-safety scripts stay strict.** `stop-demo.ps1`, `check-usage.ps1`, `teardown.ps1` and
  `lift-quarantine.ps1` verify every write with a fresh read and throw on mismatch. Never report
  success from a write alone.
- **Destructive actions need an explicit flag.** `teardown.ps1` needs `-ConfirmDestroy`;
  `verify-traffic.sh --mode attack` needs `--confirm-armed`. Keep it that way.
- **Never touch protected resources.** Never delete or modify `NetworkWatcher_eastasia`,
  `NetworkWatcherRG`, `rg-blogbert-gov`, or `IBA1`. Only `fl-blogbert-vnet` is removed from the watcher.
- **IP groups always keep the RFC 5737 sentinel `198.51.100.254/32`.** `Set-BlogbertIpGroup` refuses
  lists without it. Never write an empty IP group.
- **No secrets in scripts.** Tokens and keys come from environment variables or local key files
  outside git. Never print a key, token or subscription ID. `deploy.ps1` sends only the public key's
  type and base64 part.
- **Subscription is explicit.** PowerShell scripts call `Connect-Blogbert` (`Set-AzContext`). Azure CLI
  scripts call `az account set`. Never rely on the ambient default.

## Conventions
- PowerShell 5.1 compatible (`#Requires` not needed). Use `[CmdletBinding()]`, comment-based help,
  and `Write-Host` for receipts. Each `.ps1` dot-sources `blogbert-common.ps1`.
- Use `curl.exe -H "Connection: close"` for HTTP checks that must use a fresh socket. PowerShell's
  `Invoke-WebRequest` pools connections.
- Avoid `2>$null` or `2>&1` on native commands in PowerShell. Check `$LASTEXITCODE` instead.
- `verify-traffic.sh` must run on Git Bash (presenter laptop) and Ubuntu (VMs). Stick to POSIX-friendly
  bash with `timeout`, `curl`, `awk`.
- `export_evidence.py` uses only the standard library and the Azure CLI. It has `--self-test` for the
  masking rules. Run it after any change to masking.

## Workers do not deploy
Local validation only: PowerShell AST parse (zero errors), `python -m py_compile`, `bash -n`, and
`--self-test` / `--help` paths. Do not run `deploy.ps1`, `start-demo.ps1`, `stop-demo.ps1`,
`lift-quarantine.ps1`, `teardown.ps1` or `check-usage.ps1 -AutoStopIfIdle` against Azure. Those are
operator actions for the presenter.

## Folder layout
- `blogbert-common.ps1` — shared constants and helpers (dot-sourced).
- `*.ps1` — one operator task each. `*.py`, `*.sh` — evidence export and traffic proof.
- `docs/README.md` — the usage guide. Keep it in step with any change to parameters.
- Design and demo material live in root `docs/` (`ddos-protection-design.md`, `demo-runbook.md`).

## Maintenance
- Update `docs/README.md` in the same change that adds, renames or changes a parameter.
- Keep this file under 100 lines. Put script-specific detail in the script's own comment-based help.
