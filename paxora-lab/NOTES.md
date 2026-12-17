# Mihomo v1.19.35-entry-lab5 — provider pacing experiment

GPL-3.0. Independent experimental branch derived from Lab4 commit
95fa3490824808fe8a3c91fe3b7f29c954552f4d, on upstream
af0c8cd6fe314e01cad8bb6bfbe3df717262a1a0. Build using bash build.sh with Go
1.26 and native Linux ARM64. No change to DNS, rules, tunnel configuration,
delay API or foreground retry behavior. No implementation of adaptive
memory limits, deduplication, backoff or global traffic throttling.

## Enable and tune

Default: disabled. A regular paxentry.sha256 beside the executable must
contain SHA-256 of one lowercase server hostname without trailing dot,
port, scheme or newline in the input. Same verified-inode private staging
path as Lab4 is supported. Restart to change either file.

Optional paxentry.conf (see example): concurrency=1..8, stagger-ms=0..1000.
Defaults are 4 and 0 ms, reproducing Lab4's admission settings. Unknown
or duplicate keys, invalid values, symlinks, oversized or unreadable
config use defaults and report config=invalid. A missing/malformed
marker disables pacing even if config exists. Do not overwrite a live
binary; store executable and configuration on executable USB storage
with appropriate ownership/permissions. Keep original for rollback.

All matching Shadowsocks Provider health checks across providers share
the selected cap. The optional global spacing gate spreads start times
between admitted checks; it does not alter provider intervals. Cancellation
while waiting releases all reservations; individual health-check timeout
starts only after admission. Manual/group checks outside the Provider path
and unrelated hosts do not enter the pool. No retries, extra DNS requests,
timers running in the background or periodic garbage collection. Long
batches may age health status; use a modest start gap only after baseline.

## Observe

Use existing local authenticated controller GET /proxies/DIRECT?entry-stats=1
(original response body unchanged). X-Entry-Stats remains the legacy
six-field header. X-Entry-Stats-V2 is JSON with startup enabled/config/limit/
stagger_ms and cumulative counts. config is disabled/default/custom/invalid.
started/finished/active/peak_active count admitted work; queued_total counts
tasks that waited for capacity or spacing (including cancelled waiters);
waiting/peak_waiting count waiters inside the pacing gate only, not upstream
errgroup waiters. canceled_before_start counts canceled requests rejected
before URLTest. success, failed, timeout and canceled_after_start partition
finished. success means delay>0 and no error, not application success.
admitted_queue_ms_total/max cover admitted tasks that actually queued,
including time acquiring capacity or spacing, truncated to milliseconds.
Counts reset when process restarts; all snapshots are process-wide.
Headers are independently sampled.

Add entry-runtime=1 to read X-Entry-Runtime on demand: Go heap objects,
total runtime memory, heap released, GC cycles and goroutines. Go memory
is not router RSS; use /proc for RSS/available RAM/swap/conntrack.
Existing X-Entry-Probe trace remains unchanged. No credentials, hostnames,
or destinations are included in the new aggregate stats. Do not expose
the controller publicly; use existing local authentication.

## Offline validation

Go race fixtures exercise five concurrency limits on 423 tasks each,
cancelled waiters, idempotent completion, outcome counters, spacing,
queue observation, config bounds and fallback. Provider tests use 141
simulated checks each for off/default/custom 2,6,8/spacing/invalid.
Native ARM64 loopback tests verify version, config -t, HTTP and TLS body,
SS encryption and pipe config plus legacy and new headers. They do NOT
establish lower router memory, fewer WAN failures, or better throughput.
Use official v1.19.35, Lab5 disabled, Lab5 default and Lab5 tuned with
identical nodes/config/workload, repeat A/B/A, and abort on regression.
