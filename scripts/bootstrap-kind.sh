#!/usr/bin/env bash
# Bootstrap a local kind cluster with Argo CD and the IDP stack.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CLUSTER_NAME="${CLUSTER_NAME:-idp}"
ADVISOR_IMAGE="${ADVISOR_IMAGE:-ghcr.io/tukue/devsecops-advisor:0.1.0}"
ADVISOR_REPO="${ADVISOR_REPO:-https://github.com/tukue/devsecops-platform-agent.git}"

# Pin Argo CD install manifest (supply-chain: immutable tag + checksum).
ARGOCD_VERSION="v2.13.3"
ARGOCD_MANIFEST_URL="https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION}/manifests/install.yaml"
ARGOCD_MANIFEST_SHA256="0940f3f92ee6b91141cefc5368b1379aed0aef898186879ea2ca5f2607ee2617"

tmpdir=""
cleanup() {
  if [ -n "${tmpdir}" ] && [ -d "${tmpdir}" ]; then
    rm -rf "${tmpdir}"
  fi
}
trap cleanup EXIT

log() { printf '\n==> %s\n' "$*"; }

for cmd in kind kubectl docker git curl sha256sum; do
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
  git clone --depth 1 "${ADVISOR_REPO}" "${tmpdir}/advisor"
  docker build -t "${ADVISOR_IMAGE}" "${tmpdir}/advisor"
fi

log "Loading image into kind"
kind load docker-image "${ADVISOR_IMAGE}" --name "${CLUSTER_NAME}"

log "Installing Argo CD ${ARGOCD_VERSION}"
tmpdir="${tmpdir:-$(mktemp -d)}"
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
curl --fail --location --silent --show-error \
  --output "${tmpdir}/argocd-install.yaml" \
  "${ARGOCD_MANIFEST_URL}"
echo "${ARGOCD_MANIFEST_SHA256}  ${tmpdir}/argocd-install.yaml" | sha256sum --check
kubectl apply -n argocd -f "${tmpdir}/argocd-install.yaml"
kubectl -n argocd wait --for=condition=Available deployment --all --timeout=300s

log "Creating advisor basic-auth secret (ingress)"
if ! kubectl -n ai-agents get secret devsecops-advisor-auth >/dev/null 2>&1; then
  kubectl create namespace ai-agents --dry-run=client -o yaml | kubectl apply -f -
  ADVISOR_PASSWORD="$(openssl rand -base64 18 | tr -d '/+=' | cut -c1-16)"
  # htpasswd-compatible bcrypt entry; ingress-nginx auth-secret expects key "auth"
  if command -v htpasswd >/dev/null 2>&1; then
    AUTH_LINE="$(htpasswd -nbB advisor "${ADVISOR_PASSWORD}")"
  else
    # Fallback: openssl apr1 (md5) — accepted by ingress-nginx
    AUTH_LINE="advisor:$(openssl passwd -apr1 "${ADVISOR_PASSWORD}")"
  fi
  kubectl -n ai-agents create secret generic devsecops-advisor-auth \
    --from-literal=auth="${AUTH_LINE}" \
    --dry-run=client -o yaml | kubectl apply -f -
  echo "  Advisor UI credentials: advisor / ${ADVISOR_PASSWORD}"
else
  echo "  auth secret already exists (credentials not re-printed)"
fi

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
echo "  Or:      kubectl -n ai-agents port-forward svc/devsecops-advisor 7860:80  (bypasses ingress auth — local debug only)"
echo "  Argo CD: kubectl -n argocd port-forward svc/argocd-server 8080:443"
echo "  Admin:   \$(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)"
