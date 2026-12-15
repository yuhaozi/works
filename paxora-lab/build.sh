#!/usr/bin/env bash
set -euo pipefail
export GOWORK=off GOTOOLCHAIN=local
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT/upstream"
test "$(git rev-parse HEAD)" = 0455d0d28c4526937380505153e65a843d8612e8
test -z "$(git status --porcelain)"
git apply --check "$ROOT/core.patch"
git apply "$ROOT/core.patch"
gofmt -w adapter/adapter.go adapter/outbound/shadowsocks.go adapter/pax_test.go dns/resolver.go dns/pax*.go hub/route/proxies.go internal/paxentry/*.go
go version
go test -count=1 -timeout=90s -race -run '^TestPax' ./internal/paxentry
go test -mod=readonly -tags with_gvisor -count=1 -timeout=120s -run '^TestPax' ./dns ./adapter
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
go test -mod=readonly -tags with_gvisor -c -o "$tmp/dnstest" ./dns
python3 -c 'import hashlib;print(hashlib.sha256(b"fixture.invalid").hexdigest())' > "$tmp/paxentry.sha256"
PAX_LAB_TEST_BINARY=1 "$tmp/dnstest" -test.run '^TestPaxIntegration$' -test.timeout=15s -test.v
go mod verify
mkdir -p "$ROOT/out"
CGO_ENABLED=0 GOOS=linux GOARCH=arm64 go build -mod=readonly -tags with_gvisor -trimpath -ldflags '-s -w -buildid= -X github.com/metacubex/mihomo/constant.Version=v1.19.34-entry-lab1' -o "$ROOT/out/mihomo" .
go version -m "$ROOT/out/mihomo"
cd "$ROOT/out"
gzip -n -9 mihomo
cp "$ROOT/core.patch" "$ROOT/build.sh" "$ROOT/NOTES.md" "$ROOT/upstream/LICENSE" .
if type sha256sum >/dev/null 2>&1; then sha256sum mihomo.gz core.patch build.sh NOTES.md LICENSE > SHA256SUMS; else shasum -a 256 mihomo.gz core.patch build.sh NOTES.md LICENSE > SHA256SUMS;fi
cat SHA256SUMS
