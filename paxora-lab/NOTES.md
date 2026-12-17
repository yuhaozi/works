# Mihomo v1.19.35-entry-lab6 — provider pacing experiment

GPL-3.0. Independent experimental branch derived from Lab5 commit
7602c33c772c66950c6e53e8c6f744c1f42698eb, on upstream
af0c8cd6fe314e01cad8bb6bfbe3df717262a1a0. Build using bash build.sh with Go
1.26 and native Linux ARM64. No change to DNS, rules, tunnel configuration,
delay API or foreground retry behavior. No adaptive memory limits, forced GC, or global traffic throttling.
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
  history. Standalone/manual node API remains unchanged. Canceled checks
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

Suggested sequence on AX4200: Lab5-like settings (all four new options 0),
then fair-queue=1 and queue-warn-ms=5000, then coalesce=1 only after checking
actual duplicate counts. Test backoff separately, keeping a manual path,
and start with a small ceiling; compare periodic recovery and state age.
Do not change concurrency, pacing, swap, DNS or provider list during a
policy A/B comparison. Roll back to saved Lab5 or stock on regression.
