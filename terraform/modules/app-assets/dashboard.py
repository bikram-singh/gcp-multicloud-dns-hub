#!/usr/bin/env python3
"""One-URL dashboard for the multi-cloud DNS lab. Runs on a VM in the GCP hub network.

For each environment it does what any application would do: it asks the resolver for a NAME
(app.<env>.<domain>), then opens that name over HTTP. The VM's resolver is the hub's Cloud DNS,
so every lookup goes through the hub, and the hub decides who owns the name. The page shows
the answer, the real machine behind it, and how the hub got the answer.

Standard library only. The only program it starts is `dig`, with a fixed argument list (no shell),
and only for names that end in one of the four lab domains.
"""
import argparse
import json
import os
import re
import subprocess
import time
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from http.server import ThreadingHTTPServer

import node_app

ENVS = [
    {
        "key": "gcp",
        "label": "GCP",
        "how": "Answered by the hub itself, from its private zone {gcp}. No forwarding needed.",
    },
    {
        "key": "aws",
        "label": "AWS",
        "how": "The hub forwarded {aws} to the AWS DNS server (BIND9) over the VPN, and passed its answer back.",
    },
    {
        "key": "azure",
        "label": "Azure",
        "how": "The hub forwarded {azure} to the Azure DNS server (BIND9) over the VPN, and passed its answer back.",
    },
    {
        "key": "onprem",
        "label": "On-prem",
        "how": "The hub forwarded {onprem} to the on-prem DNS server (BIND9) over the VPN, through a small lab-only proxy VM.",
    },
]

NAME_RE = re.compile(r"^[a-z0-9_]([a-z0-9_-]{0,61}[a-z0-9_])?(\.[a-z0-9_]([a-z0-9_-]{0,61}[a-z0-9_])?)*$")


def parse_dig(text):
    status = re.search(r"status: (\w+)", text)
    ms = re.search(r"Query time: (\d+) msec", text)
    server = re.search(r"SERVER: ([0-9a-fA-F:.]+)#", text)
    answers, ttl = [], None
    for line in text.splitlines():
        if line.startswith(";"):
            continue
        parts = line.split()
        if len(parts) >= 5 and parts[2] == "IN" and parts[3] in ("A", "AAAA", "CNAME"):
            answers.append(parts[4])
            if parts[1].isdigit():
                ttl = int(parts[1])
    return {
        "status": status.group(1) if status else "TIMEOUT",
        "answers": answers,
        "ttl": ttl,
        "ms": int(ms.group(1)) if ms else None,
        "server": server.group(1) if server else "",
    }


def dig(name):
    t0 = time.time()
    try:
        out = subprocess.run(
            ["dig", "+tries=1", "+time=3", "+noall", "+comments", "+answer", "+stats", name, "A"],
            capture_output=True,
            text=True,
            timeout=8,
        ).stdout
        result = parse_dig(out)
    except Exception:
        result = {"status": "TIMEOUT", "answers": [], "ttl": None, "ms": None, "server": ""}
    if result["ms"] is None:
        result["ms"] = round((time.time() - t0) * 1000)
    return result


def fetch_info(name):
    t0 = time.time()
    try:
        opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
        with opener.open("http://%s/info" % name, timeout=4) as resp:
            body = json.loads(resp.read().decode("utf-8", "replace"))
        return {"ok": True, "ms": round((time.time() - t0) * 1000), "info": body}
    except Exception as exc:
        return {"ok": False, "ms": round((time.time() - t0) * 1000), "error": type(exc).__name__}


class Dash(node_app.NodeHandler):
    domain = ""
    enabled = []
    html_page = ""

    def zone(self, key):
        return "%s.%s" % (key, self.domain)

    def check_env(self, env):
        key = env["key"]
        name = "app.%s" % self.zone(key)
        base = {
            "key": key,
            "label": env["label"],
            "name": name,
            "how": env["how"].format(**{k: self.zone(k) for k in ("gcp", "aws", "azure", "onprem")}),
        }
        if key not in self.enabled:
            base["state"] = "not_deployed"
            return base
        d = dig(name)
        base["dns"] = d
        if d["status"] != "NOERROR" or not d["answers"]:
            base["state"] = "dns_failed"
            return base
        h = fetch_info(name)
        base["http"] = h
        base["state"] = "ok" if h["ok"] else "unreachable"
        return base

    def api_check(self):
        with ThreadPoolExecutor(max_workers=4) as pool:
            results = list(pool.map(self.check_env, ENVS))
        ok = sum(1 for r in results if r["state"] == "ok")
        total = sum(1 for r in results if r["state"] != "not_deployed")
        return {
            "domain": self.domain,
            "checked_at": time.strftime("%H:%M:%S", time.gmtime()) + " UTC",
            "reachable": ok,
            "total": total,
            "dashboard": node_app.info(self.cfg),
            "results": results,
        }

    def api_lookup(self, raw):
        name = raw.strip().lower().rstrip(".")
        if len(name) > 253 or not NAME_RE.match(name):
            return 400, {"error": "That does not look like a valid DNS name."}
        owner = None
        for env in ENVS:
            if name.endswith("." + self.zone(env["key"])):
                owner = env
        if owner is None:
            return 400, {
                "error": "Try a name under one of: "
                + ", ".join(self.zone(e["key"]) for e in ENVS)
                + "."
            }
        d = dig(name)
        label = owner["label"]
        if d["status"] == "TIMEOUT":
            why = "No answer within 3 seconds. The path to %s (VPN or BGP) may be down, so the hub could not reach its DNS server." % label
        elif d["status"] == "NXDOMAIN":
            if owner["key"] == "gcp":
                why = "The hub's own private zone says this name does not exist."
            else:
                why = "The hub forwarded the question to the %s DNS server, which said this name does not exist. Getting any answer, even a no, proves the forwarding path works." % label
        elif d["answers"]:
            if owner["key"] == "gcp":
                why = "Answered by the hub's own private zone."
            else:
                why = "Answered by the %s DNS server, reached through the hub." % label
        else:
            why = "The name exists but has no A record."
        return 200, {"name": name, "owner": owner["key"], "label": label, "dns": d, "why": why}

    def do_GET(self):
        parsed = urllib.parse.urlparse(self.path)
        if parsed.path in ("/", "/index.html"):
            self.send(200, self.html_page, "text/html; charset=utf-8")
        elif parsed.path == "/api/check":
            self.send(200, json.dumps(self.api_check()), "application/json")
        elif parsed.path == "/api/lookup":
            q = urllib.parse.parse_qs(parsed.query).get("name", [""])[0]
            code, body = self.api_lookup(q)
            self.send(code, json.dumps(body), "application/json")
        else:
            super().do_GET()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--domain", required=True)
    ap.add_argument("--vm-name", required=True)
    ap.add_argument("--envs", default="gcp,aws,azure,onprem", help="environments deployed in this lab")
    ap.add_argument("--bind", default="0.0.0.0")
    ap.add_argument("--port", type=int, default=80)
    a = ap.parse_args()
    here = os.path.dirname(os.path.abspath(__file__))
    with open(os.path.join(here, "dashboard.html"), encoding="utf-8") as f:
        Dash.html_page = f.read()
    Dash.domain = a.domain
    Dash.enabled = [e.strip() for e in a.envs.split(",") if e.strip()]
    cfg = {
        "cloud": "gcp",
        "label": "GCP",
        "vm": a.vm_name,
        "role": "Dashboard and the GCP app page",
        "note": "Asks the Cloud DNS hub for each name, then opens the page behind it.",
    }
    node_app.serve(cfg, a.bind, a.port, Dash)


if __name__ == "__main__":
    main()
