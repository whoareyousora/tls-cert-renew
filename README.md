# tls-cert-renew

A cron-friendly wrapper around **certbot** that renews TLS certificates, reloads
the consuming service **only when a cert actually changed** (via `--deploy-hook`),
warns before expiry, and alerts on failure.

For VM-based TLS termination (nginx/haproxy). In Kubernetes, use cert-manager —
see [`k8s-gitops-platform`](../k8s-gitops-platform).

## Features

- Pre-flight **expiry check** per domain with a configurable warning window
- `certbot renew` with a **deploy hook** so reloads happen only on change
- **First-issuance** path for domains without a live cert yet
- Slack alerts on near-expiry and on failure
- `set -euo pipefail` + `trap ERR`; works with GNU or BSD `date`/`openssl`

## Usage

```bash
DOMAINS="db.example.com,api.example.com" \
  RELOAD_CMD="systemctl reload nginx" \
  WARN_DAYS=14 \
  SLACK_WEBHOOK=https://hooks.slack.com/... \
  ./cert-renew.sh
```

### Cron

```cron
# twice daily (Let's Encrypt's recommended cadence)
17 3,15 * * * DOMAINS="db.example.com" RELOAD_CMD="systemctl reload nginx" /opt/tls-cert-renew/cert-renew.sh 2>&1 | logger -t tls-renew
```

## Requirements

`certbot` (with the nginx plugin for first issuance), `openssl`, `curl`.
