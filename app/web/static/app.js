"use strict";
const $ = (id) => document.getElementById(id);
let operatorToken = ""; // memory only: a reload locks the workspace

function el(tag, text, className) {
  const node = document.createElement(tag);
  node.textContent = text ?? "";
  if (className) node.className = className;
  return node;
}

async function api(path, body) {
  const options = body === undefined ? {} : {
    method: "POST",
    headers: { "Content-Type": "application/json", "X-Operator-Token": operatorToken },
    body: JSON.stringify(body),
  };
  const response = await fetch(path, options);
  const data = await response.json();
  if (path.startsWith("/api/v1/")) {
    if (response.status === 503) $("quarantine-detail").textContent = `${data.detail}. ${data.hint}`;
    // A 401 never reaches the vault, so it says nothing about quarantine.
    if (response.status !== 401) $("quarantine").hidden = response.status !== 503;
  }
  if (!response.ok) throw new Error(`${response.status} ${data.detail || data.error}`);
  return { data, latency: response.headers.get("X-Vault-Latency-Ms") };
}

async function loadTopics() {
  try {
    const [{ data, latency }, { data: status }] = await Promise.all([
      api("/api/v1/topics"), api("/api/v1/vault/status"),
    ]);
    $("vault-line").textContent = `Vault ok: ${status.topics_count} topics, ${status.approved_count} approved, `
      + `${status.token_vault_mode} tokens, hop ${latency} ms`;
    $("topics").replaceChildren(...data.topics.map(topicCard));
  } catch (error) {
    $("vault-line").textContent = `Vault unavailable: ${error.message}`;
  }
}

function topicCard(topic) {
  const card = el("article");
  const draft = el("textarea", topic.draft);
  draft.maxLength = 8000;
  draft.setAttribute("aria-label", `Draft for ${topic.title}`);
  const state = topic.approved_at ? `approved ${topic.approved_at}` : topic.status;
  const button = el("button", "Approve / Save");
  button.type = "button";
  button.disabled = !operatorToken;
  button.onclick = () => save("/api/v1/approve", { id: topic.id, draft: draft.value }, button);
  card.append(el("h3", topic.title), el("p", `Keyword: ${topic.keyword} · ${state}`, "muted"), draft, button);
  return card;
}

async function save(path, body, button) {
  const result = $("action-result");
  button.disabled = true;
  result.textContent = "Saving…";
  try {
    const { data, latency } = await api(path, body);
    result.textContent = `Saved topic #${data.id} (vault hop ${latency} ms)`;
    await loadTopics();
    return true;
  } catch (error) {
    result.textContent = `Save failed: ${error.message}`;
    return false;
  } finally {
    button.disabled = !operatorToken;
  }
}

$("unlock").onsubmit = (event) => {
  event.preventDefault();
  operatorToken = $("token").value;
  $("token").value = "";
  $("unlock-state").textContent = "Token held in memory (verified by the server on each save)";
  document.querySelectorAll("#create button, #topics button").forEach((b) => { b.disabled = false; });
};

$("create").onsubmit = async (event) => {
  event.preventDefault();
  const form = event.target;
  if (await save("/api/v1/topics", Object.fromEntries(new FormData(form)), form.querySelector("button"))) form.reset();
};

function rows(id, items, columns, empty) {
  const body = $(id);
  body.replaceChildren(...(items || []).map((item) => {
    const row = el("tr", "", item.action === "Deny" ? "deny" : "");
    row.append(...columns.map((column) => el("td", item[column])));
    return row;
  }));
  if (!body.children.length) {
    const cell = el("td", empty, "muted");
    cell.colSpan = body.parentElement.tHead.rows[0].cells.length;
    body.append(el("tr"));
    body.firstChild.append(cell);
  }
}

async function loadTelemetry() {
  try {
    const { data } = await api("/api/soc/telemetry");
    const live = data.mode === "live";
    const captured = data.status === "captured";
    const replayLabel = captured ? "VERIFIED REPLAY" : "REPLAY: NOT YET CAPTURED";
    $("mode-pill").textContent = live ? "LIVE AZURE TELEMETRY" : replayLabel;
    $("mode-pill").className = `pill ${live ? "live" : "replay"}`;
    $("replay-banner").hidden = live;
    $("replay-banner").textContent = `VERIFIED_REPLAY mode. `
      + (captured ? `Captured ${data.captured_at} from ${data.source}.` : "No live capture has been recorded yet.")
      + (data.fallback_reason ? ` Live query failed (${data.fallback_reason}).` : "");
    $("capture").textContent = `Source: ${data.source}. Captured: ${data.captured_at || "never"}`;
    rows("logs", data.firewall_logs,
      ["time", "table", "action", "rule", "source", "destination", "port", "mitre"], "No firewall rows");
    rows("incidents", data.incidents, ["time", "number", "title", "severity", "status"],
      data.incidents ? "No incidents" : "Incident data unavailable");
    $("quarantine-state").textContent = !data.network ? "nsg-data state unavailable"
      : data.network.quarantine_active ? "nsg-data Priority 110 quarantine: ACTIVE" : "nsg-data Priority 110 quarantine: not present";
  } catch (error) {
    $("mode-pill").textContent = "TELEMETRY UNAVAILABLE";
  }
}

document.querySelectorAll("nav button").forEach((button) => {
  button.onclick = () => {
    document.querySelectorAll("nav button").forEach((other) => {
      other.setAttribute("aria-pressed", String(other === button));
      $(other.dataset.tab).hidden = other !== button;
    });
    if (button.dataset.tab === "soc") loadTelemetry();
  };
});
$("refresh").onclick = loadTelemetry;
$("create").querySelector("button").disabled = true;
loadTopics();
loadTelemetry();
