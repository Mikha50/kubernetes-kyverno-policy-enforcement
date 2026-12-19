# Case Study Lab Project 04: Securing Kubernetes Workloads via Kyverno & Policy Reporter

مشروع عملي متكامل لتطبيق كل متطلبات **Case Study Task Lab Project 04** على كلاستر Kubernetes `v1.30.14` (5 nodes على Vagrant/VirtualBox).

> **ملاحظة مهمة عن الإصدارات:** تم تثبيت **Kyverno Helm Chart `3.3.7` (`v1.13.4`)** لأنه متوافق تماماً مع Kubernetes `v1.30` ومع `ClusterPolicy` (`kyverno.io/v1`) و `PolicyException` (`kyverno.io/v2`) المذكورة في المشروع.

---

## 0. تشغيل الكلاستر وتثبيت Kyverno CLI

```bash
# شغّل الكلاستر (لو مطفي)
cd ~/k8s-cluster
vagrant up --no-provision
kubectl get nodes

# ثبّت Kyverno CLI v1.13.4
curl -sLO https://github.com/kyverno/kyverno/releases/download/v1.13.4/kyverno-cli_v1.13.4_linux_x86_64.tar.gz
tar -xzf kyverno-cli_v1.13.4_linux_x86_64.tar.gz kyverno
sudo mv kyverno /usr/local/bin/
rm -f kyverno-cli_v1.13.4_linux_x86_64.tar.gz
kyverno version
```

---

## 1. نشر Kyverno Engine بـ Helm (HA)

```bash
cd /home/mikha/.gemini/antigravity/scratch/kyverno-policy-project

helm repo add kyverno https://kyverno.github.io/kyverno/
helm repo update

helm install kyverno kyverno/kyverno \
  --namespace kyverno \
  --create-namespace \
  --version 3.3.7 \
  -f helm/kyverno-values.yaml

# تأكد من تشغيل الـ pods وتسجيل الـ Webhooks
kubectl get pods -n kyverno
kubectl get mutatingwebhookconfigurations | grep kyverno
kubectl get validatingwebhookconfigurations | grep kyverno
```

*(ملف `helm/kyverno-values.yaml` مستبعد منه `kube-system`, `kyverno`, `awx`, `ingress-nginx`, `metallb-system`, `kube-flannel`, `local-path-storage`, `policy-reporter` لحماية الكلاستر).*

---

## 2. تطبيق السياسات (أولاً في وضع `Audit`)

```bash
# أنشئ الـ Secret المصدر للـ cloning أولاً
kubectl apply -f samples/source-regcred-secret.yaml

# طبّق سياسات التحقق (Audit mode) والـ Mutation والـ Generation
kubectl apply -f policies/validation/
kubectl apply -f policies/mutation/
kubectl apply -f policies/generation/

# أنشئ namespace التطبيق (الـ Generation هينشئ تلقائياً NetworkPolicy و ResourceQuota و LimitRange و regcred!)
kubectl create namespace vprofileapp
kubectl get networkpolicy,resourcequota,limitrange,secret -n vprofileapp
```

---

## 3. مراجعة التقارير (Background Scanning & Audit)

```bash
# جرّب نشر pods مطابقة وغير مطابقة في وضع Audit (مش هتتمنع لكن هتظهر في التقارير)
kubectl apply -f samples/compliant-pod.yaml
kubectl apply -f samples/non-compliant-privileged-pod.yaml
kubectl apply -f samples/non-compliant-root-pod.yaml

# راجع الـ PolicyReports
kubectl get policyreport -n vprofileapp
kubectl get policyreport -n vprofileapp -o wide
kubectl describe policyreport -n vprofileapp | head -n 60
```

---

## 4. التحويل إلى وضع `Enforce` واختبار المنع (Acceptance Criteria)

```bash
# امسح الـ pods غير المطابقة القديمة
kubectl delete pod bad-privileged-pod bad-root-pod -n vprofileapp --ignore-not-found

# حوّل كل سياسات validation من Audit إلى Enforce
sed -i 's/validationFailureAction: Audit/validationFailureAction: Enforce/g' policies/validation/*.yaml
kubectl apply -f policies/validation/

# اختبر المنع (كل واحدة من دول لازم تترفض برسالة واضحة!)
kubectl apply -f samples/non-compliant-privileged-pod.yaml
kubectl apply -f samples/non-compliant-root-pod.yaml
kubectl apply -f samples/non-compliant-untrusted-image-pod.yaml
kubectl apply -f samples/non-compliant-latest-tag-pod.yaml
kubectl apply -f samples/non-compliant-hostpath-pod.yaml
```

### اختبار الـ Mutation تلقائياً
```bash
kubectl apply -f samples/mutation-test-pod.yaml
kubectl get pod mutation-test-pod -n vprofileapp -o yaml | grep -A 25 -E "labels:|securityContext:|resources:"
```

### اختبار الـ `PolicyException`
```bash
kubectl apply -f policies/exceptions/policy-exception-example.yaml
kubectl get policyexception -n kyverno
```

---

## 5. نشر Policy Reporter وفتح الـ Dashboard

```bash
helm repo add policy-reporter https://kyverno.github.io/policy-reporter
helm repo update

helm install policy-reporter policy-reporter/policy-reporter \
  --namespace policy-reporter \
  --create-namespace \
  -f helm/policy-reporter-values.yaml

kubectl get pods -n policy-reporter

# افتح الواجهة في المتصفح
kubectl port-forward svc/policy-reporter-ui 8082:8080 -n policy-reporter
```
ثم افتح المتصفح على: `http://localhost:8082`

*(لتفعيل إشعارات Slack أو PagerDuty: فكّ التعليق عن قسم `target:` في `helm/policy-reporter-values.yaml` وضع رابط الـ webhook الحقيقي ثم نفّذ `helm upgrade`).*

---

## 6. اختبار السياسات بـ GitOps Script (`validate-policies.sh`)

```bash
chmod +x scripts/validate-policies.sh
./scripts/validate-policies.sh
```

ولرفع المشروع على GitHub:
```bash
git init
git add .
git commit -m "feat: Kyverno policy-as-code engine and Policy Reporter setup"
```
الملف `.github/workflows/kyverno-ci.yml` جاهز لتشغيل `validate-policies.sh` تلقائياً مع كل Pull Request.
