#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

echo "=== Checking Kyverno CLI ==="
if ! command -v kyverno >/dev/null 2>&1; then
  echo "ERROR: 'kyverno' CLI is not installed."
  echo "Install Kyverno CLI v1.13.4 on Ubuntu/Linux x86_64:"
  echo "  curl -sLO https://github.com/kyverno/kyverno/releases/download/v1.13.4/kyverno-cli_v1.13.4_linux_x86_64.tar.gz"
  echo "  tar -xzf kyverno-cli_v1.13.4_linux_x86_64.tar.gz kyverno"
  echo "  sudo mv kyverno /usr/local/bin/ && rm -f kyverno-cli_v1.13.4_linux_x86_64.tar.gz"
  exit 1
fi
kyverno version

echo ""
echo "=== 1. Running Validation Policy Unit Tests (kyverno test) ==="
kyverno test "${ROOT_DIR}/tests/validation"

echo ""
echo "=== 2. Running Mutation Policy Unit Tests (kyverno test) ==="
kyverno test "${ROOT_DIR}/tests/mutation"

echo ""
echo "=== 3. Running kyverno apply on Compliant Pod (expect 0 failures) ==="
kyverno apply "${ROOT_DIR}/policies/validation" \
  --resource "${ROOT_DIR}/samples/compliant-pod.yaml"

echo ""
echo "=== 4. Running kyverno apply on Non-Compliant Pods (expect violations) ==="
kyverno apply "${ROOT_DIR}/policies/validation" \
  --resource "${ROOT_DIR}/samples/non-compliant-privileged-pod.yaml" \
  --resource "${ROOT_DIR}/samples/non-compliant-root-pod.yaml" \
  --resource "${ROOT_DIR}/samples/non-compliant-no-limits-pod.yaml" \
  --resource "${ROOT_DIR}/samples/non-compliant-untrusted-image-pod.yaml" \
  --resource "${ROOT_DIR}/samples/non-compliant-latest-tag-pod.yaml" \
  --resource "${ROOT_DIR}/samples/non-compliant-hostpath-pod.yaml" || true

echo ""
echo "=== Done! All Kyverno CLI checks completed. ==="
