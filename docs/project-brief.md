# Cloud Computing Final Project Brief

## 1. Assigned Core Task — Task 11: Network Security (VNet, DDoS Protection and Firewall)

Source: [final-project-task-list-CC.pdf](materials/final-project-task-list-CC.pdf) (page 4).

- **Objective:** Build a protected network for your Azure resources.
- **Instructions:**
  1. Create a Virtual Network with at least 2 subnets and NSGs controlling inbound and outbound traffic.
  2. Enable Azure DDoS Protection on the virtual network (or document the setup if cost is a concern).
  3. Deploy Azure Firewall and route subnet traffic through it.
  4. Test that allowed traffic works and blocked traffic is denied.
- **Expected Outcome:** Traffic is controlled at subnet and firewall level, with proof of allowed and blocked traffic.

---

## 2. Professor's Instructions & Evaluation Rubric

- **Cloud platform:** Azure only.
- **Timeline:** 2 weeks to complete.
- **Team size:** Min 1, max 3.
  - Individual submission with the core task covered is evaluated around **17**.
  - To match the value of a 3-member group (3 in-depth topics), an individual should add **one additional topic in depth** (linked cleanly with the core task).
  - Groups are expected to do more work across linked topics for higher marks.
- **Grading scale & key differentiators:**
  - **Standard evaluation (15):** Core topic configured and working with a basic use case.
  - **Over-and-above / up to 20:**
    - Solve a real **industrial problem** and connect the technical architecture to a clear **story**.
    - **UI, presentation, live demonstration, and storytelling** are critical to reach 20.
    - Link the core topic with **other Azure topics** or an application (e.g., deploying an app on a VM behind the protected network, configuring Microsoft Sentinel / security monitoring, or mapping security controls cleanly).
- **Critical warning:** Do **not** let the core topic (Task 11) be weak while chasing over-and-above features—if the core is weak, over-and-above backfires.

---

## 3. Reference Materials in `docs/materials/`

- [final-project-task-list-CC.pdf](materials/final-project-task-list-CC.pdf): Official 20-task list for the Cloud Computing final project.
- `docs/materials/screenshots/`: Five screenshots from a friend's planning for **Task 14** (`Containers with Docker and Azure Container Apps`), kept as planning reference:
  - `01-task-14-containers-reference.jpeg`: Task 14 specification snippet from the PDF (friend's task, **not** our core task).
  - `02-task-difficulty-ranking-1-to-11.jpeg` & `03-task-difficulty-ranking-11-to-20.jpeg`: ChatGPT difficulty/time ranking across all 20 tasks. Note: **Task 11** is ranked #20 ("Very hard", 3–6 hrs) due to networking complexity, traffic routing, firewall testing, and potential DDoS/Firewall costs.
  - `04-plan-coverage-table.jpeg`: Friend's Task 14 plan coverage table (Docker, Container Apps, scaling, traffic splitting, Bicep, Azure Monitor, Log Analytics, DB, load testing, vulnerability scanning).
  - `05-additional-azure-features-table.jpeg`: Candidate add-on Azure services table (Entra ID / Managed Identity, Key Vault, Service Bus, Container Apps Jobs, Blob Storage, Azure RBAC, Cost Management, Application Insights, Virtual Network).

---

## 4. Open Planning Questions for the Planning Agent

1. Confirm whether this will remain an **individual** submission (core Task 11 + 1 deep linked topic) or a **group** submission (up to 3).
2. Choose the **industrial problem & narrative** that makes Task 11 (VNet, subnets, NSGs, Azure Firewall routing, DDoS Protection) central rather than incidental.
3. Choose the **high-impact linked topic + UI/demo surface** (e.g., Task 12 Security Monitoring / Sentinel + live traffic/security dashboard, or an app on VNet subnets demonstrating allowed vs. blocked traffic and firewall/NSG logs) while keeping Azure student-subscription costs safe (note Task 11 Instruction 2 allows documenting Azure DDoS Protection setup if cost is prohibitive, and Azure Firewall pricing should be budgeted/deallocated after demos).
