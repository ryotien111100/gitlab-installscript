# GitLab on Kubernetes — Deterministic Deployment Guide

Hướng dẫn cài đặt GitLab CE trên cụm Kubernetes 4 nodes bare-metal với:
- **MetalLB** cung cấp VIP cố định
- **Envoy Gateway** làm L7 load balancer
- **Local Storage (hostPath)** pinned vào control-plane
- **Template + Config system** — chỉ cần chỉnh một file để thay đổi domain/IP

---

## Cấu Trúc Thư Mục

```
helmGitlab/
├── deploy-config.sh              ← ✏️  FILE DUY NHẤT BẠN CẦN CHỈNH
├── render.sh                     ← Sinh YAML từ template
├── install.sh                    ← Chạy toàn bộ các phase tự động
├── data/
│   └── gitlab/                   ← HostPath storage (tạo tự động khi install)
│       ├── postgresql/
│       ├── redis/
│       ├── gitaly/
│       ├── minio/
│       ├── registry/
│       ├── prometheus/
│       └── alertmanager/
└── gitlab-install/
    ├── 00-preload/               ← DaemonSet preload images
    ├── 01-storage/               ← StorageClass + PV (template)
    ├── 02-metallb/               ← MetalLB operator + pool (template)
    ├── 03-envoygateway/          ← Envoy Gateway + Gateway listeners (template)
    ├── 04-gitlab-chart/          ← Helm chart + values (template)
    ├── 05-gateway-route/         ← HTTPRoute tham chiếu
    └── 06-tls/
```

---

## Kiến Trúc Nodes

| Node          | Vai trò        | Labels                              |
|---------------|----------------|-------------------------------------|
| kubespray-ms  | Control Plane  | `gitlab-role=storage`               |
| wk1           | Worker         | `gitlab-role=web`                   |
| wk2           | Worker         | `gitlab-role=web`                   |
| wk3           | Worker         | `gitlab-role=web`                   |

**Storage pods** (PostgreSQL, Redis, Gitaly, MinIO, Registry) → chỉ chạy trên `kubespray-ms`  
**Web pods** (Webservice, Sidekiq, Toolbox, Shell, KAS) → chạy trên `wk1`, `wk2`, `wk3`

---

## Bắt Đầu Cài Đặt

### Bước 1 — Chỉnh Cấu Hình (File Duy Nhất)

Mở file [deploy-config.sh](file:///home/supernex/helmGitlab/deploy-config.sh) và chỉnh các giá trị:

```bash
# --- Network ---
VIP="10.70.70.196"           # IP cấp phát bởi MetalLB

# --- Domain ---
BASE_DOMAIN="nexdev.net"     # Domain đã trỏ DNS về VIP
GITLAB_DOMAIN="gitlab-test.${BASE_DOMAIN}"
KAS_DOMAIN="kas.${BASE_DOMAIN}"
MINIO_DOMAIN="minio.${BASE_DOMAIN}"
REGISTRY_DOMAIN="registry.${BASE_DOMAIN}"

# --- Password ---
GITLAB_ROOT_PASSWORD="Admin@123456"

# --- Storage node ---
STORAGE_NODE="kubespray-ms"
STORAGE_BASE_PATH="/home/supernex/helmGitlab/data/gitlab"
```

> [!IMPORTANT]
> Nếu bạn dùng nip.io thay DNS thực, đặt:
> ```bash
> BASE_DOMAIN="10.70.70.196.nip.io"
> GITLAB_DOMAIN="gitlab.${BASE_DOMAIN}"
> ```

---

### Bước 2 — Render YAML Từ Template

```bash
bash render.sh
```

Script này đọc `deploy-config.sh` và tự động sinh ra các file YAML thực:

| Template | File được sinh |
|---|---|
| `01-storage/static-storage.yaml.template` | `static-storage.yaml` |
| `02-metallb/metallb-pool.yaml.template` | `metallb-pool.yaml` |
| `03-envoygateway/envoyproxy-config.yaml.template` | `envoyproxy-config.yaml` |
| `03-envoygateway/gitlab-gateway.yaml.template` | `gitlab-gateway.yaml` |
| `04-gitlab-chart/gitlab-values.yaml.template` | `gitlab-values.yaml` |
| *(render.sh tự tạo)* | `secrepwd.yaml` (base64 password) |

---

### Bước 3 — Chạy Cài Đặt Tự Động

```bash
bash install.sh
```

Script `install.sh` tự động chạy toàn bộ các phase theo đúng thứ tự:

```
PHASE 0  →  Gán node labels
PHASE 1  →  Tạo thư mục hostPath + chmod 777
PHASE 2  →  Apply StorageClass + PersistentVolumes
PHASE 3  →  Cài MetalLB + cấu hình VIP pool
PHASE 4  →  Cài Envoy Gateway + GatewayClass + Gateway listeners
PHASE 5  →  Preload Docker images (DaemonSet) — đợi Running
PHASE 6  →  Tạo Secret gitlab-root-password
PHASE 7  →  Helm install GitLab (timeout 60m)
PHASE 8  →  Xóa preload DaemonSets
```

---

## Khi Cần Chạy Lại Từ Đầu (Reinstall)

```bash
# 1. Uninstall Helm release
helm uninstall gitlab -n gitlab

# 2. Xóa toàn bộ PV và namespace
kubectl delete namespace gitlab
kubectl delete pv pv-gitlab-postgresql pv-gitlab-redis pv-gitlab-gitaly \
               pv-gitlab-minio pv-gitlab-registry pv-gitlab-alertmanager \
               pv-gitlab-prometheus
kubectl delete storageclass gitlab-local-storage

# 3. Xóa dữ liệu cũ
rm -rf /home/supernex/helmGitlab/data/gitlab/*

# 4. Render lại (nếu có thay đổi config)
bash render.sh

# 5. Cài lại
bash install.sh
```

---

## Kiểm Tra Sau Cài Đặt

```bash
# Kiểm tra pods và node placement
kubectl get pods -n gitlab -o wide

# Kiểm tra Gateway listeners (phải Accepted=True)
kubectl get gateway -n envoy-gateway-system
kubectl get httproute -n gitlab

# Kiểm tra MetalLB VIP
kubectl get svc -n envoy-gateway-system
```

Truy cập GitLab tại: `http://<GITLAB_DOMAIN>` với:
- **Username:** `root`
- **Password:** giá trị `GITLAB_ROOT_PASSWORD` trong `deploy-config.sh`

---

## Thay Đổi Domain / IP Mới

Chỉ cần chỉnh `deploy-config.sh` rồi chạy lại:

```bash
# Ví dụ: đổi sang domain thật
# deploy-config.sh:
#   VIP="10.70.70.196"
#   BASE_DOMAIN="gitlab-test.nexdev.net"

bash render.sh    # sinh lại YAML
bash install.sh   # cài đặt
```

> [!TIP]
> Các file `*.yaml.template` là **source of truth** — không chỉnh trực tiếp file `.yaml` vì sẽ bị ghi đè khi chạy `render.sh`.

---

## Network Flow

```
INTERNET / LAN
      |
      v
gitlab-test.nexdev.net  (DNS → 10.70.70.196)
      |
      v
VIP: 10.70.70.196  (MetalLB L2)
      |
      v
Envoy Gateway Service (LoadBalancer)
      |
      v
Envoy Proxy Pods  (3 replicas, gitlab-role=web)
      |
  L7 Route
  ┌───┴──────────────┬──────────────┐
  v                  v              v
wk1:webservice   wk2:webservice  wk3:webservice
  └──────────────────┴──────────────┘
             |  internal calls
             v
    kubespray-ms (Storage)
    ├── PostgreSQL
    ├── Redis
    ├── Gitaly
    ├── MinIO
    ├── Registry
    ├── Prometheus
    └── Alertmanager
```
