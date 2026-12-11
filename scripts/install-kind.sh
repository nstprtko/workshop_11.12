#!/usr/bin/env bash
# Installs kind v0.33.0 into /usr/local/bin, creates the cluster from kubernetes/kind-config.yaml
# (unless a cluster named kind exists), then builds both images and loads them into the cluster.
# Last it installs Helm v4.3.3 (skipped when that version is already installed).
# Writes /usr/local/bin/kind, /usr/local/bin/helm, files in /tmp, ~/.kube/config, the Docker images and the kind node.
# Writes nothing into your repo. Safe to run twice.
set -euo pipefail

[ "$(uname -m)" = x86_64 ] || { echo "This script is for x86_64"; exit 1; }

root="$(git rev-parse --show-toplevel)" || { echo "Run this inside your repo (a Codespace of it)."; exit 1; }
cd "${root}"
[ -f kubernetes/kind-config.yaml ] || { echo "kubernetes/kind-config.yaml is missing: copy it as in the Meeting 11 block of the README."; exit 1; }
for dockerfile in services/tasks-api/Dockerfile services/title-normalizer/Dockerfile; do
  [ -f "${dockerfile}" ] || { echo "${dockerfile} is missing: copy it as in the Meeting 4 and Meeting 7 blocks of the README."; exit 1; }
done

V=v0.33.0
SHA=aee6151561422756b764a4ae28e7f44cda5af5a9eead3cc9985112b1de8d8e0d

echo "== 1/7 install kind"
curl -fsSL -o /tmp/kind "https://github.com/kubernetes-sigs/kind/releases/download/${V}/kind-linux-amd64"
echo "${SHA}  /tmp/kind" | sha256sum -c -
sudo install -m 0755 /tmp/kind /usr/local/bin/kind
kind version

echo "== 2/7 create the cluster from kubernetes/kind-config.yaml (skipped when a cluster named kind exists)"
clusters="$(kind get clusters)"
if grep -qx kind <<<"${clusters}"; then
  echo "cluster kind exists, skipped"
else
  kind create cluster --config kubernetes/kind-config.yaml --wait 5m
fi

echo "== 3/7 build tasks-api:local"
docker build -t tasks-api:local services/tasks-api

echo "== 4/7 build title-normalizer:local"
docker build -t title-normalizer:local services/title-normalizer

echo "== 5/7 save both images to /tmp"
docker image save --platform linux/amd64 --output /tmp/tasks-api.tar tasks-api:local
docker image save --platform linux/amd64 --output /tmp/title-normalizer.tar title-normalizer:local

echo "== 6/7 load both images into the cluster"
kind load image-archive /tmp/tasks-api.tar
kind load image-archive /tmp/title-normalizer.tar

kubectl get nodes

echo "== 7/7 install Helm (skipped when helm v4.3.3 is already installed)"
HV=v4.3.3
HSHA=6cdf79e68da335e67f615c89c9ff090ff4733dbfef5ee8fd5f93ffbdd7460656
installed="$(helm version --short 2>/dev/null || true)"
if [ "${installed%%+*}" = "${HV}" ]; then
  echo "helm ${HV} is installed, skipped"
else
  helm_status=0
  helm_dir="$(mktemp -d)" &&
    curl -fsSL -o "${helm_dir}/helm.tgz" "https://get.helm.sh/helm-${HV}-linux-amd64.tar.gz" &&
    echo "${HSHA}  ${helm_dir}/helm.tgz" | sha256sum -c - &&
    tar -xzf "${helm_dir}/helm.tgz" -C "${helm_dir}" &&
    sudo install -m 0755 "${helm_dir}/linux-amd64/helm" /usr/local/bin/helm &&
    helm version || helm_status=1
  if [ "${helm_status}" -ne 0 ]; then
    echo "Helm failed: run this script again"
    exit 1
  fi
fi
