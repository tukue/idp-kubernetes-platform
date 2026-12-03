# Architecture

Self-service platform that ships AI agents to Kubernetes. Flagship workload: the **DevSecOps Advisor** ([tukue/devsecops-platform-agent](https://github.com/tukue/devsecops-platform-agent)).

## Flow

```
Developer
   │  git push / PR
   ▼
GitHub Actions ──► render Kustomize + Conftest policy gate
   │
   ▼
Git (main) ◄──────────────┐
   │                      │ drift / prune
   ▼                      │
Argo CD (app-of-apps) ────┤
   │                      │
   ├─ platform/  ─────────┼──► ingress-nginx (Helm)
   │                      │
   └─ apps/      ─────────┼──► devsecops-advisor (Deployment/Service/Ingress/HPA/PDB/NetworkPolicy)
                          │
                     Kubernetes (kind locally, AKS/EKS later)
```

## Components

| Layer | Path | Tool |
|---|---|---|
| Local cluster | `clusters/kind/` | kind (ports 80/443) |
| GitOps root | `gitops/` | Argo CD app-of-apps + AppProject |
| Platform services | `platform/` | ingress-nginx via Argo Helm |
| Workloads | `apps/` | Kustomize |
| Policy gate | `policies/kubernetes/` | Conftest/OPA (CI + `make policy`) |
| Bootstrap | `scripts/bootstrap-kind.sh` | one-command local demo |

## Workload hardening (devsecops-advisor)

Enforced by Conftest policy **and** Pod Security Standard `restricted`:

- non-root (uid 10001), no privilege escalation, all capabilities dropped
- read-only root filesystem (`emptyDir` for `/tmp` and model cache)
- CPU/memory requests + limits, startup/readiness/liveness probes
- pinned image tag (no `:latest`)
- `platform.example.com/owner` + `environment` labels
- NetworkPolicy: ingress only from `ingress-nginx`, egress DNS + HTTP(S) (metadata IP blocked)
- ServiceAccount token not mounted

## Environments

| Env | Cluster | Promotion |
|---|---|---|
| local | kind (`make bootstrap`) | manual `make deploy` |
| dev/stage/prod (future) | AKS via [azure-platform-gitops](https://github.com/tukue/azure-platform-gitops) | branch/path-based Argo CD Applications |

## Related repos

- [devsecops-platform-agent](https://github.com/tukue/devsecops-platform-agent) — the AI agent source (Dockerfile, Gradio app)
- [azure-platform-gitops](https://github.com/tukue/azure-platform-gitops) — Azure AKS reference platform (Terraform, Key Vault, policy); this repo is its cloud-agnostic, AI-workload-focused sibling
