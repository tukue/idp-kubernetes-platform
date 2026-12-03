# IDP — Self-Service Platform for AI Agents on Kubernetes

A self-service Internal Developer Platform that ships **AI agents to Kubernetes** with GitOps delivery, policy guardrails, and hardened defaults.

**Flagship workload:** the [DevSecOps Advisor](https://github.com/tukue/devsecops-platform-agent) — an AI security advisor (Gradio) that classifies infrastructure findings and recommends remediation. [Live on Hugging Face Spaces](https://huggingface.co/spaces/Tukue/platform-eng-agent-advisor).

## Why

| Without a platform | With this platform |
|---|---|
| Tickets to deploy an agent | Golden path: manifests in `apps/`, Argo CD does the rest |
| Insecure snowflake deployments | Conftest policy gate + Pod Security `restricted` |
| Manual cluster setup | `make bootstrap` → kind + Argo CD + apps in one command |
| Drift between Git and cluster | Argo CD automated sync, prune, self-heal |

## Quick start (local demo)

**Prereqs:** `kind`, `kubectl`, `docker`, `git`

```bash
make bootstrap
```

This will:

1. Create a local `kind` cluster (ports 80/443 mapped)
2. Build the advisor image from [devsecops-platform-agent](https://github.com/tukue/devsecops-platform-agent) and load it into kind
3. Install Argo CD
4. Apply the GitOps root — Argo CD reconciles `platform/` (ingress-nginx) and `apps/` (advisor)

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
├── docs/architecture.md
├── Makefile
└── .github/workflows/validate.yml
```

See [docs/architecture.md](docs/architecture.md) for the full design.

## Guardrails

Policy runs in CI on every PR (`make policy` locally):

- no `:latest` tags (explicit or implicit) — pinned tags or digests only
- read-only root filesystem, non-root, no privilege escalation, drop ALL caps
- CPU/memory requests **and** limits required
- startup, readiness, and liveness probes required
- owner + environment labels required on every workload

All policy checks must pass before merge.

## CI

`validate.yml` runs on every PR touching platform paths:

1. **Render** — `kubectl kustomize` for `gitops/`, `platform/`, `apps/`
2. **Policy** — Conftest unit tests + rendered-manifest gate
3. **Shellcheck** — bootstrap script lint

## Commands

| Command | What it does |
|---|---|
| `make bootstrap` | Full local demo: kind + image + Argo CD + apps |
| `make render` | Validate all Kustomize trees render |
| `make policy` | Run Conftest against unit tests + rendered apps |
| `make validate` | render + policy |
| `make deploy` | Apply GitOps root to current cluster |
| `make destroy` | Delete the kind cluster |

## Roadmap

- [ ] GHCR image build workflow (auto-build advisor image on agent release)
- [ ] Second AI agent onboarded via the same golden path
- [ ] External Secrets + sealed secrets for agent config
- [ ] Prometheus/Grafana stack + agent `/metrics`
- [ ] Kyverno admission webhook (runtime enforcement, not just CI)
- [ ] dev/stage/prod promotion via Argo CD ApplicationSets
- [ ] Backstage service catalog

## Related repos

- **[devsecops-platform-agent](https://github.com/tukue/devsecops-platform-agent)** — AI agent source code
- **[azure-platform-gitops](https://github.com/tukue/azure-platform-gitops)** — Azure AKS reference platform (Terraform, Key Vault, enterprise policy); patterns ported from there

## License

MIT
