#!/usr/bin/env bash
#
# Compare the image names netlab expects with the Docker images on this host.
#
set -uo pipefail

if ! command -v netlab >/dev/null 2>&1; then
  echo "netlab not found on PATH. Run setup/bootstrap-ubuntu.sh first." >&2
  exit 1
fi

docker_cmd=(docker)
if ! command -v docker >/dev/null 2>&1; then
  echo "docker not installed." >&2
  exit 1
fi
if ! docker info >/dev/null 2>&1; then
  docker_cmd=(sudo docker)
fi

echo "== netlab expects =="
for d in iol ioll2 eos crpd fortios frr; do
  printf '\n[%s]\n' "$d"
  if ! netlab show images -d "$d" 2>/dev/null; then
    echo "  (could not query image for device '$d')"
  fi
done

echo
echo "== docker has =="
"${docker_cmd[@]}" images \
  --format 'table {{.Repository}}:{{.Tag}}\t{{.ID}}\t{{.Size}}' 2>/dev/null \
  | grep -Ei 'REPOSITORY|ceos|crpd|cisco_iol|cisco_vios|vjunos|vsrx|fortios|frr' \
  || echo "  no matching vendor images found"

cat <<'EOF'

If netlab's expected tag differs from what you imported, either:
  - edit the image tag in defaults.yml, or
  - retag the image to match netlab, e.g.
      docker tag vrnetlab/cisco_iol:26.02.02 vrnetlab/cisco_iol:26.02.01
      docker tag ceos:4.37.1F ceos:4.37.0F
      docker tag vr-fortios:7.6.8 vrnetlab/vr-fortios:7.6.8
EOF
