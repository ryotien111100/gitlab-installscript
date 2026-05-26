#!/usr/bin/env bash
# =============================================================================
# deploy-config.sh — Chỉnh sửa file này trước khi chạy render.sh
# Đây là file cấu hình duy nhất bạn cần thay đổi khi deploy sang môi trường mới
# =============================================================================

# --- Network ---
export VIP="10.70.70.196"

# --- Domain ---
# Nếu map DNS thực: gitlab-test.nexdev.net → 10.70.70.196
# Nếu dùng nip.io:  10.70.70.196.nip.io
export BASE_DOMAIN="nexdev.net"
export GITLAB_DOMAIN="gitlab-test.${BASE_DOMAIN}"
export KAS_DOMAIN="kas.${BASE_DOMAIN}"
export MINIO_DOMAIN="minio.${BASE_DOMAIN}"
export REGISTRY_DOMAIN="registry.${BASE_DOMAIN}"

# --- Root Password (plain text, render.sh tự base64) ---
export GITLAB_ROOT_PASSWORD="Admin@123456"

# --- Storage Path (trên node kubespray-ms, hostPath PV) ---
export STORAGE_BASE_PATH="/home/supernex/helmGitlab/data/gitlab"

# --- Namespace ---
export GITLAB_NAMESPACE="gitlab"

# --- Storage Node (hostname của control-plane) ---
export STORAGE_NODE="kubespray-ms"
