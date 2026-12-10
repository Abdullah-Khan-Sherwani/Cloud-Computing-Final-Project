# Cloud Computing Final Project — Task 11

Azure-only university Cloud Computing final project centered on **Task 11: Network Security (VNet, DDoS Protection, and Azure Firewall)**.

## Current Status

- **Stage:** Implemented, live-deployed in `eastasia`, end-to-end verified across Core Task 11, Task 12 SIEM, Task 6 SOAR, Task 17 IaC, and Task 18 Cost Governance; rebuilt from templates on 2026-12-10 with the issue #1 enhancements (IP Groups, Key Vault secrets, TLS on `:443`, scripted app install, guardrail policies, Sentinel connectors, nightly auto-stop; [plan](docs/backlog-issue-1-plan.md)). Firewall and VMs deallocated at `$0.00/hr` idle until viva.
- **Infrastructure (Bicep IaC):** [infra/](infra/) ([infra/docs/README.md](infra/docs/README.md))
- **Application (Lean BlogBERT + Vault + SOC View):** [app/](app/) ([app/docs/README.md](app/docs/README.md))
- **Operator Scripts & Proof Runner:** [scripts/](scripts/) ([scripts/docs/README.md](scripts/docs/README.md))
- **Verification Evidence:** [docs/verification-evidence.md](docs/verification-evidence.md)
- **DDoS Design & Demo Runbook:** [docs/ddos-protection-design.md](docs/ddos-protection-design.md), [docs/demo-runbook.md](docs/demo-runbook.md)
- **Locked architecture plan:** See [docs/architecture-plan.md](docs/architecture-plan.md).
- **Agent rules:** See [AGENTS.md](AGENTS.md) (imported by [CLAUDE.md](CLAUDE.md)).
- **Project brief & rubric:** See [docs/project-brief.md](docs/project-brief.md).
- **Reference materials:** See [docs/materials/](docs/materials/).
