#!/usr/bin/env bash
# Bootstrap a local kind cluster with Argo CD and the IDP stack.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CLUSTER_NAME="${CLUSTER_NAME:-idp}"
ADVISOR_IMAGE="${ADVISOR_IMAGE:-ghcr.io/tukue/devsecops-advisor:0.1.0}"
ADVISOR_REPO="${ADVISOR_REPO:-https://github.com/tukue/devsecops-platform-agent.git}"

log() { printf '\n==> %s\n' "$*"; }

for cmd in kind kubectl docker git; do
  command -v "$cmd" >/dev/null || { echo "missing required command: $cmd" >&2; exit 1; }
done

log "Creating kind cluster '${CLUSTER_NAME}'"
kind get clusters 2>/dev/null | grep -qx "${CLUSTER_NAME}" \
  || kind create cluster --name "${CLUSTER_NAME}" --config "${REPO_ROOT}/clusters/kind/kind-config.yaml" --wait 120s
kubectl cluster-info --context "kind-${CLUSTER_NAME}" >/dev/null

log "Building advisor image (${ADVISOR_IMAGE})"
if docker image inspect "${ADVISOR_IMAGE}" >/dev/null 2>&1; then
  echo "image already present locally"
else
  tmpdir="$(mktemp -d)"
  trap 'rm -rf "${tmpdir}"' EXIT
  git clone --depth 1 "${ADVISOR_REPO}" "${tmpdir}/advisor"
  docker build -t "${ADVISOR_IMAGE}" "${tmpdir}/advisor"
fi

log "Loading image into kind"
kind load docker-image "${ADVISOR_IMAGE}" --name "${CLUSTER_NAME}"

log "Installing Argo CD"
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
kubectl -n argocd wait --for=condition=Available deployment --all --timeout=300s

log "Applying GitOps root (app-of-apps)"
kubectl apply -k "${REPO_ROOT}/gitops"

log "Waiting for applications to sync"
for app in platform applications ingress-nginx; do
  kubectl -n argocd wait --for=condition=Available deployment "argocd-${app}" --timeout=120s 2>/dev/null || true
done
sleep 10
kubectl -n argocd get applications 2>/dev/null || true

log "Access the advisor"
echo "  UI:      http://advisor.localtest.me  (after /etc/hosts: 127.0.0.1 advisor.localtest.me)"
echo "  Or:      kubectl -n ai-agents port-forward svc/devsecops-advisor 7860:80"
echo "  Argo CD: kubectl -n argocd port-forward svc/argocd-server 8080:443"
echo "  Admin:   \$(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)"
