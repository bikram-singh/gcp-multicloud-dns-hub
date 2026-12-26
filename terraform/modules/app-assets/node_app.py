#!/usr/bin/env python3
"""Tiny web page for one environment of the multi-cloud DNS lab.

It runs next to the BIND9 DNS server in AWS, Azure and the simulated on-prem, and on the
dashboard VM in GCP. The dashboard opens http://app.<env>.<domain>/info by NAME, so a
successful answer proves two things: the name was resolved through the Cloud DNS hub, and
a real machine in that environment answered.

Standard library only. Nothing here changes the machine or reads anything private.
"""
import argparse
import html
import json
import socket
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

_cache = {"at": 0.0, "data": {}}


def _http(url, headers=None, method="GET"):
    req = urllib.request.Request(url, headers=headers or {}, method=method)
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with opener.open(req, timeout=1.5) as resp:
        return resp.read().decode("utf-8", "replace")


def cloud_facts(cloud):
    """Ask the cloud's own metadata service who this machine is. Returns {} on any problem."""
    try:
        if cloud == "aws":
            base = "http://169.254.169.254/latest/"
            token = _http(base + "api/token", {"X-aws-ec2-metadata-token-ttl-seconds": "60"}, "PUT")
            hdr = {"X-aws-ec2-metadata-token": token}

            def get(path):
                return _http(base + "meta-data/" + path, hdr).strip()

            return {
                "id": get("instance-id"),
                "type": get("instance-type"),
                "location": get("placement/availability-zone"),
                "private_ip": get("local-ipv4"),
            }
        if cloud == "azure":
            raw = _http("http://169.254.169.254/metadata/instance?api-version=2021-02-01", {"Metadata": "true"})
            data = json.loads(raw)
            comp = data.get("compute", {})
            nic = (data.get("network", {}).get("interface") or [{}])[0]
            ips = nic.get("ipv4", {}).get("ipAddress") or [{}]
            return {
                "id": comp.get("vmId", ""),
                "type": comp.get("vmSize", ""),
                "location": comp.get("location", ""),
                "private_ip": ips[0].get("privateIpAddress", ""),
            }
        if cloud == "gcp":
            raw = _http(
                "http://169.254.169.254/computeMetadata/v1/instance/?recursive=true",
                {"Metadata-Flavor": "Google"},
            )
            data = json.loads(raw)
            nics = data.get("networkInterfaces") or [{}]
            return {
                "id": str(data.get("id", "")),
                "type": str(data.get("machineType", "")).split("/")[-1],
                "location": str(data.get("zone", "")).split("/")[-1],
                "private_ip": nics[0].get("ip", ""),
            }
    except Exception:
        return {}
    return {}


def vm_uptime_seconds():
    try:
        with open("/proc/uptime") as f:
            return int(float(f.read().split()[0]))
    except Exception:
        return 0


def info(cfg):
    now = time.time()
    if not _cache["data"] or now - _cache["at"] > 300:
        facts = cloud_facts(cfg["cloud"])
        if facts:
            _cache["data"] = facts
            _cache["at"] = now
    f = _cache["data"]
    return {
        "cloud": cfg["cloud"],
        "label": cfg["label"],
        "greeting": "Hello from " + cfg["label"],
        "vm": cfg["vm"],
        "hostname": socket.gethostname(),
        "instance_id": f.get("id", ""),
        "machine_type": f.get("type", ""),
        "location": f.get("location", ""),
        "private_ip": f.get("private_ip", ""),
        "role": cfg["role"],
        "note": cfg["note"],
        "vm_uptime_s": vm_uptime_seconds(),
        "time_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(now)),
    }


HELLO_PAGE = """<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1"><title>%(greeting)s</title>
<style>body{margin:0;min-height:100vh;display:grid;place-items:center;background:#0b1020;color:#e8ecf8;
font-family:ui-sans-serif,system-ui,-apple-system,"Segoe UI",Roboto,sans-serif}
main{max-width:520px;padding:32px;border:1px solid #26305a;border-radius:16px;background:#121933}
h1{margin:0 0 6px;font-size:28px}p{margin:4px 0;color:#93a0c4}code{color:#e8ecf8}</style></head>
<body><main><h1>%(greeting)s</h1><p>This page is served by <code>%(vm)s</code>
(%(location)s, %(private_ip)s).</p><p>%(role)s</p><p>%(note)s</p></main></body></html>"""


class NodeHandler(BaseHTTPRequestHandler):
    cfg = {}
    server_version = "dnshub-node"

    def log_message(self, *args):
        pass

    def send(self, code, body, ctype):
        data = body.encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        path = self.path.split("?", 1)[0]
        if path == "/info":
            self.send(200, json.dumps(info(self.cfg)), "application/json")
        elif path == "/healthz":
            self.send(200, "ok", "text/plain")
        elif path in ("/", "/index.html"):
            data = {k: html.escape(str(v)) for k, v in info(self.cfg).items()}
            self.send(200, HELLO_PAGE % data, "text/html; charset=utf-8")
        else:
            self.send(404, "not found", "text/plain")


def serve(cfg, bind, port, handler=NodeHandler):
    handler.cfg = cfg
    ThreadingHTTPServer((bind, port), handler).serve_forever()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cloud", required=True, choices=["aws", "azure", "gcp"])
    ap.add_argument("--label", required=True)
    ap.add_argument("--vm-name", required=True)
    ap.add_argument("--role", default="DNS server (BIND9) and this page")
    ap.add_argument("--note", default="")
    ap.add_argument("--bind", default="0.0.0.0")
    ap.add_argument("--port", type=int, default=80)
    a = ap.parse_args()
    cfg = {"cloud": a.cloud, "label": a.label, "vm": a.vm_name, "role": a.role, "note": a.note}
    serve(cfg, a.bind, a.port)


if __name__ == "__main__":
    main()
