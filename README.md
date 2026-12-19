# Securing Kubernetes Workloads via Kyverno Policy Enforcement & Observability

![Kubernetes](https://img.shields.io/badge/Kubernetes-v1.30.14-326CE5?logo=kubernetes&logoColor=white)
![Kyverno](https://img.shields.io/badge/Kyverno-v1.13.4-blue)
![Helm](https://img.shields.io/badge/Helm-v3-0F1689?logo=helm&logoColor=white)
![CI](https://img.shields.io/badge/CI-GitHub%20Actions-2088FF?logo=githubactions&logoColor=white)

An end-to-end **Kubernetes Policy-as-Code** and **DevSecOps governance** implementation built with **Kyverno** (HA deployment), **Policy Reporter**, and a **GitOps CI validation pipeline**.

This project replaces manual manifest reviews with automated admission guardrails, secure default mutations, multi-tenant namespace baseline generation, safe `Audit` → `Enforce` rollout, real-time compliance visibility, and automated CLI testing in GitHub Actions.

---

## Architecture

```mermaid
flowchart LR
    Dev["DevOps Engineer / CI"] -->|"kubectl / Helm / Git PR"| API["Kubernetes API Server (v1.30)"]
    API -->|"Mutating & Validating Webhooks"| Kyverno["Kyverno HA Engine (kyverno ns)"]
    subgraph Kyverno ["Kyverno HA Engine (namespace: kyverno)"]
        AC["Admission Controller (x3)"]
        BC["Background Controller (x2)"]
        RC["Reports Controller (x2)"]
        CC["Cleanup Controller (x1)"]
    end
    AC -->|"Allow / Mutate / Deny"| App["App Namespaces (vprofileapp)"]
    BC -->|"Generate NetPol, Quota, LimitRange, Secret"| App
    RC -->|"PolicyReport & ClusterPolicyReport"| PR["Policy Reporter + Kyverno Plugin"]
    PR --> UI["Policy Reporter UI & Metrics"]
    PR -.->|"Optional Webhooks"| Alerts["Slack / PagerDuty"]
```

---

## Key Features

- **HA Kyverno Deployment (Helm `3.3.7` / App `v1.13.4`)**:
  - `3` admission controller replicas, `2` background controllers, `2` reports controllers, and `1` cleanup controller.
  - System & infrastructure namespaces excluded via both webhook `namespaceSelector` and `resourceFilters` (`kube-system`, `kyverno`, `kube-flannel`, `metallb-system`, `ingress-nginx`, `local-path-storage`, `policy-reporter`, `awx`).
  - `PolicyException` (`kyverno.io/v2`) enabled and scoped strictly to the `kyverno` namespace.
- **Validation Policies (Pod Security Standards & Best Practices)**:
  - Disallow privileged containers & `allowPrivilegeEscalation`.
  - Require `runAsNonRoot: true`.
  - Require CPU & memory `requests` and `limits`.
  - Allow images only from trusted registries (`ghcr.io/*`, `quay.io/*`, `registry.k8s.io/*`, `docker.io/library/*`).
  - Require explicit image tags and disallow `:latest`.
  - Disallow `hostNetwork`, `hostPID`, `hostIPC`, and `hostPath` volumes.
  - Clear, developer-friendly violation messages on every rule.
- **Mutation Policies (Secure Defaults)**:
  - Inject `runAsNonRoot: true`, `readOnlyRootFilesystem: true`, and `allowPrivilegeEscalation: false` when missing.
  - Inject default container CPU/memory requests (`100m` / `128Mi`) and limits (`250m` / `256Mi`).
  - Inject standard governance labels (`team: platform`, `environment: dev`).
- **Generation Policies (Automated Namespace Baselines)**:
  - Auto-generate default-deny `NetworkPolicy`, `ResourceQuota`, and `LimitRange` for every new application namespace.
  - Clone & synchronize shared `regcred` image pull `Secret` from `kyverno` using least-privilege aggregated RBAC (`policies/rbac/kyverno-secrets-rbac.yaml`).
- **Policy Reporter & Observability**:
  - Real-time `PolicyReport` & `ClusterPolicyReport` visualization via Policy Reporter UI + Kyverno plugin.
  - Prometheus metrics enabled (`/metrics`).
  - Ready-to-enable Slack / PagerDuty webhook notification config filtered by priority.
- **GitOps & Policy-as-Code CI**:
  - Automated unit tests (`kyverno test`) and manifest checks (`kyverno apply`) via `scripts/validate-policies.sh`.
  - GitHub Actions workflow (`.github/workflows/kyverno-ci.yml`) triggered on Pull Requests and pushes to `main`.

---

## Repository Structure

```text
.
├── .github/workflows/
│   └── kyverno-ci.yml                 # Automated PR/push policy validation
├── helm/
│   ├── kyverno-values.yaml            # HA Kyverno configuration & exclusions
│   └── policy-reporter-values.yaml    # UI, Kyverno plugin, metrics & alerts template
├── policies/
│   ├── rbac/
│   │   └── kyverno-secrets-rbac.yaml  # Aggregated RBAC for Secret cloning
│   ├── validation/                    # 7 ClusterPolicies (PSS & best practices)
│   ├── mutation/                      # 3 ClusterPolicies (secure defaults & labels)
│   ├── generation/                    # 4 ClusterPolicies (NetPol, Quota, LimitRange, Secret)
│   └── exceptions/
│       └── policy-exception-example.yaml
├── samples/                           # Compliant, non-compliant, mutation & secret manifests
├── tests/
│   ├── validation/                    # Kyverno CLI unit tests (17 test cases)
│   └── mutation/                      # Kyverno CLI chained mutation tests (3 test cases)
└── scripts/
    └── validate-policies.sh           # Runs kyverno test + kyverno apply
```

---

## Prerequisites

- Running Kubernetes cluster (`v1.30+`) configured in `kubectl`
- `helm` (`v3+`)
- `kyverno` CLI (`v1.13.4` recommended for matching engine version):

```bash
curl -sLO https://github.com/kyverno/kyverno/releases/download/v1.13.4/kyverno-cli_v1.13.4_linux_x86_64.tar.gz
tar -xzf kyverno-cli_v1.13.4_linux_x86_64.tar.gz kyverno
sudo mv kyverno /usr/local/bin/
rm -f kyverno-cli_v1.13.4_linux_x86_64.tar.gz
kyverno version
```

---

## Quick Start

### 1. Clone the Repository & Validate Policies Locally (Shift-Left)

```bash
git clone https://github.com/<YOUR_USERNAME>/<YOUR_REPO_NAME>.git
cd <YOUR_REPO_NAME>

chmod +x scripts/validate-policies.sh
./scripts/validate-policies.sh
```

### 2. Deploy Kyverno Engine (HA)

```bash
helm repo add kyverno https://kyverno.github.io/kyverno/
helm repo update

helm install kyverno kyverno/kyverno \
  --namespace kyverno \
  --create-namespace \
  --version 3.3.7 \
  -f helm/kyverno-values.yaml

kubectl get pods -n kyverno
kubectl get mutatingwebhookconfigurations,validatingwebhookconfigurations | grep kyverno
```

### 3. Apply RBAC, Secret Source & Policies (`Audit` First Recommended)

> **Note:** Validation policies in `policies/validation/` are currently set to `Enforce` after completing the `Audit` verification phase. To roll out safely on a new cluster, switch them to `Audit` first, review reports, remediate existing workloads, then switch back to `Enforce`.

```bash
# Required RBAC for cloning Secrets across namespaces + demo source Secret
kubectl apply -f policies/rbac/kyverno-secrets-rbac.yaml
kubectl apply -f samples/source-regcred-secret.yaml

# Optional: start in Audit mode on a fresh cluster
# sed -i 's/validationFailureAction: Enforce/validationFailureAction: Audit/g' policies/validation/*.yaml

kubectl apply -f policies/validation/
kubectl apply -f policies/mutation/
kubectl apply -f policies/generation/

kubectl get clusterpolicy
```

### 4. Test Namespace Baseline Generation

```bash
kubectl create namespace vprofileapp
sleep 5
kubectl get networkpolicy,resourcequota,limitrange,secret -n vprofileapp
```

Expected resources automatically created:
- `networkpolicy.networking.k8s.io/default-deny-all`
- `resourcequota/default-resourcequota`
- `limitrange/default-limitrange`
- `secret/regcred` (cloned & synchronized from `kyverno`)

### 5. Test Enforcement, Mutation & Exceptions

```bash
# Compliant pod (should succeed)
kubectl apply -f samples/compliant-pod.yaml

# Non-compliant pods (all should be denied with clear policy messages in Enforce mode)
kubectl apply -f samples/non-compliant-privileged-pod.yaml
kubectl apply -f samples/non-compliant-root-pod.yaml
kubectl apply -f samples/non-compliant-untrusted-image-pod.yaml
kubectl apply -f samples/non-compliant-latest-tag-pod.yaml
kubectl apply -f samples/non-compliant-hostpath-pod.yaml

# Mutation test (should succeed with injected labels, securityContext & resources)
kubectl apply -f samples/mutation-test-pod.yaml
kubectl get pod mutation-test-pod -n vprofileapp \
  -o jsonpath='{.metadata.labels}{"\n"}{.spec.securityContext}{"\n"}{.spec.containers[0].securityContext}{"\n"}{.spec.containers[0].resources}{"\n"}'

# PolicyException example (scoped to kyverno namespace)
kubectl apply -f policies/exceptions/policy-exception-example.yaml
kubectl get policyexception -n kyverno
```

### 6. Deploy Policy Reporter & Access the Dashboard

```bash
helm repo add policy-reporter https://kyverno.github.io/policy-reporter
helm repo update

helm install policy-reporter policy-reporter/policy-reporter \
  --namespace policy-reporter \
  --create-namespace \
  -f helm/policy-reporter-values.yaml

kubectl get pods -n policy-reporter
kubectl port-forward svc/policy-reporter-ui 8082:8080 -n policy-reporter
```

Open `http://localhost:8082` in your browser.

To enable **Slack** or **PagerDuty** alerts, uncomment the `target:` block in `helm/policy-reporter-values.yaml`, insert your webhook/routing key, and run:

```bash
helm upgrade policy-reporter policy-reporter/policy-reporter \
  -n policy-reporter \
  -f helm/policy-reporter-values.yaml
```

---

## Verified Results

| Verification Check | Result |
|---|---|
| `kyverno test tests/validation` | **17 passed, 0 failed** |
| `kyverno test tests/mutation` | **3 passed, 0 failed** |
| `kyverno apply` (compliant pod) | **9 pass, 0 fail** |
| `kyverno apply` (6 non-compliant pods) | **8 expected violations caught** |
| Namespace baseline generation (`vprofileapp`) | `NetworkPolicy`, `ResourceQuota`, `LimitRange`, and `regcred` `Secret` (`generateExisting: true`) created automatically |
| Audit → `PolicyReport` | `compliant-pod`: 9 PASS / 0 FAIL; `bad-privileged-pod`: 2 FAIL; `bad-root-pod`: 1 FAIL |
| `Enforce` mode admission blocking | All 5 non-compliant test pods blocked with actionable violation messages |
| `PolicyException` live enforcement bypass | `approved-debug-test` (`:latest` + `hostPath`) reached `1/1 Running` via `allow-legacy-debug-pod` |
| Automatic `Mutation` | Injected `team`/`environment` labels, `runAsNonRoot`, `readOnlyRootFilesystem`, `allowPrivilegeEscalation: false`, and default `requests`/`limits` |
| Policy Reporter UI | Visualized **63 policy results** across `vprofile` (existing workload violations) and `vprofileapp` (100% pass) |
| Prometheus `/metrics` endpoint | Exposed live `policy_report_result{category,kind,name,namespace,policy,severity,status}` metrics |
| Real-time Webhook Alerts | Verified live `POST` violation payloads delivered by `Policy-Reporter` to webhook endpoint (e.g., `vprofile/StatefulSet/vprodb`, `severity: high`, `status: fail`) |

### Dashboard Preview

![Policy Reporter Dashboard](docs/images/policy-reporter-dashboard.png)

---

## Key Lessons Learned

- **Least-Privilege RBAC for Secret Cloning:** Kyverno `v1.13` denies `generate/clone` policies on `Secrets` by default. Adding aggregated `ClusterRole`s with `rbac.kyverno.io/aggregate-to-admission-controller: "true"` and `rbac.kyverno.io/aggregate-to-background-controller: "true"` cleanly resolves this without over-permissioning.
- **Mutation Runs Before Validation:** Because Kubernetes executes mutating webhooks before validating webhooks, a pod submitted without resource limits gets defaults injected by `inject-default-resources` and subsequently passes `require-requests-limits` on the cluster, while standalone `kyverno apply` / `kyverno test` still validates the policy in isolation.
- **Version Pinning Matters:** Pinning Helm chart `3.3.7` (Kyverno `v1.13.4`) ensures seamless compatibility with Kubernetes `v1.30`, classic `ClusterPolicy` (`kyverno.io/v1`), and `PolicyException` (`kyverno.io/v2`).
- **Protect System Namespaces First:** Excluding control-plane and infrastructure namespaces prevents accidental admission deadlocks or unintended default-deny `NetworkPolicy` generation.

---

## Cleanup

```bash
kubectl delete -f policies/exceptions/policy-exception-example.yaml --ignore-not-found
kubectl delete -f policies/generation/ --ignore-not-found
kubectl delete -f policies/mutation/ --ignore-not-found
kubectl delete -f policies/validation/ --ignore-not-found
kubectl delete -f policies/rbac/kyverno-secrets-rbac.yaml --ignore-not-found
kubectl delete namespace vprofileapp --ignore-not-found

helm uninstall policy-reporter -n policy-reporter
helm uninstall kyverno -n kyverno
kubectl delete namespace policy-reporter kyverno --ignore-not-found
```
