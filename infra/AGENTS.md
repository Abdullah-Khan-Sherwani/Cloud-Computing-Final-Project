# infra/AGENTS.md

Scoped rules for `infra/`, extending the root `AGENTS.md`. Deploy order and diagram: `docs/README.md`.

- **No deployments without an approved plan.** Validate locally: `az bicep build --file <file>` for
  every `.bicep`, with zero warnings.
- **Names, CIDRs, ports, rule names and tags are an interface.** The app, scripts and Sentinel
  queries depend on them; change them everywhere at once or not at all.
- **One owner per resource.** The VNet lives in `modules/vnetAndFwSubnets.bicep`. Never add a
  `subnets` property to it: subnets are child resources so a redeploy keeps the others.
- **Shared values** (tags, workspace and VM names, role GUIDs, governance names) live in
  `modules/shared.bicep`. Alert emails are personal data: `deploy.ps1` passes them from
  `BLOGBERT_ALERT_EMAILS` (environment or git-ignored `.env`); never put them in a template.
- **Secrets flow:** `main.bicep` creates the vault (RBAC, network ACL: firewall egress + operator IP);
  `scripts/set-vault-secrets.ps1` writes the token and creates the certificate; `app.bicep` installs
  `app/` by run command; vm-app-01 reads both at boot with its managed identity.
- **Role assignment names** are `guid(scope, principalId, role)`; runtime principals reach them
  through the `modules/*Access.bicep` modules.
- **Never create or delete** `NetworkWatcherRG` or `NetworkWatcher_eastasia`; never touch `IBA1`.
- **No secrets, subscription IDs, IPs of real people or keys** in templates or parameter files.
- Every taggable resource gets `tags` (the Phase 3 policy denies resources without `project`).
