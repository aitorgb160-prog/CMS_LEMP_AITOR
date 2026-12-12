#!/bin/bash

cd "$(dirname "$0")/.."

source <(grep -E '^(HOST_HTTPS_PORT|WPSCAN_API_TOKEN)=' .env)

HOST_IP=$(ip route show default | awk '{print $3; exit}')

echo "Analizando https://$HOST_IP:$HOST_HTTPS_PORT"

wpscan --url "https://$HOST_IP:$HOST_HTTPS_PORT" \
  --disable-tls-checks \
  --force \
  --enumerate vp,vt,u \
  --api-token "$WPSCAN_API_TOKEN" \
  --format cli-no-colour \
  --output "audit/wpscan-$1.txt"