# infra/AGENTS.md

Scoped rules for `infra/`, extending the root `AGENTS.md`. Deploy order and diagram: `docs/README.md`.

- **No deployments without an approved plan.** Validate locally: `az bicep build --file <file>` for
  every `.bicep`, with zero warnings.
- **Names, CIDRs, ports, rule names and tags are an interface.** The app, scripts and Sentinel
  queries depend on them; change them everywhere at once or not at all.
- **One owner per resource.** The VNet lives in `modules/vnetAndFwSubnets.bicep`. Never add a
  `subnets` property to it: subnets are child resources so a redeploy keeps the others.
- **Shared values** (tags, alert emails, governance names) live in `modules/shared.bicep`.
- **Never create or delete** `NetworkWatcherRG` or `NetworkWatcher_eastasia`; never touch `IBA1`.
- **No secrets, subscription IDs, IPs of real people or keys** in templates or parameter files.
- Every taggable resource gets `tags` (the Phase 3 policy denies resources without `project`).
