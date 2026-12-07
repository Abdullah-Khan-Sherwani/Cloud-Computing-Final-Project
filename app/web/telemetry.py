"""Read-only SOC telemetry: live Azure queries, or the dated replay snapshot."""

import ipaddress
import json
import logging
import os
import re
import time
from datetime import datetime, timedelta, timezone
from functools import lru_cache
from pathlib import Path

import httpx

SNAPSHOT_PATH = Path(__file__).with_name("replay-snapshot.json")
CACHE_SECONDS = 30  # public endpoint: don't turn every page view into a Log Analytics query
MITRE = {
    "deny-raw-db-bypass": "T1210",
    "deny-exfil-fqdns": "T1041",
    "deny-data-all-routed-egress": "T1041",
    "deny-insecure-protos": "T1021",
}
FIREWALL_KQL = """
union isfuzzy=true AZFWNetworkRule, AZFWApplicationRule, AZFWNatRule
| top 50 by TimeGenerated desc
| project ['time']=TimeGenerated, table=Type,
    action=iff(Type == "AZFWNatRule", "DNAT", tostring(column_ifexists("Action", ""))),
    rule=tostring(column_ifexists("Rule", "")),
    source=tostring(column_ifexists("SourceIp", "")),
    destination=coalesce(tostring(column_ifexists("Fqdn", "")), tostring(column_ifexists("DestinationIp", ""))),
    port=tostring(column_ifexists("DestinationPort", "")),
    protocol=tostring(column_ifexists("Protocol", ""))
"""
INCIDENT_KQL = """
SecurityIncident
| summarize arg_max(TimeGenerated, *) by IncidentNumber
| top 10 by TimeGenerated desc
| project ['time']=TimeGenerated, number=IncidentNumber, title=Title, severity=Severity, status=Status
"""
IPV4 = re.compile(r"(?<![\d.])(\d{1,3})\.(\d{1,3})\.\d{1,3}\.\d{1,3}(?![\d.])")
PRIVATE = [ipaddress.ip_network(n) for n in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "0.0.0.0/32")]

log = logging.getLogger(__name__)
_cache = {"at": 0.0, "data": None}


def configured_mode():
    return "live" if os.environ.get("BLOGBERT_MODE") == "live" else "replay"


def _mask_ip(match):
    try:
        address = ipaddress.ip_address(match.group(0))
    except ValueError:
        return match.group(0)
    return match.group(0) if any(address in net for net in PRIVATE) else f"{match[1]}.{match[2]}.x.x"


def mask(value):
    """Mask the last two octets of every public IPv4 anywhere in the structure."""
    if isinstance(value, str):
        return IPV4.sub(_mask_ip, value)
    if isinstance(value, list):
        return [mask(item) for item in value]
    if isinstance(value, dict):
        return {key: mask(item) for key, item in value.items()}
    return value


@lru_cache(maxsize=1)
def _credential():
    from azure.identity import DefaultAzureCredential  # lazy: replay mode needs no Azure SDK

    return DefaultAzureCredential()


def _query(kql):
    from azure.monitor.query import LogsQueryClient, LogsQueryStatus

    with LogsQueryClient(
        _credential(), endpoint="https://api.loganalytics.azure.com", audience="https://api.loganalytics.io",
        retry_total=0, connection_timeout=5, read_timeout=10,
    ) as client:
        result = client.query_workspace(os.environ["LOG_ANALYTICS_WORKSPACE_ID"], kql, timespan=timedelta(days=1))
    if result.status != LogsQueryStatus.SUCCESS:
        raise RuntimeError("partial Log Analytics result")
    table = result.tables[0]
    return [
        {col: val.isoformat() if isinstance(val, datetime) else val for col, val in zip(table.columns, row)}
        for row in table.rows
    ]


def _arm(resource):
    token = _credential().get_token("https://management.azure.com/.default").token
    url = (f"https://management.azure.com/subscriptions/{os.environ['AZURE_SUBSCRIPTION_ID']}/resourceGroups/"
           f"{os.environ.get('AZURE_RESOURCE_GROUP', 'rg-blogbert-sec')}/providers/Microsoft.Network/{resource}")
    response = httpx.get(url, params={"api-version": "2024-05-01"},
                         headers={"Authorization": f"Bearer {token}"}, timeout=5.0)
    response.raise_for_status()
    return response.json()["properties"]


def _network():
    routes = _arm("routeTables/rt-app")["routes"]
    rules = _arm("networkSecurityGroups/nsg-data")["securityRules"]
    return {
        "routes": [
            {"name": r["name"], "prefix": r["properties"].get("addressPrefix"),
             "next_hop": r["properties"].get("nextHopIpAddress")}
            for r in routes
        ],
        "quarantine_active": any(
            r["properties"]["priority"] == 110 and r["properties"]["access"] == "Deny" for r in rules
        ),
    }


def _optional(label, fetch):
    """Sentinel and ARM may not exist yet; firewall rows are still worth showing."""
    try:
        return fetch()
    except Exception:
        log.warning("live %s unavailable", label, exc_info=True)
        return None


def collect_live():
    return {
        "status": "captured",
        "captured_at": datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z"),
        "source": "Azure Log Analytics + ARM",
        "firewall_logs": _query(FIREWALL_KQL),
        "incidents": _optional("incidents", lambda: _query(INCIDENT_KQL)),
        "network": _optional("network state", _network),
    }


def _decorate(mode, data, fallback_reason=None):
    logs = [{**row, "mitre": MITRE.get(row.get("rule"))} for row in data.get("firewall_logs") or []]
    return mask({**data, "firewall_logs": logs, "mode": mode, "fallback_reason": fallback_reason})


def _live_or_replay():
    reason = None
    if configured_mode() == "live":
        try:
            return _decorate("live", collect_live())
        except Exception as error:
            log.warning("live telemetry failed, serving replay", exc_info=True)
            reason = type(error).__name__  # the message can carry tenant or workspace IDs
    return _decorate("VERIFIED_REPLAY", json.loads(SNAPSHOT_PATH.read_text(encoding="utf-8")), reason)


def get_telemetry():
    if not _cache["data"] or time.monotonic() - _cache["at"] >= CACHE_SECONDS:
        _cache.update(data=_live_or_replay(), at=time.monotonic())
    return _cache["data"]
