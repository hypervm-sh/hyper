#!/usr/bin/env bash
# Serve the E2E test image from a local registry mirror so the integration
# suite does not pull it anonymously from public.ecr.aws on every run (shared
# runner IPs hit ECR Public's "toomanyrequests: Data limit exceeded").
#
# The image is kept as an OCI layout in $HYPER_E2E_IMAGE_CACHE (persisted by
# actions/cache) and pulled from upstream only when that cache is cold. It is
# pushed to a local docker-registry, and a registries.conf.d mirror entry makes
# every `docker://<registry>/...` pull try the local copy first. The tests and
# Hyper.Img.OciLoader are unchanged: they still pull the upstream ref, so a
# mirror miss falls through to the real registry instead of failing.
#
# Run after the host is provisioned (skopeo installed), with passwordless sudo.
set -euo pipefail

images=(
  "${HYPER_E2E_IMAGE:-public.ecr.aws/docker/library/alpine:3.19}"
  "${HYPER_E2E_PYTHON_IMAGE:-public.ecr.aws/docker/library/python:3.12-alpine3.19}"
)
cache="${HYPER_E2E_IMAGE_CACHE:?set HYPER_E2E_IMAGE_CACHE to the cached OCI layout dir}"
mirror=127.0.0.1:5000

layout_of() {
  local path="${1#*/}"
  echo "$cache/${path/://}"
}

# Seeding a cold cache is itself an upstream pull, which the same rate limit can
# refuse. ECR's docker/library/* republishes Docker Hub's official images with
# identical digests, so Docker Hub (a separate quota) is an exact fallback.
#
# --multi-arch all keeps the index: the loader picks the entry for the node's
# architecture, so a single-arch copy would not be a faithful stand-in.
seed() {
  local image="$1" layout src
  layout="$(layout_of "$image")"
  if [[ -e "$layout/index.json" ]]; then
    return
  fi

  local sources=("docker://$image")
  if [[ $image == public.ecr.aws/docker/library/* ]]; then
    sources+=("docker://docker.io/library/${image#public.ecr.aws/docker/library/}")
  fi

  for src in "${sources[@]}"; do
    rm -rf "$layout" && mkdir -p "$layout"
    if skopeo copy --multi-arch all --retry-times 3 "$src" "oci:$layout:${image##*:}"; then
      return
    fi
    echo "seeding from $src failed; trying the next source" >&2
  done
  echo "could not seed $image from any source" >&2
  return 1
}

for image in "${images[@]}"; do
  seed "$image"
done

export DEBIAN_FRONTEND=noninteractive
sudo apt-get install -y docker-registry
# The packaged config enables htpasswd auth and listens on every interface;
# replace it with an unauthenticated, loopback-only one.
sudo tee /etc/docker/registry/config.yml >/dev/null <<EOF
version: 0.1
storage:
  filesystem:
    rootdirectory: /var/lib/docker-registry
http:
  addr: $mirror
EOF
sudo systemctl restart docker-registry
for _ in $(seq 1 30); do
  curl -fsS "http://$mirror/v2/" >/dev/null 2>&1 && break
  sleep 1
done

sudo mkdir -p /etc/containers/registries.conf.d
for image in "${images[@]}"; do
  registry="${image%%/*}"
  skopeo copy --multi-arch all --dest-tls-verify=false \
    "oci:$(layout_of "$image"):${image##*:}" "docker://$mirror/${image#*/}"

  sudo tee "/etc/containers/registries.conf.d/50-hyper-e2e-mirror-$registry.conf" >/dev/null <<EOF
[[registry]]
prefix = "$registry"
location = "$registry"

[[registry.mirror]]
location = "$mirror"
insecure = true
EOF

  echo "mirroring $registry via $mirror (seeded with $image)"
done
