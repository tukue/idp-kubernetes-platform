# Architecture, Design Approach & Use Cases

Self-service platform that ships AI agents to Kubernetes. Flagship workload: the **DevSecOps Advisor** ([tukue/devsecops-platform-agent](https://github.com/tukue/devsecops-platform-agent)).

---

## Use cases — what this platform solves

| # | Problem (before) | How the platform helps | Outcome |
|---|---|---|---|
| 1 | **Slow agent rollout** — deploying a new AI agent takes tickets, custom YAML, and platform-team review | Golden path: drop manifests under `apps/`, Argo CD reconciles | Minutes from merge to running agent |
| 2 | **Insecure snowflake agents** — each team hardens (or doesn't) differently; privileged containers, `:latest`, no probes | Conftest policy gate in CI + Pod Security `restricted` + baseline manifest shape | Every workload meets the same security bar before merge |
| 3 | **Config drift** — `kubectl apply` one-offs diverge from Git; nobody knows what's running | GitOps: Argo CD app-of-apps, automated sync, prune, self-heal | Cluster state always matches Git (audit trail = Git history) |
| 4 | **No local reproducibility** — can't demo or test platform changes without a cloud account | `make bootstrap` → kind + pinned Argo CD + apps in one command | Full platform demo on a laptop |
| 5 | **Unauthenticated AI endpoints** — Gradio/ML UIs exposed without edge auth | Ingress basic auth + bootstrap-generated secret; Service not meant to be public | Default-deny at the edge; credentials never in Git |
| 6 | **No ownership/routing** — when an agent misbehaves, nobody knows who owns it | Required `platform.example.com/owner` + `environment` labels (policy-enforced) | Every workload is attributable |
| 7 | **Manual environment setup** — new team needs namespaces, ingress, policies by hand | Declarative namespace (PSS restricted), NetworkPolicy, HPA, PDB baked into the golden path | Environments are code, not runbooks |
| 8 | **Unsafe supply chain** — scripts pull "latest" install manifests | Argo CD install pinned to version + sha256; images must be tagged/digested | Reproducible, verifiable installs |

**Primary users:** platform engineers (own the paved road) and AI/app developers (ship agents without learning the whole cluster).

---

## Design approach

### Principles

1. **Git is the only interface** — no `kubectl apply` for day-2 changes; PR → CI → merge → Argo CD sync.
2. **Golden path over gatekeeping** — a working, hardened baseline (Deployment + Service + Ingress + HPA + PDB + NetPol) so the secure path is the easy path.
3. **Policy as code, shift-left** — Conftest/OPA runs in CI on rendered manifests; violations fail the PR before anything reaches a cluster.
4. **Defense in depth** — CI policy + Pod Security `restricted` + NetworkPolicy + edge auth + least-privilege pod securityContext.
5. **Local-first, cloud-ready** — kind for demo/dev; same manifests promote to AKS/EKS (see [azure-platform-gitops](https://github.com/tukue/azure-platform-gitops) for the Azure reference).
6. **Composable, not monolithic** — Argo CD, ingress-nginx, Conftest are standard tools; the repo is the *composition*, not a custom PaaS.

### Decision record (summary)

| Decision | Choice | Why |
|---|---|---|
| GitOps engine | Argo CD app-of-apps | CNCF standard; AppProject bounds blast radius |
| Manifest tool | Kustomize | Native to kubectl; overlays without template sprawl |
| Policy engine | Conftest/OPA (CI) | Same Rego as Gatekeeper later; fast PR feedback |
| Local cluster | kind | Official K8s sig tool; no cloud cost |
| Edge auth | nginx basic auth | Works with stock Gradio (no app changes); secret from bootstrap |
| Workload shape | Fixed golden path | Consistency + policy compliance by construction |

### Trust boundaries

```
Untrusted                Trusted (cluster)
────────                 ──────────────────
Git PR ──► CI gate ──► Git main ──► Argo CD ──► workloads
              │                      │
         Conftest deny         AppProject whitelist
         (fail the PR)         (repos, namespaces)
```

- **CI** is the admission point for *content* (manifests must pass policy).
- **Argo CD AppProject** is the admission point for *source* (only this repo, only allowed namespaces).
- **Pod Security / securityContext** is the admission point for *runtime* (no privileged, non-root, read-only).
- **Ingress auth + NetworkPolicy** is the admission point for *network* (who can call the agent).

---

## Architecture diagram

### Logical view

```mermaid
flowchart TB
    subgraph Developer["Developer"]
        DEV[AI / app developer]
    end

    subgraph GitHub["GitHub"]
        PR[Pull request]
        CI[Actions: render + Conftest + shellcheck]
        GIT[(Git: source of truth)]
    end

    subgraph Cluster["Kubernetes (kind → AKS/EKS)"]
        subgraph Argo["Argo CD"]
            ROOT[app-of-apps root]
            APP_P[Application: platform]
            APP_A[Application: applications]
        end
        subgraph Platform["Platform layer"]
            ING[ingress-nginx]
        end
        subgraph Workloads["AI workloads"]
            NS[(namespace ai-agents<br/>PSS restricted)]
            ADV[devsecops-advisor<br/>Deploy / SVC / HPA / PDB / NetPol]
        end
        POL[NetworkPolicy + securityContext]
    end

    subgraph Edge["Edge"]
        AUTH[HTTP basic auth]
        UI[advisor.localtest.me]
    end

    DEV --> PR --> CI --> GIT
    GIT --> ROOT
    ROOT --> APP_P --> ING
    ROOT --> APP_A --> NS --> ADV
    UI --> AUTH --> ING --> ADV
    POL -.-> ADV
    CI -.->|deny on fail| PR
```

### Delivery flow (sequence)

```mermaid
sequenceDiagram
    participant D as Developer
    participant G as GitHub
    participant C as CI (Actions)
    participant A as Argo CD
    participant K as Kubernetes

    D->>G: PR: add/modify apps/** manifests
    G->>C: run validate workflow
    C->>C: kubectl kustomize (render)
    C->>C: conftest test (policy gate)
    C-->>G: pass / fail
    D->>G: merge to main
    G->>A: webhook / poll (new revision)
    A->>A: diff desired vs live
    A->>K: apply manifests (sync wave order)
    K->>K: schedule hardened pods
    A->>A: health check + self-heal on drift
```

### Component view

```
idp-kubernetes-platform/
├── clusters/kind/           Local cluster definition (ports 80/443)
├── gitops/                  Argo CD root: AppProject, repo ConfigMap,
│                            Application: platform, Application: applications
├── platform/                ingress-nginx (Helm via Argo Application)
├── apps/
│   └── devsecops-advisor/   Golden-path workload (8 manifests)
├── policies/kubernetes/     Conftest/OPA rules + unit tests
├── scripts/bootstrap-kind.sh  One-command local demo (pinned Argo CD + sha256)
├── docs/                    This document
├── Makefile                 bootstrap / render / policy / deploy / destroy
└── .github/workflows/       validate.yml (render, policy, shellcheck)
```

### Workload hardening (flagship agent)

Enforced by Conftest **and** Pod Security Standard `restricted`:

- non-root (uid 10001), no privilege escalation, all capabilities dropped
- read-only root filesystem (`emptyDir` for `/tmp` and model cache)
- CPU/memory requests + limits; startup, readiness, liveness probes
- pinned image tag or digest (no explicit or implicit `:latest`)
- `platform.example.com/owner` + `environment` labels
- NetworkPolicy: ingress only from `ingress-nginx`; egress DNS + HTTP(S) (cloud metadata IP blocked)
- ServiceAccount token not mounted
- Ingress basic auth; secret generated at bootstrap (never in Git)

### Environments

| Env | Cluster | Promotion |
|---|---|---|
| local | kind (`make bootstrap`) | manual `make deploy` |
| dev/stage/prod (future) | AKS via [azure-platform-gitops](https://github.com/tukue/azure-platform-gitops) | branch/path-based Argo CD Applications |

---

## Related repos

- [devsecops-platform-agent](https://github.com/tukue/devsecops-platform-agent) — the AI agent source (Dockerfile, Gradio app)
- [azure-platform-gitops](https://github.com/tukue/azure-platform-gitops) — Azure AKS reference platform (Terraform, Key Vault, enterprise policy); this repo is its cloud-agnostic, AI-workload-focused sibling
