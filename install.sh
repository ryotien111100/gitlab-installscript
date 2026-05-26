#!/usr/bin/env bash
# =============================================================================
# install.sh — Chạy toàn bộ các phase cài đặt GitLab theo đúng thứ tự
# Yêu cầu: render.sh đã được chạy trước
# Chạy: bash install.sh
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/deploy-config.sh"

# --- Colors ---
GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; NC='\033[0m'
info()    { echo -e "${GREEN}[INFO]${NC}  $*"; }
warn()    { echo -e "${YELLOW}[WARN]${NC}  $*"; }
section() { echo -e "\n${YELLOW}══════════════════════════════════════════${NC}"; \
            echo -e "${YELLOW}  $*${NC}"; \
            echo -e "${YELLOW}══════════════════════════════════════════${NC}"; }

# --- Kiểm tra render đã chạy chưa ---
if [[ ! -f "${SCRIPT_DIR}/gitlab-install/04-gitlab-chart/gitlab-values.yaml" ]]; then
  echo -e "${RED}[ERROR]${NC} Chưa render! Hãy chạy trước: bash render.sh"
  exit 1
fi

# =============================================================================
section "PHASE 0 — Node Labels"
# =============================================================================
info "Gán label cho control-plane node: ${STORAGE_NODE}"
kubectl label nodes "${STORAGE_NODE}" gitlab-role=storage gitlab-preload=storage --overwrite

info "Gán label cho worker nodes..."
for node in $(kubectl get nodes --no-headers | grep -v "${STORAGE_NODE}" | awk '{print $1}'); do
  kubectl label nodes "${node}" gitlab-role=web gitlab-preload=web --overwrite
  info "  Labeled: ${node}"
done

# =============================================================================
section "PHASE 1 — HostPath Directories + Permissions"
# =============================================================================
info "Tạo thư mục storage tại ${STORAGE_BASE_PATH}..."
mkdir -p "${STORAGE_BASE_PATH}"/{postgresql,redis,gitaly,minio,registry,prometheus,alertmanager}
chmod -R 777 "${STORAGE_BASE_PATH}"
info "Thư mục storage sẵn sàng."

# =============================================================================
section "PHASE 2 — StorageClass + Static PersistentVolumes"
# =============================================================================
kubectl apply -f "${SCRIPT_DIR}/gitlab-install/01-storage/static-storage.yaml"
info "PV và StorageClass đã được áp dụng."

# =============================================================================
section "PHASE 3 — MetalLB"
# =============================================================================
kubectl apply -f "${SCRIPT_DIR}/gitlab-install/02-metallb/metallb-native.yaml"
info "Đợi MetalLB controller sẵn sàng..."
kubectl rollout status deployment/controller -n metallb-system --timeout=5m
kubectl apply -f "${SCRIPT_DIR}/gitlab-install/02-metallb/metallb-pool.yaml"
info "MetalLB VIP ${VIP} đã cấu hình."

# =============================================================================
section "PHASE 4 — Envoy Gateway"
# =============================================================================
kubectl apply -f "${SCRIPT_DIR}/gitlab-install/03-envoygateway/install.yaml"
info "Đợi Envoy Gateway controller sẵn sàng..."
kubectl rollout status deployment/envoy-gateway -n envoy-gateway-system --timeout=5m
kubectl apply -f "${SCRIPT_DIR}/gitlab-install/03-envoygateway/gatewayclass.yaml"
kubectl apply -f "${SCRIPT_DIR}/gitlab-install/03-envoygateway/envoyproxy-config.yaml"
kubectl apply -f "${SCRIPT_DIR}/gitlab-install/03-envoygateway/gitlab-gateway.yaml"
info "Envoy Gateway cấu hình xong."

# =============================================================================
section "PHASE 5 — Preload Docker Images"
# =============================================================================
kubectl create namespace "${GITLAB_NAMESPACE}" --dry-run=client -o yaml | kubectl apply -f -

info "Preload storage images → ${STORAGE_NODE}..."
kubectl apply -f "${SCRIPT_DIR}/gitlab-install/00-preload/preload-image-storage-controlplane.yaml"

info "Preload web/compute images → worker nodes..."
kubectl apply -f "${SCRIPT_DIR}/gitlab-install/00-preload/preload-image-workerd.yaml"

warn "Đợi tất cả preload pods chuyển sang Running (có thể mất 5–15 phút tuỳ tốc độ mạng)..."
kubectl rollout status daemonset/preload-image-storage-controlplane -n "${GITLAB_NAMESPACE}" --timeout=20m
kubectl rollout status daemonset/preload-image-workerd               -n "${GITLAB_NAMESPACE}" --timeout=20m
info "Tất cả images đã được cache."

# =============================================================================
section "PHASE 6 — GitLab Root Password Secret"
# =============================================================================
kubectl apply -f "${SCRIPT_DIR}/gitlab-install/04-gitlab-chart/secrepwd.yaml"
info "Secret gitlab-root-password đã tạo."

# =============================================================================
section "PHASE 7 — Helm Install GitLab"
# =============================================================================
info "Bắt đầu Helm install (timeout 60m)..."
helm upgrade --install gitlab \
  "${SCRIPT_DIR}/gitlab-install/04-gitlab-chart/gitlab" \
  -n "${GITLAB_NAMESPACE}" \
  -f "${SCRIPT_DIR}/gitlab-install/04-gitlab-chart/gitlab-values.yaml" \
  --timeout 60m

# =============================================================================
section "PHASE 8 — Xóa Preload DaemonSets"
# =============================================================================
kubectl delete daemonset preload-image-storage-controlplane preload-image-workerd \
  -n "${GITLAB_NAMESPACE}" --ignore-not-found
info "Preload DaemonSets đã xóa."

# =============================================================================
section "HOÀN TẤT"
# =============================================================================
echo ""
echo -e "${GREEN}✔ GitLab đã cài đặt thành công!${NC}"
echo ""
echo "  Truy cập tại : http://${GITLAB_DOMAIN}"
echo "  Username     : root"
echo "  Password     : ${GITLAB_ROOT_PASSWORD}"
echo ""
echo "  Kiểm tra pods:"
echo "    kubectl get pods -n ${GITLAB_NAMESPACE} -o wide"
echo ""
