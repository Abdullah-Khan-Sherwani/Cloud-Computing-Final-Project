#!/usr/bin/env python3
"""Export a VERIFIED_REPLAY snapshot of Azure Firewall, Sentinel, and network evidence to app/web/replay-snapshot.json.

Needs the Azure CLI logged in with read access to rg-blogbert-sec / law-blogbert-sec.
External (non-RFC 1918) IP addresses are replaced with "<external-masked>" before anything is written.

Usage:
    python scripts/export_evidence.py [--hours 24]
    python scripts/export_evidence.py --self-test
"""
import argparse
import ipaddress
import json
import os
import shutil
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

RG = "rg-blogbert-sec"
WORKSPACE = "law-blogbert-sec"
OUT = Path(__file__).resolve().parent.parent / "app" / "web" / "replay-snapshot.json"
MASK = "<external-masked>"
IP_FIELDS = ("source", "destination", "SourceIp", "DestinationIp")
RFC1918 = tuple(ipaddress.ip_network(n) for n in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16"))

FIREWALL_KQL = (
    "union isfuzzy=true AZFWNetworkRule, AZFWApplicationRule, AZFWNatRule "
    "| top 50 by TimeGenerated desc "
    "| project ['time']=TimeGenerated, table=Type, "
    "action=iff(Type == 'AZFWNatRule', 'DNAT', tostring(column_ifexists('Action', ''))), "
    "rule=tostring(column_ifexists('Rule', '')), "
    "source=tostring(column_ifexists('SourceIp', '')), "
    "destination=coalesce(tostring(column_ifexists('Fqdn', '')), tostring(column_ifexists('DestinationIp', ''))), "
    "port=tostring(column_ifexists('DestinationPort', '')), "
    "protocol=tostring(column_ifexists('Protocol', ''))"
)
INCIDENT_KQL = (
    "SecurityIncident "
    "| summarize arg_max(TimeGenerated, *) by IncidentNumber "
    "| top 10 by TimeGenerated desc "
    "| project ['time']=TimeGenerated, number=IncidentNumber, title=Title, severity=Severity, status=Status"
)


def mask_ip(value):
    """Return the value unchanged if it is blank or RFC 1918, otherwise mask it."""
    if not isinstance(value, str) or not value:
        return value
    try:
        ip = ipaddress.ip_address(value)
    except ValueError:
        return value
    return value if any(ip in net for net in RFC1918) else MASK


def sanitize(row):
    return {k: (mask_ip(v) if k in IP_FIELDS else v) for k, v in row.items()}


def find_az():
    az = shutil.which("az")
    if az:
        return az
    fallback = Path.home() / ".local" / "azure-cli" / "bin" / "az.cmd"
    if fallback.exists():
        return str(fallback)
    sys.exit("Azure CLI (az) not found on PATH or ~/.local/azure-cli/bin.")


def run_az(args, required=True):
    result = subprocess.run([find_az(), *args], capture_output=True, text=True)
    if result.returncode != 0:
        if required:
            sys.exit(f"az {' '.join(args[:3])} failed: {result.stderr.strip()}")
        return None
    return result.stdout


def query_table(customer_id, kql, timespan, required=True):
    out = run_az([
        "monitor", "log-analytics", "query",
        "--workspace", customer_id,
        "--analytics-query", kql,
        "--timespan", timespan,
        "-o", "json",
    ], required=required)
    if not out:
        return []
    rows = json.loads(out) or []
    return [sanitize({k: v for k, v in r.items() if k != "TableName"}) for r in rows]


def collect_arm_incidents():
    sub_id = run_az(["account", "show", "--query", "id", "-o", "tsv"], required=False)
    if not sub_id:
        return []
    url = (
        f"https://management.azure.com/subscriptions/{sub_id.strip()}/resourceGroups/{RG}"
        f"/providers/Microsoft.OperationalInsights/workspaces/{WORKSPACE}"
        f"/providers/Microsoft.SecurityInsights/incidents?api-version=2024-03-01"
    )
    out = run_az(["rest", "--method", "get", "--url", url, "-o", "json"], required=False)
    if not out:
        return []
    items = json.loads(out).get("value", [])
    incidents = []
    for item in items:
        p = item.get("properties", {})
        incidents.append({
            "time": p.get("createdTimeUtc", ""),
            "number": p.get("incidentNumber"),
            "title": p.get("title", ""),
            "severity": p.get("severity", ""),
            "status": p.get("status", ""),
        })
    incidents.sort(key=lambda r: r.get("number") or 0, reverse=True)
    return incidents[:10]


def collect_network():
    rt_out = run_az(["network", "route-table", "show", "-g", RG, "-n", "rt-app", "-o", "json"], required=False)
    nsg_out = run_az(["network", "nsg", "show", "-g", RG, "-n", "nsg-data", "-o", "json"], required=False)
    if not rt_out or not nsg_out:
        return None
    rt = json.loads(rt_out)
    nsg = json.loads(nsg_out)
    routes = [
        {"name": r["name"], "prefix": r.get("addressPrefix"), "next_hop": r.get("nextHopIpAddress")}
        for r in rt.get("routes", [])
    ]
    quarantine_active = any(
        r.get("priority") == 110 and r.get("access") == "Deny"
        for r in nsg.get("securityRules", [])
    )
    return {"routes": routes, "quarantine_active": quarantine_active}


def self_test():
    assert mask_ip("10.11.1.4") == "10.11.1.4"
    assert mask_ip("192.168.7.9") == "192.168.7.9"
    assert mask_ip("203.0.113.7") == MASK
    assert mask_ip("8.8.8.8") == MASK
    assert mask_ip("") == ""
    assert mask_ip(None) is None
    assert mask_ip("not-an-ip") == "not-an-ip"
    assert sanitize({"source": "203.0.113.7", "rule": "x"}) == {"source": MASK, "rule": "x"}
    print("self-test ok")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--hours", type=int, default=24, help="look-back window in hours (default 24)")
    parser.add_argument("--self-test", action="store_true", help="run the masking checks and exit")
    args = parser.parse_args()
    if args.self_test:
        self_test()
        return

    customer_id = run_az([
        "monitor", "log-analytics", "workspace", "show",
        "--resource-group", RG, "--workspace-name", WORKSPACE,
        "--query", "customerId", "-o", "tsv",
    ]).strip()
    timespan = f"PT{args.hours}H"
    firewall_logs = query_table(customer_id, FIREWALL_KQL, timespan, required=True)
    incidents = query_table(customer_id, INCIDENT_KQL, timespan, required=False) or collect_arm_incidents()
    network = collect_network()

    snapshot = {
        "status": "captured",
        "captured_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "source": f"Azure Log Analytics ({WORKSPACE}, {args.hours}h window, external IPs masked)",
        "firewall_logs": firewall_logs,
        "incidents": incidents,
        "network": network,
    }
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(snapshot, indent=2) + "\n", encoding="utf-8")
    print(f"wrote {OUT} (firewall_logs={len(firewall_logs)}, incidents={len(incidents)})")


if __name__ == "__main__":
    main()
