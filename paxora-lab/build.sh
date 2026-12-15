#!/usr/bin/env bash
set -euo pipefail
export GOWORK=off GOTOOLCHAIN=local
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT/upstream"
test "$(git rev-parse HEAD)" = 0455d0d28c4526937380505153e65a843d8612e8
test -z "$(git status --porcelain)"
git apply --check "$ROOT/core.patch"
git apply "$ROOT/core.patch"
gofmt -w adapter/adapter.go adapter/outbound/shadowsocks.go adapter/pax_test.go adapter/outbound/pax*_test.go dns/resolver.go dns/pax*.go hub/route/proxies.go internal/paxentry/*.go
go version
go test -count=1 -timeout=90s -race -v -run '^TestPax' ./internal/paxentry
go test -mod=readonly -tags with_gvisor -count=1 -timeout=120s -run '^TestPax' ./dns ./adapter
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
go test -mod=readonly -tags with_gvisor -c -o "$tmp/dnstest" ./dns
python3 -c 'import hashlib;print(hashlib.sha256(b"fixture.invalid").hexdigest())' > "$tmp/paxentry.sha256"
PAX_LAB_TEST_BINARY=1 "$tmp/dnstest" -test.run '^TestPaxIntegration$' -test.timeout=15s -test.v
go test -mod=readonly -tags with_gvisor -c -o "$tmp/sstest" ./adapter/outbound
mv "$tmp/paxentry.sha256" "$tmp/disabled"
PAX_PATH_TEST=off "$tmp/sstest" -test.run '^TestPaxSSPath$' -test.timeout=15s -test.v
mv "$tmp/disabled" "$tmp/paxentry.sha256"
PAX_PATH_TEST=on "$tmp/sstest" -test.run '^TestPaxSSPath$' -test.timeout=15s -test.v
go mod verify
mkdir -p "$ROOT/out"
CGO_ENABLED=0 GOOS=linux GOARCH=arm64 go build -mod=readonly -tags with_gvisor -trimpath -ldflags '-s -w -buildid= -X github.com/metacubex/mihomo/constant.Version=v1.19.34-entry-lab2' -o "$ROOT/out/mihomo" .
go version -m "$ROOT/out/mihomo"
cd "$ROOT/out"
if [[ "$(uname -sm)" == "Linux aarch64" ]]; then
  python3 -I - ./mihomo <<'PYARM'
import http.client as hc
import http.server as hs
import json, os, pathlib, secrets, socket, ssl, subprocess, sys, tempfile, threading, time
from urllib.parse import urlencode

local = "127.0.0.1"
body = b"loopback-response"
class Origin(hs.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self,*a): pass
    def do_HEAD(self):
        self.send_response(int(self.path[1:]))
        self.send_header("Content-Length", "0")
        self.end_headers()
    def do_GET(self):
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

def run(binary, directory):
    cert, key = (str(directory/name) for name in ("cert.pem","key.pem"))
    subprocess.run(["openssl","req","-x509","-newkey","rsa:2048","-nodes","-days","1",
                    "-subj","/CN=loopback.invalid","-addext","subjectAltName=IP:127.0.0.1",
                    "-keyout",key,"-out",cert],check=True,stderr=subprocess.DEVNULL)
    server = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    server.load_cert_chain(cert,key)
    with hs.ThreadingHTTPServer((local,0),Origin) as origin, hs.ThreadingHTTPServer((local,0),Origin) as tls:
        tls.socket = server.wrap_socket(tls.socket, server_side=True)
        for s in (origin,tls):
            threading.Thread(target=s.serve_forever,daemon=True).start()
        with socket.socket() as a, socket.socket() as b:
            a.bind((local,0)); b.bind((local,0))
            ctl, proxy = a.getsockname()[1], b.getsockname()[1]
        token = secrets.token_hex(16)
        path = directory/"config.yaml"
        path.write_text(json.dumps({"mixed-port":proxy,"mode":"rule","allow-lan":False,
            "bind-address":local,"log-level":"silent","external-controller":f"{local}:{ctl}",
            "secret":token,"dns":{"enable":False},"ipv6":False,"unified-delay":True,
            "rules":["MATCH,DIRECT"]}))
        def control(endpoint):
            c = hc.HTTPConnection(local,ctl,timeout=5)
            try:
                c.request("GET",endpoint,headers={"Authorization":"Bearer "+token})
                r = c.getresponse()
                if "entry-stats" in endpoint:
                    if r.getheader("X-Entry-Stats") != "false 0 0 0 0 0":
                        raise RuntimeError("missing disabled baseline")
                return r.status, json.loads(r.read())
            finally: c.close()
        p = subprocess.Popen([binary,"-d",str(directory),"-f",str(path)],stdout=subprocess.DEVNULL)
        try:
            for i in range(100):
                if p.poll() is not None: raise RuntimeError("Core exited on startup")
                try:
                    code,data = control("/version")
                    if code == 200 and "entry-lab" in data["version"]: break
                except OSError: pass
                time.sleep(0.1)
            else: raise RuntimeError("No version response")
            if control("/proxies/DIRECT?entry-stats=1")[0] != 200:
                raise RuntimeError("stats status")
            print("anonymous counters default off verified")
            base = f"http://{local}:{origin.server_port}"
            for actual,expected,want in [(200,"200",200),(403,"200",503),(503,"200",503),
                                         (204,"200-204",200),(403,"*",200),(403,"",200)]:
                params = urlencode({"timeout":3000,"url":base+"/"+str(actual),"expected":expected})
                code,data = control("/proxies/DIRECT/delay?"+params)
                if code != want or (data.get("delay",0)>0) != (want==200):
                    raise RuntimeError((actual,expected,want,code,data))
                print("delay check",actual,expected or "(default)","=>",code)
            c = hc.HTTPConnection(local,proxy,timeout=5)
            c.request("GET",base+"/body")
            r = c.getresponse()
            if r.status!=200 or r.read()!=body: raise RuntimeError("HTTP body mismatch")
            c.close()
            c = hc.HTTPSConnection(local,proxy,timeout=5,context=ssl.create_default_context(cafile=cert))
            c.set_tunnel(local,tls.server_port)
            c.request("GET","/body")
            r = c.getresponse()
            if r.status!=200 or r.read()!=body: raise RuntimeError("TLS body mismatch")
            c.close()
            print("ARM64 mixed port HTTP and CONNECT with verified TLS and body passed")
        finally:
            p.terminate()
            try: p.wait(timeout=5)
            except subprocess.TimeoutExpired: p.kill(); p.wait()
            for s in (origin,tls): s.shutdown()
with tempfile.TemporaryDirectory() as d:
    run(os.path.abspath(sys.argv[1]),pathlib.Path(d))
PYARM
elif [[ "${GITHUB_ACTIONS:-}" == true ]]; then
  echo "The final binary requires a native ARM64 runner" >&2
  exit 1
fi
gzip -n -9 mihomo
cp "$ROOT/core.patch" "$ROOT/build.sh" "$ROOT/NOTES.md" "$ROOT/upstream/LICENSE" .
if type sha256sum >/dev/null 2>&1; then sha256sum mihomo.gz core.patch build.sh NOTES.md LICENSE > SHA256SUMS; else shasum -a 256 mihomo.gz core.patch build.sh NOTES.md LICENSE > SHA256SUMS;fi
cat SHA256SUMS
