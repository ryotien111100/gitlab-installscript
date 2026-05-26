#!/usr/bin/env bash
# =============================================================================
# render.sh — Đọc deploy-config.sh và sinh ra toàn bộ file YAML thực từ template
# Chạy: bash render.sh
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# --- Load config ---
source "${SCRIPT_DIR}/deploy-config.sh"

echo ""
echo "============================================================"
echo " GitLab Deployment Renderer"
echo "============================================================"
echo " VIP            : ${VIP}"
echo " BASE_DOMAIN    : ${BASE_DOMAIN}"
echo " GitLab URL     : http://${GITLAB_DOMAIN}"
echo " KAS URL        : http://${KAS_DOMAIN}"
echo " MinIO URL      : http://${MINIO_DOMAIN}"
echo " Registry URL   : http://${REGISTRY_DOMAIN}"
echo " Storage Path   : ${STORAGE_BASE_PATH}"
echo " Storage Node   : ${STORAGE_NODE}"
echo " Namespace      : ${GITLAB_NAMESPACE}"
echo "============================================================"
echo ""

# --- Helper: render một template ---
render() {
  local template="$1"
  local output="$2"
  envsubst < "${template}" > "${output}"
  echo "[OK] ${output}"
}

# --- 01: MetalLB pool ---
render \
  "${SCRIPT_DIR}/gitlab-install/02-metallb/metallb-pool.yaml.template" \
  "${SCRIPT_DIR}/gitlab-install/02-metallb/metallb-pool.yaml"

# --- 02: EnvoyProxy config ---
render \
  "${SCRIPT_DIR}/gitlab-install/03-envoygateway/envoyproxy-config.yaml.template" \
  "${SCRIPT_DIR}/gitlab-install/03-envoygateway/envoyproxy-config.yaml"

# --- 03: Gateway listeners ---
render \
  "${SCRIPT_DIR}/gitlab-install/03-envoygateway/gitlab-gateway.yaml.template" \
  "${SCRIPT_DIR}/gitlab-install/03-envoygateway/gitlab-gateway.yaml"

# --- 04: GitLab Helm values ---
render \
  "${SCRIPT_DIR}/gitlab-install/04-gitlab-chart/gitlab-values.yaml.template" \
  "${SCRIPT_DIR}/gitlab-install/04-gitlab-chart/gitlab-values.yaml"

# --- 05: Static PV (storage path + storage node) ---
render \
  "${SCRIPT_DIR}/gitlab-install/01-storage/static-storage.yaml.template" \
  "${SCRIPT_DIR}/gitlab-install/01-storage/static-storage.yaml"

# --- 06: GitLab root password Secret ---
export GITLAB_ROOT_PASSWORD_B64
GITLAB_ROOT_PASSWORD_B64=$(echo -n "${GITLAB_ROOT_PASSWORD}" | base64 -w 0)

cat > "${SCRIPT_DIR}/gitlab-install/04-gitlab-chart/secrepwd.yaml" <<EOF
apiVersion: v1
kind: Secret
metadata:
  name: gitlab-root-password
  namespace: ${GITLAB_NAMESPACE}
type: Opaque
data:
  password: ${GITLAB_ROOT_PASSWORD_B64}
EOF
echo "[OK] gitlab-install/04-gitlab-chart/secrepwd.yaml"

echo ""
echo "============================================================"
echo " Render hoàn tất! Tiếp theo chạy:"
echo ""
echo "   bash install.sh"
echo "============================================================"
echo ""
