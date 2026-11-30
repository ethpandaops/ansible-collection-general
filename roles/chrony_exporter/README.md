# chrony_exporter

Run [SuperQ/chrony_exporter](https://github.com/SuperQ/chrony_exporter/tree/v0.16.0)
against an existing host Chrony daemon. This role observes the clock; it does not
install or configure Chrony, change NTP sources, or adjust the clock.

## Requirements and configuration

- Docker and a running Chrony daemon (for example, installed by `bootstrap`).
- Chrony's UDP monitoring endpoint must accept queries on `127.0.0.1:323`.
  This is Chrony's default local monitoring access. A daemon configured with
  `cmdport 0` needs an operator decision; this role does not enable the port or
  change its access controls. Do not expose UDP 323 publicly.
- Prometheus must be able to reach the configured private HTTP listener.

```yaml
roles:
  - role: ethpandaops.general.chrony_exporter
    # Default is 127.0.0.1:9123, suitable for host-local scrapers.
    # For a Docker scraper, select a private HOST bridge address reachable by it.
    chrony_exporter_listen_address: "172.17.0.1:9123"
```

The exporter uses host networking to reach host Chrony over loopback. It runs as
UID/GID 65534, with all capabilities dropped, no-new-privileges, a read-only
root filesystem and no host mounts. It needs neither the privileged Chrony Unix
socket nor `CAP_SYS_TIME`. No Docker ports are published. Binding to a private
bridge address avoids listening on the host's public interfaces; that address
must exist before starting the container. Keep host firewall access private.

The image is pinned to the upstream v0.16.0 multi-architecture index, including
amd64 and arm64. See [defaults](defaults/main.yaml) for overrides. Set
`chrony_exporter_cleanup: true` to remove only the exporter container.

Tracking, sources and sourcestats collectors are enabled. Reverse DNS lookups are
disabled; source names consequently equal addresses. Socket-only NTP-data and
authdata collectors, serverstats and clients are not enabled. These are local
monitoring queries: the scrape interval does not change Chrony's NTP polling.

## Scraping and interpretation

Use a dedicated scrape job, e.g. `scrape_interval: 10s`, `scrape_timeout: 5s`,
targeting the configured listener. Other scrape jobs need not run more often.
Apply stable node and network labels using the same convention as host metrics.

Metric names and semantics below are for the pinned version:

| Metric | Interpretation |
| --- | --- |
| `chrony_up` | Exporter successfully queried Chrony; **not** proof of synchronization. Also check Prometheus `up`. |
| `chrony_tracking_system_time_seconds` | Current Chrony correction, seconds. **Positive means the local system clock is slow** (reference minus local). Negate for local-minus-reference offset. |
| `chrony_tracking_last_offset_seconds` | Offset estimated at the last clock update, seconds; not the current system-time correction. |
| `chrony_tracking_rms_offset_seconds` | Long-term RMS offset, seconds. |
| `chrony_tracking_root_delay_seconds` | Total network delay to the reference clock, seconds. |
| `chrony_tracking_root_dispersion_seconds` | Accumulated dispersion to the reference clock, seconds. |
| `chrony_tracking_leap_status{leap_status="..."}` | One-hot states: `normal`, `insert second`, `delete second`, `not synchronised`. |
| `chrony_tracking_reference_timestamp_seconds` | Last reference measurement's Unix timestamp. Zero indicates no reference update yet. |
| `chrony_tracking_update_interval_seconds` | Interval between the last two clock updates, **not** the current age of the last update. |
| `chrony_tracking_info` | Reference identity labels `tracking_address`, `tracking_name`, `tracking_refid`. |
| `chrony_tracking_stratum` | Reported stratum; interpret together with leap status/reference age. |
| `chrony_sources_state_info` | Per-source state/mode, including selected `sync` and unavailable `unreach`. |
| `chrony_sources_reachability_ratio`, `chrony_sources_reachability_success` | Recent reachability fraction and most recent poll's reachability. |
| `chrony_sources_last_sample_age_seconds` | Age of source sample; unsampled sources can report a sentinel value. |
| `chrony_sources_last_sample_offset_seconds`, `chrony_sources_last_sample_measured_offset_seconds` | Adjusted/measured source offsets, seconds. |
| `chrony_sources_last_sample_error_margin_seconds` | Source sample error margin, seconds. |
| `chrony_sources_polling_interval_seconds` | Actual upstream polling interval, seconds. |

An indicative reference-dependent error estimate is
`abs(chrony_tracking_system_time_seconds) + chrony_tracking_root_dispersion_seconds + chrony_tracking_root_delay_seconds / 2`.
It assumes a correct reference and usable synchronized tracking data; it is not
a guaranteed UTC error bound. Preserve raw values and synchronization status.
Do not substitute `node_timex_offset_seconds` or last-offset for current correction.

For reference-update age, compare the timestamp with a time from the same host
(e.g. `node_time_seconds` from the same scrape period); subtracting a central
collector's clock also includes inter-host clock error and scrape-time mismatch.
Do not silently turn these gauges into corrections for historical event times.

## Validation after rollout

On the host, check `chronyc -h 127.0.0.1 tracking`, `chronyc -h 127.0.0.1 sources`,
and `curl --fail http://<configured-private-listener>/metrics`. From the scraper's
network, check the same metrics URL, then verify the `chrony` Prometheus target is
up and `chrony_up == 1`. Compare leap status and current correction with `chronyc`;
positive exporter correction corresponds to `seconds slow` in `chronyc tracking`.
An unsynchronized daemon can still return `chrony_up == 1`.

Sources: [exporter tracking implementation](https://github.com/SuperQ/chrony_exporter/blob/v0.16.0/collector/tracking.go),
[Chrony tracking documentation](https://chrony-project.org/doc/4.6.1/chronyc.html#tracking),
[Chrony's signed tracking display](https://github.com/mlichvar/chrony/blob/4.6.1/client.c).
