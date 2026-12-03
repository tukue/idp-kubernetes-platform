# IDP — Self-Service Internal Developer Platform on Kubernetes

An **Internal Developer Platform (IDP)** that gives engineering teams a golden path to ship software on Kubernetes — self-service, governed, and without waiting on a platform team.

## What is a Self-Service IDP?

An Internal Developer Platform is the layer between your infrastructure and your developers. Instead of opening tickets to get environments, databases, or deployments, developers self-serve through paved roads:

- **Self-service provisioning** — spin up namespaces, environments, and services on demand
- **Golden paths** — opinionated templates so every service is deployed the same, secure way
- **Guardrails, not gatekeepers** — policy and security are enforced automatically in the background
- **Built-in developer experience** — logs, metrics, traces, and previews out of the box

## Why?

| Without an IDP | With an IDP |
|---|---|
| Tickets and manual requests | Self-service, minutes not days |
| Snowflake deployments | Standardized golden paths |
| Security bolted on later | Policy-as-code baked in |
| Platform team is a bottleneck | Platform team builds product, not tickets |

## Architecture

```
┌─────────────────────────────────────────────────────────────┐
│                     Developer Experience                    │
│        CLI · Web Portal · Git · Backstage (optional)        │
└────────────────────────────┬────────────────────────────────┘
                             │
┌────────────────────────────▼────────────────────────────────┐
│                     Control Plane (API)                     │
│        Catalog · Templates · Environments · RBAC            │
└───────┬─────────────────────┬─────────────────────┬─────────┘
        │                     │                     │
┌───────▼───────┐   ┌─────────▼─────────┐   ┌───────▼────────┐
│  Provisioning │   │  Delivery (GitOps)│   │  Policies      │
│  (namespaces, │   │  (Argo CD / Flux) │   │  (OPA/Gatekeep.│
│   resources)  │   │                   │   │   Kyverno)     │
└───────┬───────┘   └─────────┬─────────┘   └───────┬────────┘
        │                     │                     │
┌───────▼─────────────────────▼─────────────────────▼─────────┐
│                    Kubernetes Clusters                       │
│   Workloads · Ingress · Secrets · Observability · RBAC      │
└─────────────────────────────────────────────────────────────┘
```

## Core Capabilities

### 1. Self-Service Environments
Developers create preview, staging, and production environments on demand — each isolated with its own namespace, quotas, and network policies.

### 2. Service Scaffolding (Golden Paths)
Spin up a new service from a template with CI/CD, monitoring, and security defaults already wired in.

### 3. GitOps Delivery
All changes flow through Git. Argo CD (or Flux) reconciles the desired state onto the cluster — auditable, revertible, reproducible.

### 4. Policy & Guardrails
- Admission control with OPA/Gatekeeper or Kyverno
- Required labels, resource limits, and security contexts
- Network policies and Pod Security Standards
- No direct `kubectl` access to production

### 5. Built-in Observability
Metrics, logs, and traces provisioned automatically for every service (Prometheus, Grafana, Loki, OpenTelemetry).

## Developer Workflow

```bash
# 1. Scaffold a new service
idp new service my-api --template spring-boot

# 2. Create a preview environment for a pull request
idp env create pr-123 --from main

# 3. Deploy to staging (merged to main = auto-deploy)
git push origin main

# 4. Promote to production
idp promote my-api --env production --version v1.4.2
```

## Tech Stack (Reference)

| Layer | Options |
|---|---|
| Orchestration | Kubernetes (EKS / GKE / AKS / bare metal) |
| GitOps | Argo CD, Flux |
| Provisioning | Crossplane, Helm, Kustomize, Terraform |
| Policy | OPA Gatekeeper, Kyverno |
| Developer Portal | Backstage (optional) |
| Observability | Prometheus, Grafana, Loki, Tempo |
| Secrets | External Secrets Operator, SOPS, Vault |
| Service Mesh (optional) | Istio, Linkerd |

## Getting Started

```bash
git clone https://github.com/tukue/idp-kubernetes-platform.git
cd idp-kubernetes-platform

# Prerequisites: kubectl, helm, a reachable Kubernetes cluster

# Install the platform components
helm install idp ./charts/idp --namespace idp-system --create-namespace

# Verify
kubectl get pods -n idp-system
```

## Repository Layout

```
idp-kubernetes-platform/
├── README.md
├── charts/                  # Helm charts for platform components
├── templates/               # Golden-path service templates
├── policies/                # Policy-as-code definitions
├── environments/            # Environment blueprints (dev/stage/prod)
├── gitops/                  # Argo CD / Flux configurations
└── docs/                    # Architecture & user documentation
```

## Roadmap

- [ ] Self-service environment API
- [ ] Service catalog & scaffolding
- [ ] GitOps integration (Argo CD)
- [ ] Policy enforcement (Kyverno / Gatekeeper)
- [ ] Backstage developer portal
- [ ] Cost visibility per team/service
- [ ] Ephemeral PR preview environments

## License

MIT
