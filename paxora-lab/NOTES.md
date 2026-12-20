# Lab11-F · opt-in guarded TCP rescue
Parent 84f722851df6daedec78efacefea74dc99c3ca66. Requires entry-mode=2,
lab10=1, lab11=1 and lab11-f=1, no manual spare. Remove lab11-f to restore E.
The original host digest, SS matching and public IPv4 eligibility still apply.
Custom dialers or socket hooks retain E. No HTTP replay or selector changes.
Only observed addresses with TCP success on the same port are historical
candidates. Resolver TTL is unavailable. Both observation and success must be
within 300s (90s observation for scores below 50). Historical wins cannot
refresh DNS age. Cap 512 records, shortlist four and dial at most two.
Prefer a live DNS primary. Rank by 5/30 minute score (neutral 50 for sparse
data). Reuse 30-300s port cooldown and count single slow parent expirations
towards cooldown. No new health-check probes.
Two global race slots, 400ms stagger, immediate failover on early error.
First attempt 1.5s, overall <=5s and parent deadline. Missing proc data,
MemAvailable below 96MiB or 1m load >=0.85 per core disables second dial.
Pressure sampled on demand, cached 3s. Cancel and drain loser before returning.
X-Entry-Lab9 f_* counters. retries now includes overlapping attempts.
Backup wins are not proof that the original path would have failed.
E and F differ in historical address selection. An older address may no
longer serve the intended node. Only use with trusted stable endpoint pools.
# Lab11-E / Mihomo v1.19.35
Based on c5f2e1664be866f289be6d092c43288d5d81e442. Lab10 D plus lab11=1
enables diagnostics. No new outbound probes in the core, no selector writes.
Eligible foreground TCP dials only. Classify first/retry by context state at return.
Parent expiration wins over inner deadlines. Parent cancellation is excluded
from scoring. Short and long windows include current and previous 4 or 29
minute buckets. Up to 256 anonymous IP:port pairs. Worst score among pairs
with at least five attempts = floor(success fraction * (100 - min(20,
floor(mean successful milliseconds / 100)))). Not an availability probability.
X-Entry-Lab11 includes aggregate outcomes by matched host suffix, no target
strings. Labels count TCP outcomes, not authentication, streaming or app data.
Old behavior and config remain available by removing lab11=1 and restarting.

# Mihomo v1.19.35-entry-lab10

Lab9 commit 3d94a2f80f42d1fe830136e325e801fe09c0065a, same upstream.
The 100-byte Lab9 C policy keeps the Lab9 path. Add lab10=1 to opt in.
Only recovery calls on homogeneous, matched SS providers with a default URL
are gated. Existing concurrent coalescing remains. Suppress duplicate requests
for 120s after completion (15s if no alive node). No delayed worker.
Provider replacement clears suppression. Manual, periodic and refresh paths stay intact.
A skipped request can delay awareness of topology changes.
New mode learns recent public IPv4 results from already successful single-address
matched health check dials too. No extra DNS, no TTL exposed, same 90s expiry.
A check on a different port is a candidate source, not proof of service.
Only foreground timeouts penalize the same IP and port, twice to start,
30/60/120/240/300s reset by success or 10min idle. Table capped at 512.
Stats10 reports anonymous counters and the pair with most lifetime errors.
No automatic group changes. No replay of application payloads. No service guarantees.

## Previous Lab9 notes (cross-port cooling applies only in baseline)
# Mihomo v1.19.35-entry-lab9

Based on Lab7 d0d2f51d3ae451535eba8cf28bb93c280e32a69d. Baseline retains Lab7 behavior.
entry-mode=1 counts eligible single-IP connects. entry-mode=2 enables sequential failover.
Only the startup digest matched plain SS host for eligible private IPv4 HTTPS client
traffic (HTTP/HTTPS/REDIR, target port 443) participates. No health checks, plugins,
direct, UDP, mixed/private DNS answers or resolution failures. No application replay.
Candidates are current public IPv4 DNS answers, optional operator trusted entry-spare
(public IPv4), and a successful address seen in DNS within 90 s (not TTL aware).
Do not enable with strict pinning. A spare persists until removed and restarted.
Verify ownership before use. No fallback if there is only one known address.
At most two simultaneous retry-capable requests. Others take a single attempt.
With two live choices, allow 1.5 s for first connect and 5 s total or earlier caller deadline.
Two timeouts cool the IP across ports for 30 s. Current DNS order resumes afterwards.
The protected entry stats response adds X-Entry-Lab9. Counters describe socket setup only.
Offline fixtures cannot establish production reachability or streaming quality.

## Historical Lab7 baseline notes

# Mihomo v1.19.35-entry-lab7 — provider pacing experiment

GPL-3.0. Independent experimental branch derived from Lab6 commit
8f091af26f73088cdeeca3914e7b383780912296, on upstream
af0c8cd6fe314e01cad8bb6bfbe3df717262a1a0. Build using bash build.sh with Go
1.26 and native Linux ARM64. No change to DNS, rules, tunnel configuration,
or foreground retry behavior. No adaptive memory limits, forced GC, or global traffic throttling.
Lab6 policies below are individually opt-in and disabled by default.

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


## Lab6 options

Keep all new values at 0 for Lab5-equivalent admission. A valid marker is
still mandatory, and malformed config falls back to Lab5-equivalent defaults.

- coalesce=1 (0/1): share only in-flight matching health checks of the same
  concrete non-nil pointer proxy instance and the same Provider HealthCheck
  lifetime, URL, expected-status string and timeout. Followers wait for the
  shared operation or their common cancellation; no completed result cache.
  Different proxy objects or providers never share a check even when server
  addresses coincide. Bounded 64 in-flight keys per scope, excess runs normally.
  Distinct URLTest operations, not individual logical requests, feed V2 stats.
- fair-queue=1 (0/1): round-robin capacity reservations among waiting Provider
  scopes, FIFO within each scope. With competition, avoid consecutive grants
  to the last owner if another is queued. Start spacing may further delay
  actual starts. Non-target traffic never uses this gate. No broker goroutine.
- backoff-max-ms=0 (disabled), or 1000..300000: only ordinary periodic ticker
  checks may skip a matching unhealthy node after two consecutive completed
  non-cancelled failures. Cooldown doubles from twice the Provider interval,
  capped by this setting; no added timers or retries. First, update, forced
  Provider checks bypass cooldown, including a forced call immediately after
  a skipped periodic batch; successful or externally restored health clears
  history. Manual gating is independent of backoff. Canceled checks
  do not increase the failure streak; timeouts count as failures.
  History is per scope, max 64 entries, expires after ten minutes on access,
  and is cleared on provider refresh/close. Old generation completions cannot
  repopulate it. A skip leaves prior health state unchanged: do not enable
  if rapid failed-node recovery timing matters.
- queue-warn-ms=0 (disabled), or 10..600000: observe oldest current admission
  wait and long waiter count (capacity and spacing) only while enabled.
  No extra log spam, timers, disconnections or forced cancellation. Combined
  completion count includes waits that ended by admission or cancellation.

New X-Entry-Policy JSON appears alongside the existing X-Entry-Stats and V2
on entry-stats=1: policy toggles, coalesced_waiters, backoff_skipped,
history_evicted, history_expired, coalesce_capacity_bypassed,
oldest_wait_ms, long_waiting and long_wait_completed_total. Counters reset
on restart; queue metrics do not include waiters outside the pacing gate.
No hostnames, credentials, URLs or identities are exposed. Policy snapshots
and V2 may be sampled at slightly different times. All checks are synthetic
or local loopback; no router memory/latency claim follows from them.


## Lab7
All three switches default to zero. Retain the exact Lab6 marker and configuration for baseline A.
For B append manual-gate=1 only, as in the sample. Restart after changes.
Matched SS node and group delay calls then share the provider pool, with one manual owner.
Waiting consumes the API deadline. Expect possible missing group entries or HTTP 504.
No queue for regular traffic, no guarantee of bandwidth or latency. Goroutines can still queue.
refresh-gap-ms (0..2000) spaces matching provider refresh check batches, not downloads.
share-auto=1 allows simultaneous initial/periodic probes with identical proxy pointer,
URL, expected status and timeout to share a successful result. No saved results.
Incompatible with coalesce or backoff. Test separately.
GET /proxies/DIRECT?entry-stats=1 adds X-Entry-Lab7. Sources count gated tasks,
not clicks. Group and node counters require manual-gate. Phases are aggregate,
overlapping microseconds for checks only. Resolve may hit cache. TLS means HTTP target TLS.
Wait histogram includes all admissions, in integer milliseconds, final bin unbounded.
Compare same-process deltas with a fixed node and workload. Measure actual foreground latency
separately. Roll back with service stopped, restoring Lab6 binary AND original config.
