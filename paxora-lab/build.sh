#!/usr/bin/env bash
set -euo pipefail
export GOWORK=off GOTOOLCHAIN=local
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT/upstream"
test "$(git rev-parse HEAD)" = af0c8cd6fe314e01cad8bb6bfbe3df717262a1a0
test -z "$(git status --porcelain)"
git apply --check "$ROOT/core.patch"
git apply "$ROOT/core.patch"
gofmt -w adapter/adapter.go adapter/provider/provider.go adapter/outboundgroup/groupbase.go hub/route/provider.go adapter/outbound/shadowsocks.go adapter/provider/healthcheck.go adapter/provider/pax_health_test.go component/dialer/dialer.go hub/route/proxies.go internal/paxentry/*.go
go version
go test -count=1 -timeout=90s -race -v -run '^TestPax' ./internal/paxentry

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
# Verify the official compressed release before hashing the executable.
# Do not execute the downloaded binary and do not include it in the output.
curl -fsSL --proto '=https' --proto-redir '=https' --max-time 90 --retry 2 --max-filesize 24000000 \
  'https://github.com/MetaCubeX/mihomo/releases/download/v1.19.35/mihomo-linux-arm64-v1.19.35.gz' -o "$tmp/stock.gz"
printf '%s  %s\n' 'c905e5b269be631c0b0335ea23e26693d168f01ffc6bedcd818f6e7fa86fcf94' "$tmp/stock.gz" | sha256sum -c -
gzip -dc "$tmp/stock.gz" > "$tmp/stock"
python3 - "$tmp/stock" "$tmp/official.txt" <<'PYSTOCK'
import hashlib, pathlib, sys
data=pathlib.Path(sys.argv[1]).read_bytes()
if data[:6]!=bytes.fromhex("7f454c460201") or data[18:20]!=bytes.fromhex("b700") or b'vcs.revision=af0c8cd6fe314e01cad8bb6bfbe3df717262a1a0' not in data:
    raise SystemExit('unexpected upstream image')
record=f"v1.19.35 {len(data)} {hashlib.sha256(data).hexdigest()}"
pathlib.Path(sys.argv[2]).write_text(record+"\n")
print("OFFICIAL",record)
PYSTOCK

python3 -c 'import hashlib;print(hashlib.sha256(b"fixture.invalid").hexdigest())' > "$tmp/paxentry.sha256"

go test -mod=readonly -tags with_gvisor -c -o "$tmp/sstest" ./adapter/provider
printf 'concurrency=6\nstagger-ms=0\ncoalesce=1\nfair-queue=1\nbackoff-max-ms=4000\nqueue-warn-ms=10\n' > "$tmp/paxentry.conf"
mv "$tmp/paxentry.sha256" "$tmp/disabled"
PAX_PATH_TEST=off "$tmp/sstest" -test.run '^TestPaxChecks$' -test.timeout=15s -test.v
mv "$tmp/disabled" "$tmp/paxentry.sha256"
rm "$tmp/paxentry.conf"
PAX_PATH_TEST=on PAX_EXPECT_CONFIG=default "$tmp/sstest" -test.run '^TestPaxChecks$' -test.timeout=15s -test.v
for limit in 2 6 8; do
  printf 'concurrency=%s\nstagger-ms=0\n' "$limit" > "$tmp/paxentry.conf"
  PAX_PATH_TEST=on PAX_EXPECT_LIMIT="$limit" PAX_EXPECT_CONFIG=custom "$tmp/sstest" -test.run '^TestPaxChecks$' -test.timeout=15s -test.v
done
printf 'concurrency=4\nstagger-ms=12\n' > "$tmp/paxentry.conf"
PAX_PATH_TEST=on PAX_EXPECT_CONFIG=custom PAX_EXPECT_STAGGER_MS=12 "$tmp/sstest" -test.run '^TestPaxChecks$' -test.timeout=15s -test.v
printf 'concurrency=99\n' > "$tmp/paxentry.conf"
PAX_PATH_TEST=on PAX_EXPECT_CONFIG=invalid "$tmp/sstest" -test.run '^TestPaxChecks$' -test.timeout=15s -test.v
printf 'concurrency=4\ncoalesce=1\nfair-queue=1\nbackoff-max-ms=4000\nqueue-warn-ms=10\n' > "$tmp/paxentry.conf"
PAX_PATH_TEST=policy "$tmp/sstest" -test.run '^TestPaxProviderPolicy$' -test.timeout=15s -test.v
cp "$ROOT/paxentry.conf.example" "$tmp/paxentry.conf"
PAX_PATH_TEST=batch10 "$tmp/sstest" -test.run '^TestPax10Batch$' -test.timeout=30s -test.v
rm "$tmp/paxentry.conf"
go mod verify
mkdir -p "$ROOT/out"
CGO_ENABLED=0 GOOS=linux GOARCH=arm64 go build -mod=readonly -tags with_gvisor -trimpath -ldflags '-s -w -buildid= -X github.com/metacubex/mihomo/constant.Version=v1.19.35-entry-lab11-f' -o "$ROOT/out/mihomo" .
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
        if self.path=="/200": time.sleep(.10)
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
                    stats=json.loads(r.getheader("X-Entry-Stats-V2"))
                    if stats["enabled"] or stats["config"]!="disabled" or stats["started"] or stats["waiting"]:
                        raise RuntimeError("disabled v2 baseline")
                    policy=json.loads(r.getheader("X-Entry-Policy"))
                    if policy["coalesce"] or policy["fair_queue"] or policy["backoff_max_ms"] or policy["coalesced_waiters"]:
                        raise RuntimeError("disabled Lab7 policy")
                if "entry-runtime=1" in endpoint:
                    runtime=json.loads(r.getheader("X-Entry-Runtime"))
                    if runtime["goroutines"]<1 or runtime["heap_objects_bytes"]<1:
                        raise RuntimeError("runtime metrics")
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
            if control("/proxies/DIRECT?entry-stats=1&entry-runtime=1")[0] != 200:
                raise RuntimeError("stats status")
            print("anonymous counters default off verified")
            base = f"http://{local}:{origin.server_port}"
            for actual,expected,want in [(200,"200",200),(403,"200",200),(503,"200",200),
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
# The application sends generated configuration over a pipe. Exercise that
# exact mode with two isolated processes on loopback and a throwaway key.
import hashlib, shutil
from contextlib import ExitStack
def pipe_case(binary, root):
    binary = str(pathlib.Path(binary).resolve())
    version = subprocess.check_output([binary,"-v"],timeout=8)
    if b"v1.19.35-entry-lab11-f linux arm64" not in version: raise RuntimeError("wrong release")
    plain = root/"check"
    plain.mkdir()
    (plain/"config.yaml").write_text('mode: rule\nrules: ["MATCH,DIRECT"]\ndns: {enable: false}\n')
    subprocess.run([binary,"-t","-d",str(plain),"-f",str(plain/"config.yaml")],timeout=10,check=True,stdout=subprocess.DEVNULL)
    print("ARM64 version and minimal -t preflight passed")
    cert,key=str(root/"loop.pem"),str(root/"loop.key")
    subprocess.run(["openssl","req","-x509","-newkey","rsa:2048","-nodes","-days","1",
                    "-subj","/CN=loopback.invalid","-addext","subjectAltName=IP:127.0.0.1",
                    "-keyout",key,"-out",cert],check=True,stderr=subprocess.DEVNULL)
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(cert,key)
    with hs.ThreadingHTTPServer((local,0),Origin) as tls, ExitStack() as stack:
        tls.socket=ctx.wrap_socket(tls.socket,server_side=True)
        threading.Thread(target=tls.serve_forever,daemon=True).start()
        stack.callback(tls.shutdown)
        with ExitStack() as reserved:
            ports=[]
            for _ in range(3):
                s=reserved.enter_context(socket.socket())
                s.bind((local,0))
                ports.append(s.getsockname()[1])
        ss,mixed,ctl=ports
        cred=secrets.token_hex(18)
        secret=secrets.token_hex(18)
        def start(name,config,port):
            d=root/name
            d.mkdir()
            cfg={"mode":"rule","log-level":"warning","allow-lan":False,"bind-address":local,
                 "ipv6":False,"dns":{"enable":False}}
            cfg.update(config)
            proc=subprocess.Popen([str(root/"mihomo"),"-d",str(d),"-f","-"],stdin=subprocess.PIPE,
                                  stdout=None,stderr=None)
            def cleanup():
                proc.terminate()
                try: proc.wait(timeout=3)
                except subprocess.TimeoutExpired: proc.kill(); proc.wait()
            stack.callback(cleanup)
            proc.stdin.write(json.dumps(cfg).encode())
            proc.stdin.close()
            for _ in range(100):
                if proc.poll() is not None: raise RuntimeError(name+" exited")
                try:
                    with socket.create_connection((local,port),timeout=.2): pass
                    # Listeners can bind before the rule engine has finished startup.
                    time.sleep(.5)
                    if proc.poll() is not None: raise RuntimeError(name+" terminated during startup")
                    return proc
                except OSError: time.sleep(.05)
            raise RuntimeError(name+" listener unavailable")
        shutil.copy2(binary,root/"mihomo")
        (root/"paxentry.sha256").write_text(hashlib.sha256(local.encode()).hexdigest()+"\n")
        (root/"paxentry.conf").write_text("lab11-f=1\nlab11=1\nlab10=1\nentry-mode=2\nmanual-gate=1\nconcurrency=4\nstagger-ms=25\ncoalesce=1\nfair-queue=1\nbackoff-max-ms=4000\nqueue-warn-ms=50\n")
        server=start("server",{"listeners":[{"name":"trial","type":"shadowsocks","listen":local,"port":ss,
                 "cipher":"aes-128-gcm","password":cred,"udp":False}],"rules":["MATCH,DIRECT"]},ss)
        client=start("client",{"mixed-port":mixed,"external-controller":f"{local}:{ctl}","secret":secret,
               "proxies":[{"name":"fixture","type":"ss","server":local,"port":ss,"cipher":"aes-128-gcm","password":cred}],
               "rules":["MATCH,fixture"]},mixed)
        c=hc.HTTPConnection(local,ctl,timeout=4)
        c.request("GET","/proxies/DIRECT?entry-stats=1",headers={"Authorization":"Bearer "+secret})
        r=c.getresponse()
        if r.status!=200 or r.getheader("X-Entry-Stats")!="true 0 0 0 0 0": raise RuntimeError("opt-in failed")
        stats=json.loads(r.getheader("X-Entry-Stats-V2"))
        if not stats["enabled"] or stats["limit"]!=4 or stats["stagger_ms"]!=25 or stats["config"]!="custom":
            raise RuntimeError("custom pacing opt-in failed")
        policy=json.loads(r.getheader("X-Entry-Policy"))
        if not policy["coalesce"] or not policy["fair_queue"] or policy["backoff_max_ms"]!=4000 or policy["queue_warn_ms"]!=50:
            raise RuntimeError("Lab7 custom policy opt-in failed")
        r.read();c.close()
        def request():
            c=hc.HTTPSConnection(local,mixed,timeout=4,context=ssl.create_default_context(cafile=cert))
            try:
                c.set_tunnel(local,tls.server_port)
                c.request("GET","/body")
                r=c.getresponse()
                return r.status==200 and r.read()==body
            finally: c.close()
        if not request(): raise RuntimeError("encrypted path body")
        from concurrent.futures import ThreadPoolExecutor
        import urllib.parse
        origin=stack.enter_context(hs.ThreadingHTTPServer((local,0),Origin))
        threading.Thread(target=origin.serve_forever,daemon=True).start()
        stack.callback(origin.shutdown)
        def api(path):
            c=hc.HTTPConnection(local,ctl,timeout=8)
            try:
                c.request("GET",path,headers={"Authorization":"Bearer "+secret})
                r=c.getresponse()
                data=r.read()
                if r.status!=200: raise RuntimeError((r.status,data[:100]))
                return r
            finally: c.close()
        target=urllib.parse.quote(f"http://{local}:{origin.server_port}/200",safe="")
        with ThreadPoolExecutor(12) as pool:
            jobs=[pool.submit(api,"/proxies/fixture/delay?timeout=5000&url="+target) for _ in range(12)]
            time.sleep(.06)
            if not request(): raise RuntimeError("foreground body")
            for job in jobs: job.result()
        r=api("/proxies/DIRECT?entry-stats=1")
        lab=json.loads(r.getheader("X-Entry-Lab7"))
        if json.loads(r.getheader("X-Entry-Lab9"))["mode"]!=2: raise RuntimeError("Lab9 activation")
        if json.loads(r.getheader("X-Entry-Lab10"))["enabled"]!=1: raise RuntimeError("Lab10 activation")
        if json.loads(r.getheader("X-Entry-Lab11"))["enabled"]!=1: raise RuntimeError("Lab11 activation")
        if json.loads(r.getheader("X-Entry-Lab9")).get("f_enabled")!=1: raise RuntimeError("Lab11 F activation")
        print("Lab7 encrypted fixture",lab)
        if not lab["manual_gate"] or lab["sources"]["node_api"]["finished"]!=12 or lab["phases"]["first_http"]["n"]<12 or json.loads(r.getheader("X-Entry-Stats-V2"))["peak_active"]>4:
            raise RuntimeError("manual gate")
        server.terminate();server.wait(timeout=5)
        try: leaked=request()
        except (OSError,hc.HTTPException): leaked=False
        if leaked: raise RuntimeError("SS listener was bypassed")
        if client.poll() is not None: raise RuntimeError("client exited after peer stopped")
        print("ARM64 pipe config and opt-in passed; SS + CONNECT verified TLS body passed; removing SS failed as expected")
with tempfile.TemporaryDirectory() as d:
    pipe_case(sys.argv[1],pathlib.Path(d))
PYARM
elif [[ "${GITHUB_ACTIONS:-}" == true ]]; then
  echo "The final binary requires a native ARM64 runner" >&2
  exit 1
fi
gzip -n -9 mihomo
cp "$tmp/official.txt" "$ROOT/core.patch" "$ROOT/build.sh" "$ROOT/NOTES.md" "$ROOT/paxentry.conf.example" "$ROOT/upstream/LICENSE" .
if type sha256sum >/dev/null 2>&1; then sha256sum mihomo.gz core.patch build.sh NOTES.md paxentry.conf.example LICENSE official.txt > SHA256SUMS; else shasum -a 256 mihomo.gz core.patch build.sh NOTES.md paxentry.conf.example LICENSE official.txt > SHA256SUMS;fi
cat SHA256SUMS
