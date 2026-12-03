# IDP — Self-Service Platform for AI Agents on Kubernetes

A self-service Internal Developer Platform that ships **AI agents to Kubernetes** with GitOps delivery, policy guardrails, and hardened defaults.

**Flagship workload:** the [DevSecOps Advisor](https://github.com/tukue/devsecops-platform-agent) — an AI security advisor (Gradio) that classifies infrastructure findings and recommends remediation. [Live on Hugging Face Spaces](https://huggingface.co/spaces/Tukue/platform-eng-agent-advisor).

---

## What this platform solves (use cases)

| # | Problem | How this platform helps | Outcome |
|---|---|---|---|
| 1 | **Slow agent rollout** — deploying an AI agent takes tickets, custom YAML, and platform-team review | Golden path: manifests under `apps/`, Argo CD reconciles on merge | Minutes from merge to running agent |
| 2 | **Insecure snowflake agents** — each team hardens differently: privileged containers, `:latest`, no probes | Conftest policy gate in CI + Pod Security `restricted` + hardened baseline | Every workload meets the same security bar before merge |
| 3 | **Config drift** — one-off `kubectl apply` diverges from Git; nobody knows what's running | GitOps: Argo CD app-of-apps with automated sync, prune, self-heal | Cluster always matches Git; audit trail = Git history |
| 4 | **No local reproducibility** — can't demo the platform without a cloud account | `make bootstrap` → kind + pinned Argo CD + full stack | Complete platform demo on a laptop |
| 5 | **Unauthenticated AI endpoints** — Gradio/ML UIs exposed without edge auth | Ingress basic auth; credentials generated at bootstrap, never in Git | Default-deny at the edge |
| 6 | **Unknown ownership** — when an agent misbehaves, nobody knows who owns it | Policy-enforced `owner` + `environment` labels on every workload | Every workload is attributable |
| 7 | **Manual environment setup** — namespaces, ingress, policies by hand | Declarative namespace (PSS restricted), NetworkPolicy, HPA, PDB in the golden path | Environments are code, not runbooks |
| 8 | **Unsafe supply chain** — scripts pull floating "latest" install manifests | Argo CD install pinned to version + sha256; images must be tagged/digested | Reproducible, verifiable installs |

**Primary users:** platform engineers (own the paved road) and AI/app developers (ship agents without learning the whole cluster).

---

## Architecture diagram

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

### Delivery flow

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

### ASCII overview

```
Developer ──► GitHub PR ──► CI (render + Conftest) ──► merge main
                                                                    │
                                                                    ▼
                                              Git (source of truth) ◄── drift / prune
                                                                    │
                                                                    ▼
                                              Argo CD (app-of-apps) ──┤
                                                                    │
                                                    ┌───────────────┴───────────────┐
                                                    ▼                               ▼
                                          platform/ (ingress-nginx)        apps/ (devsecops-advisor)
                                                    │                               │
                                                    └───────────► Kubernetes ◄──────┘
                                                                     │
                                                              kind (local) / AKS (cloud)
```

---

## Design approach

### Principles

1. **Git is the only interface** — no `kubectl apply` for day-2 changes; PR → CI → merge → Argo CD sync.
2. **Golden path over gatekeeping** — a working, hardened baseline (Deployment + Service + Ingress + HPA + PDB + NetPol) so the secure path is the easy path.
3. **Policy as code, shift-left** — Conftest/OPA runs in CI on rendered manifests; violations fail the PR before anything reaches a cluster.
4. **Defense in depth** — CI policy + Pod Security `restricted` + NetworkPolicy + edge auth + least-privilege pod securityContext.
5. **Local-first, cloud-ready** — kind for demo/dev; same manifests promote to AKS/EKS (see [azure-platform-gitops](https://github.com/tukue/azure-platform-gitops)).
6. **Composable, not monolithic** — Argo CD, ingress-nginx, Conftest are standard tools; this repo is the *composition*, not a custom PaaS.

### Key decisions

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

- **CI** — admission for *content* (manifests must pass policy)
- **Argo CD AppProject** — admission for *source* (only this repo, only allowed namespaces)
- **Pod Security / securityContext** — admission for *runtime* (no privileged, non-root, read-only)
- **Ingress auth + NetworkPolicy** — admission for *network* (who can call the agent)

---

## Why (before / after)

| Without a platform | With this platform |
|---|---|
| Tickets to deploy an agent | Golden path: manifests in `apps/`, Argo CD does the rest |
| Insecure snowflake deployments | Conftest policy gate + Pod Security `restricted` |
| Manual cluster setup | `make bootstrap` → kind + Argo CD + apps in one command |
| Drift between Git and cluster | Argo CD automated sync, prune, self-heal |

---

## Quick start (local demo)

**Prereqs:** `kind`, `kubectl`, `docker`, `git`

```bash
make bootstrap
```

This will:

1. Create a local `kind` cluster (ports 80/443 mapped)
2. Build the advisor image from [devsecops-platform-agent](https://github.com/tukue/devsecops-platform-agent) and load it into kind
3. Install Argo CD (pinned version + sha256 verified)
4. Create the ingress basic-auth secret (credentials printed once)
5. Apply the GitOps root — Argo CD reconciles `platform/` (ingress-nginx) and `apps/` (advisor)

Then:

```bash
# Access the advisor UI (basic auth — credentials printed by make bootstrap)
kubectl -n ai-agents port-forward svc/devsecops-advisor 7860:80
open http://localhost:7860   # port-forward bypasses ingress auth; local debug only

# Argo CD UI
kubectl -n argocd port-forward svc/argocd-server 8080:443
# password:
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d
```

Or use the ingress (requires basic auth): add `127.0.0.1 advisor.localtest.me` to `/etc/hosts` → http://advisor.localtest.me

> **Auth:** the Gradio app has no built-in login. Ingress enforces HTTP basic auth via the `devsecops-advisor-auth` secret (created by `make bootstrap`; credentials printed once). Do not expose the Service without the Ingress. App-level auth is on the roadmap.

---

## Repository layout

```
idp-kubernetes-platform/
├── clusters/kind/          # kind cluster config (local demo)
├── gitops/                 # Argo CD app-of-apps root (AppProject, Applications)
├── platform/               # platform services (ingress-nginx via Helm)
├── apps/
│   └── devsecops-advisor/  # flagship AI agent: Deploy/SVC/Ingress/HPA/PDB/NetPol
├── policies/kubernetes/    # Conftest/OPA policy-as-code (CI gate)
├── scripts/bootstrap-kind.sh
├── docs/architecture.md    # extended diagrams & design notes
├── Makefile
└── .github/workflows/validate.yml
```

---

## Guardrails

Policy runs in CI on every PR (`make policy` locally):

- no `:latest` tags (explicit or implicit) — pinned tags or digests only
- read-only root filesystem, non-root, no privilege escalation, drop ALL caps
- CPU/memory requests **and** limits required
- startup, readiness, and liveness probes required
- owner + environment labels required on every workload

All policy checks must pass before merge.

---

## CI

`validate.yml` runs on every PR touching platform paths:

1. **Render** — `kubectl kustomize` for `gitops/`, `platform/`, `apps/`
2. **Policy** — Conftest unit tests + rendered-manifest gate
3. **Shellcheck** — bootstrap script lint

---

## Commands

| Command | What it does |
|---|---|
| `make bootstrap` | Full local demo: kind + image + Argo CD + apps |
| `make render` | Validate all Kustomize trees render |
| `make policy` | Run Conftest against unit tests + rendered apps |
| `make validate` | render + policy |
| `make deploy` | Apply GitOps root to current cluster |
| `make destroy` | Delete the kind cluster |

---

## Roadmap

- [ ] GHCR image build workflow (auto-build advisor image on agent release)
- [ ] Second AI agent onboarded via the same golden path
- [ ] External Secrets + sealed secrets for agent config
- [ ] Prometheus/Grafana stack + agent `/metrics`
- [ ] Kyverno admission webhook (runtime enforcement, not just CI)
- [ ] dev/stage/prod promotion via Argo CD ApplicationSets
- [ ] Backstage service catalog

---

## Related repos

- **[devsecops-platform-agent](https://github.com/tukue/devsecops-platform-agent)** — AI agent source code
- **[azure-platform-gitops](https://github.com/tukue/azure-platform-gitops)** — Azure AKS reference platform (Terraform, Key Vault, enterprise policy); patterns ported from there

---

## License

MIT
