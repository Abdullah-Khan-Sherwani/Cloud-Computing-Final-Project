# Cloud Computing Final Project Brief

## 1. Assigned Core Task (Verbatim from PDF)

Source: [final-project-task-list-CC.pdf](materials/final-project-task-list-CC.pdf) (page 4).

> **Task 11: Network Security: VNet, DDoS Protection and Firewall**
>
> **Objective**
> Build a protected network for your Azure resources.
>
> **Instructions**
> 1 Create a Virtual Network with at least 2 subnets and NSGs controlling inbound and outbound traffic.
> 2 Enable Azure DDoS Protection on the virtual network (or document the setup if cost is a concern).
> 3 Deploy Azure Firewall and route subnet traffic through it.
> 4 Test that allowed traffic works and blocked traffic is denied.
>
> **Expected Outcome**
> Traffic is controlled at subnet and firewall level, with proof of allowed and blocked traffic.

---

## 2. Professor's Instructions (Verbatim)

> One thing to keep in mind is that people tend to miss core when going for over and above, like if over and above is really good but the core is weak so it will backfire.
> project details: max size 3. min size of 1. evaluation: for example topic is rbc storage = configure and use case to make application consuming rbc storage, media storage read write. standard evaluation is 15. UI, presenting demonstrating it, story telling is critical, evaluation goes to 20. hit industrial problem. connect with the story. if application + sentinel configured or added something important like security kelye map kardiya or like application banaya and vm pe deploy kardia, over and above, get more marks. link it with other topics = more marks. dont forget core topic though. azure only. 2 weeks complete it. if individual, task covered, evaluated probably at 17. like a bit more than standard. group = do more work get more marks. individual do one additional with depth, same value as three members with three in depth topics.

---

## 3. Reference Materials in `docs/materials/`

- [final-project-task-list-CC.pdf](materials/final-project-task-list-CC.pdf): Verbatim official 20-task list PDF.
- `docs/materials/screenshots/`: Five verbatim screenshots from a friend's planning for **Task 14** (`Containers with Docker and Azure Container Apps`), included as planning reference:
  - `01-task-14-containers-reference.jpeg`: Task 14 specification snippet from the PDF (friend's task, **not** our core task).
  - `02-task-difficulty-ranking-1-to-11.jpeg` & `03-task-difficulty-ranking-11-to-20.jpeg`: Difficulty/time ranking across all 20 tasks (Task 11 is ranked #20 / "Very hard", 3–6 hrs).
  - `04-plan-coverage-table.jpeg`: Friend's Task 14 plan coverage table.
  - `05-additional-azure-features-table.jpeg`: Additional Azure features table considered alongside the plan.

---

## 4. Resolved Planning Decisions

All open planning questions are now locked in **[architecture-plan.md](architecture-plan.md)**:

1. **Submission Mode:** Individual (`size = 1`) — Core **Task 11** + Deep Linked **Task 12 (SIEM) & Task 6 (Logic App SOAR)** + **Adapted Task 17 (Bicep IaC) & Task 18 (Cost Governance)**.
2. **Industrial Story & App:** **BlogBERT Cloud Security Edition** — a lean, Azure-only port of BlogBERT (synthetic B2B editorial workflow + private Content & Merchant-Token Vault, zero `open-seo` / OAuth / paid LLM dependencies) with zero public VM IPs.
3. **Azure Environment & Cost Plan:** Fresh `rg-blogbert-sec` (`East Asia`, single-SKU Azure Firewall `Basic`, 2× free P6 SSDs, 3 free-tier Linux VMs, documented `Az.Network` stop/start scripts); existing `IBA1` RG left untouched.
