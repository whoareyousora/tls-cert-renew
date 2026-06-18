#!/usr/bin/env bash
# tls-cert-renew — renew TLS certificates with certbot, reload the consuming
# service only when something actually changed, and alert on expiry/failure.
#
# Intended for hosts that terminate TLS outside Kubernetes (nginx/haproxy on a
# VM). For in-cluster certs use cert-manager (see the k8s-gitops-platform repo).
#
#   DOMAINS="db.example.com,api.example.com" \
#   RELOAD_CMD="systemctl reload nginx" \
#   ./cert-renew.sh
#
# Run daily from cron; certbot only renews when within the renewal window.
set -euo pipefail

DOMAINS="${DOMAINS:?set DOMAINS as a comma-separated list}"
RELOAD_CMD="${RELOAD_CMD:-systemctl reload nginx}"
WARN_DAYS="${WARN_DAYS:-14}"                       # warn if expiry is closer than this
LIVE_DIR="${LIVE_DIR:-/etc/letsencrypt/live}"
SLACK_WEBHOOK="${SLACK_WEBHOOK:-}"
log() { printf '%s %s\n' "$(date -u +%H:%M:%S)" "$*"; }

notify() {
  [[ -n "$SLACK_WEBHOOK" ]] && curl -fsS -X POST -H 'Content-type: application/json' \
    --data "{\"text\":\"[tls:$(hostname -s)] $1\"}" "$SLACK_WEBHOOK" >/dev/null 2>&1 || true
}
trap 'notify "cert-renew FAILED at line $LINENO"; exit 1' ERR

IFS=',' read -ra DOMAIN_ARR <<< "$DOMAINS"

# 1. Check current expiry for each domain and warn if close.
for d in "${DOMAIN_ARR[@]}"; do
  cert="${LIVE_DIR}/${d}/cert.pem"
  if [[ -f "$cert" ]]; then
    end_epoch="$(date -d "$(openssl x509 -enddate -noout -in "$cert" | cut -d= -f2)" +%s 2>/dev/null \
                 || date -jf "%b %d %T %Y %Z" "$(openssl x509 -enddate -noout -in "$cert" | cut -d= -f2)" +%s)"
    now_epoch="$(date +%s)"
    days_left=$(( (end_epoch - now_epoch) / 86400 ))
    log "$d expires in ${days_left} days"
    if (( days_left < WARN_DAYS )); then
      notify "certificate for ${d} expires in ${days_left} days"
    fi
  else
    log "no existing certificate for $d (first issuance)"
  fi
done

# 2. Attempt renewal. certbot is a no-op outside the renewal window.
#    --deploy-hook runs ONLY when a cert is actually renewed.
log "Running certbot renew"
if certbot renew --quiet --deploy-hook "$RELOAD_CMD"; then
  log "certbot renew completed"
else
  notify "certbot renew returned non-zero"
  exit 1
fi

# 3. First-issuance helper: request any domain that has no live cert yet.
for d in "${DOMAIN_ARR[@]}"; do
  if [[ ! -d "${LIVE_DIR}/${d}" ]]; then
    log "Requesting first certificate for $d"
    certbot certonly --non-interactive --agree-tos --nginx -d "$d" \
      --deploy-hook "$RELOAD_CMD" || notify "first issuance for ${d} failed"
  fi
done

log "OK"
