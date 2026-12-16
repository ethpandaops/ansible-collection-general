#!/bin/sh
set -eu
sleep 10

# Exponential backoff configuration
BACKOFF_DELAY=30       # Start with 30 seconds
MAX_BACKOFF_DELAY=300  # Max 5 minutes

while true; do
  TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' INT TERM EXIT
  echo "Fetching ${WILDCARD_CERT_URL}"
  if curl -fsS -o "${TMP}/bundle.enc" "${WILDCARD_CERT_URL}"; then
    BACKOFF_DELAY=30
    
    # decrypt (matches issuer's openssl enc -aes-256-cbc -salt)
    openssl enc -d -aes-256-cbc -pass env:WILDCARD_CERT_PSK \
      -in "${TMP}/bundle.enc" -out "${TMP}/bundle.tar.gz"

    EXTD="$(mktemp -d)"
    tar -xzf "${TMP}/bundle.tar.gz" -C "${EXTD}"

    NEWCRT="${EXTD}/${WILDCARD_CERT_NAME}.crt"
    NEWKEY="${EXTD}/${WILDCARD_CERT_NAME}.key"
    NEWCHN="${EXTD}/${WILDCARD_CERT_NAME}.chain.pem"

    CURCRT="/etc/nginx/certs/${WILDCARD_CERT_NAME}.crt"
    CURKEY="/etc/nginx/certs/${WILDCARD_CERT_NAME}.key"
    CURCHN="/etc/nginx/certs/${WILDCARD_CERT_NAME}.chain.pem"

    newcrt_hash="$(sha256sum "$NEWCRT" | awk '{print $1}')"
    newkey_hash="$(sha256sum "$NEWKEY" | awk '{print $1}')"
    newchn_hash="$(sha256sum "$NEWCHN" 2>/dev/null | awk '{print $1}' || true)"

    curcrt_hash="$(sha256sum "$CURCRT" 2>/dev/null | awk '{print $1}' || true)"
    curkey_hash="$(sha256sum "$CURKEY" 2>/dev/null | awk '{print $1}' || true)"
    curchn_hash="$(sha256sum "$CURCHN" 2>/dev/null | awk '{print $1}' || true)"

    if [ "$newcrt_hash" = "$curcrt_hash" ] && \
      [ "$newkey_hash" = "$curkey_hash" ] && \
      [ "$newchn_hash" = "$curchn_hash" ]; then
      echo "Cert/key/chain unchanged; no reload."
    else
      echo "Updating cert/key/chain; reloading nginx-proxy."
      chown "${CERT_UID}:${CERT_GID}" "$NEWCRT" "$NEWKEY" "$NEWCHN" 2>/dev/null || true
      chmod 0644 "$NEWCRT" "$NEWCHN"
      chmod 0600 "$NEWKEY"

      mv -f "$NEWCRT" "$CURCRT"
      mv -f "$NEWKEY" "$CURKEY"
      mv -f "$NEWCHN" "$CURCHN" || true

      # Link every vhost to the cert now. The linker runs this script only
      # when the vhosts change, so a cert that arrives after the linker's
      # first run, as on a new host, would otherwise never be linked.
      if [ -f /etc/nginx/certs/wildcard-symlinks.sh ]; then
        sh /etc/nginx/certs/wildcard-symlinks.sh || true
      fi

      if command -v docker >/dev/null 2>&1; then
        # docker-gen gives a vhost TLS only if its cert exists when it
        # renders, so render again; it reloads nginx-proxy if that changes.
        if [ -n "${NGINX_PROXY_GEN_NAME:-}" ]; then
          docker kill -s HUP "${NGINX_PROXY_GEN_NAME}" >/dev/null 2>&1 || true
        fi
        docker kill -s HUP "${NGINX_PROXY_NAME}" >/dev/null 2>&1 || true
      fi
    fi

    rm -rf "$EXTD"
    
    sleep "${FETCH_INTERVAL}"
  else
    # Request failed, use exponential backoff
    echo "Failed to fetch certificate, waiting ${BACKOFF_DELAY} seconds before retry..."
    sleep "${BACKOFF_DELAY}"
    
    # Double the delay for next failure, up to max
    BACKOFF_DELAY=$((BACKOFF_DELAY * 2))
    if [ "${BACKOFF_DELAY}" -gt "${MAX_BACKOFF_DELAY}" ]; then
      BACKOFF_DELAY="${MAX_BACKOFF_DELAY}"
    fi
  fi
done
