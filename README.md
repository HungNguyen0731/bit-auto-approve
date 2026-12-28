# Bitbucket PR Approver (Local Lightweight)

Ứng dụng web local siêu nhẹ, siêu nhanh để tự động approve Bitbucket Pull Requests qua mạng nội bộ / VPN hoặc IP Whitelist, hỗ trợ đầy đủ bộ lọc tác giả, repository, branch, và background scheduler.

---

## Tính Năng Nổi Bật

- ⚡ **Siêu nhẹ & Tốc độ cao**: Node.js + Fastify backend (< 40MB RAM, khởi động < 400ms) kết hợp giao diện React + Vite + Tailwind CSS load tức thì.
- 🛡️ **Kế thừa VPN / IP Whitelist**: Chạy trực tiếp trên máy trạm cá nhân, tự động tận dụng VPN nội bộ (Cisco AnyConnect, FortiClient, WireGuard...) mà không cần mở port firewall hay cấu hình reverse proxy phức tạp.
- 🔄 **Hỗ trợ Bitbucket Đa Nền Tảng**:
  - Bitbucket Server / Data Center (REST API v1.0)
  - Bitbucket Cloud (REST API v2.0)
- 🔐 **Bảo Mật Cấp Cao**: Mã hoá Token lưu trữ bằng thuật toán **AES-256-GCM** với master key phân quyền `0600`. Token thô không bao giờ lộ ra ngoài API responses hoặc file log.
- 🎯 **Engine Lọc Pull Request Thông Minh**:
  - Repository whitelist & wildcard (`CORE/*`, `DIGI/frontend-*`).
  - Author whitelist, blacklist và cơ chế tự loại bỏ tác giả chính mình (`excludeSelf`).
  - Source branch & Target branch pattern matching (glob & regex).
  - Bỏ qua PR Draft và PR có xung đột merge (`conflicts`).
- ⏱️ **Background Scheduler & Idempotency**:
  - Chạy background định kỳ độc lập cho từng job.
  - Chế độ **Dry-Run (Simulate)** kiểm tra và ghi log trước khi bật approve thật.
  - Cache chống approve trùng lặp và throttle bảo vệ rate limit của máy chủ Bitbucket.
- 📡 **Real-time Live Stream**: Cập nhật logs và trạng thái duyệt qua Server-Sent Events (SSE).

---

## Cấu Trúc Dự Án

```
bitbucket-pr-approver/
├── ARCHITECTURE.md          # Đặc tả kiến trúc tổng thể hệ thống
├── README.md                # Tài liệu hướng dẫn & tổng quan dự án
├── docs/
│   ├── bitbucket-api.md     # Đặc tả tích hợp Bitbucket Server v1.0 & Cloud v2.0
│   ├── security-model.md    # Mô hình bảo mật, mã hóa AES-256-GCM & VPN routing
│   ├── job-schema.md        # Schema cấu hình Job & Rule Filtering Engine
│   └── api-contracts.md     # Đặc tả chi tiết REST API & Server-Sent Events (SSE)
├── shared/                  # Shared TypeScript types, schemas & constants
│   ├── package.json
│   └── src/
│       ├── types.ts         # Toàn bộ interface cho Bitbucket, Jobs, Rules, Logs
│       ├── constants.ts     # Các hằng số mặc định, port, error codes
│       ├── schemas.ts       # JSON Schema validation
│       └── index.ts
├── backend/                 # Node.js + Fastify server (t2, t3)
└── frontend/                # React + Vite + Tailwind CSS dashboard (t4)
```

---

## Hướng Dẫn Cho Các Thành Viên Đội Ngũ (Team Handoff)

### Cho `backend_dev` (Tasks `t2` & `t3`):
- Tham khảo `shared/src/types.ts` và `docs/bitbucket-api.md` để triển khai `BitbucketClient` (`BitbucketServerClient` & `BitbucketCloudClient`).
- Triển khai AES-256-GCM theo đặc tả trong `docs/security-model.md`.
- Hiện thực `RuleFilteringEngine` theo checklist trong `docs/job-schema.md`.
- Đảm bảo các route REST API và SSE tuân thủ đúng hợp đồng tại `docs/api-contracts.md`.

### Cho `frontend_dev` (Task `t4`):
- Sử dụng trực tiếp types từ `shared/src/types.ts`.
- Giao diện Dashboard kết nối tới REST endpoints và SSE stream (`/api/events`) theo `docs/api-contracts.md`.
- Xây dựng:
  1. Card kết nối Bitbucket (URL, Server Type, Token/App Password, nút Test connection hiển thị Avatar & Display Name).
  2. Form quản lý Job với các filter inputs (Repo, Author Whitelist, Target Branch, Dry-Run toggle).
  3. Bảng Realtime Action Log & Stats Counter.

### Cho `tester` (Task `t5`):
- Tham khảo mục 11 trong `ARCHITECTURE.md` và các test case trong `docs/job-schema.md` để kiểm thử toàn diện.

---

## Local Worker cho VPN / IP Allowlist

### Run thủ công với token riêng

Trong **Jobs**, bấm **Select job & run** (hoặc **Run Now** trên một job), chọn job và nhập Bitbucket token. Username chỉ cần cho Basic auth; bỏ trống để dùng Bearer. Với job **Local Worker**, trình duyệt mã hóa token bằng public key của Worker trước khi gửi, Worker giải mã chỉ cho execution này và không ghi đè token lịch trong Keychain. Với job **Server**, token gửi tới backend cho đúng lượt chạy; chỉ dùng trên HTTPS hoặc localhost. Worker cần đang kết nối để nhận job, và Mac vẫn cần VPN/IP allowlist nếu Bitbucket yêu cầu.

**Remember on this browser** là tùy chọn và lưu token dạng đọc được trong `localStorage` của trình duyệt đó; không bật trên máy dùng chung. Bỏ chọn để xóa bản lưu. Lượt chạy theo lịch tiếp tục dùng token cấu hình/Keychain riêng; token của nút Run không cấp cho lịch. Owner session, danh sách job và log hiện vẫn dùng chung, chưa tách tài khoản hay quyền truy cập theo người dùng.

- `local`: backend hiện tại chạy job trực tiếp; mọi job cũ mặc định giữ chế độ này.
- `worker`: Control Plane chỉ lập lịch và lưu tối đa 300 log mới nhất, Local Worker trên macOS gọi Bitbucket qua VPN của máy người dùng.

Trong tab **Local Workers**, cách khuyến nghị khi Control Plane chạy trên chính máy Mac là **Run in Terminal**. Backend local ghi Node runtime, Worker bundle và Keychain helper vào `~/Library/Application Support/BitbucketPRWorker/terminal-launcher`, rồi mở Terminal để pair và chạy Worker; không download, không cài package, không cần Node/npm hay quyền admin. Đóng Terminal sẽ dừng Worker; bấm **Run in Terminal** lần sau sẽ dùng pairing/Keychain hiện có.

Installer `.pkg` vẫn là lựa chọn thay thế cho LaunchAgent chạy sau đăng nhập: tải installer, cài một lần, bấm **Pair installed package**, rồi chọn **Use saved local token** nếu cần. Dù chạy bằng Terminal hay LaunchAgent, Worker heartbeat mỗi 10 giây, tự `PAUSED_VPN` sau hai probe lỗi và tự `RESUMED` sau hai probe thành công. Chu kỳ bị lỡ không chạy dồn.

Development package hiện chưa ký/notarize nên Gatekeeper có thể chặn. **Run in Terminal** tránh quarantine vì launcher được backend localhost tạo trực tiếp; endpoint này bị từ chối khi Control Plane không chạy trên loopback. Production cần HTTPS, `CONTROL_PLANE_OWNER_PASSWORD`, Apple Developer ID certificates và signed update manifest.

---

## Deploy Coolify (Control Plane)

`docker-compose.yml` deploys the dashboard and scheduler as a production control plane. It persists encrypted configuration, jobs, logs, worker records, and the encryption key in the named Docker volume `bitbucket-approver-data`.

1. Create a **Docker Compose** application in Coolify from this repository and set its service port to `3100`.
2. Attach a public HTTPS domain, then set `CONTROL_PLANE_ORIGIN` to that exact URL (for example `https://approver.example.com`).
3. Add a strong `CONTROL_PLANE_OWNER_PASSWORD` in Coolify's environment variables. Do not commit it or place it in `.env.example`.
4. Deploy. The health endpoint is `/api/health` and Coolify should report the container healthy.
5. On every Mac that needs corporate-VPN access, run the one-time portable setup below (or install a signed package when available), pair the Worker, send its token through the encrypted worker envelope, and set jobs to **Local Worker** mode.

The Coolify server does **not** inherit a developer's VPN. Do not leave approval jobs in `local` mode when Bitbucket is IP-allowlisted; that mode executes on the cloud server. The cloud container cannot open a user's Terminal by itself; the cloud **Run in Terminal** action needs the one-time Mac launcher below.

### Bitbucket OAuth for Mac accounts

Create a Bitbucket Cloud OAuth consumer in the workspace settings and set its callback to exactly `https://YOUR_CONTROL_PLANE_ORIGIN/api/accounts/oauth/callback` (no trailing slash). Grant account read, repository read, pull-request read/write, and any build-status permissions required by your job rules. Set `BITBUCKET_OAUTH_CLIENT_ID` and `BITBUCKET_OAUTH_CLIENT_SECRET` in Coolify, keep `CONTROL_PLANE_ORIGIN` on the same public HTTPS origin, then redeploy. Never put the consumer secret in the Mac app or repository.

In the Mac app, sign in as Owner, open **Accounts → Kết nối Bitbucket**, authorize in the browser, then select that account when creating a job. The server stores access/refresh tokens encrypted, refreshes before a Worker claim when needed, and sends only the access token encrypted for that Worker and execution. Existing manually entered token accounts remain available. If authorization is revoked, use **Kết nối lại**. OAuth does not bypass Bitbucket API rate limits, VPN/IP allowlists, or repository permissions; the Mac Worker still makes the PR requests.

For a cloud Control Plane, **Run in Terminal** works after a one-time Mac setup. Open the Control Plane at its HTTPS domain, sign in, then use **Local Workers → Copy setup command** and review/paste it into Terminal on the Mac. It downloads the Worker bundle from that HTTPS Control Plane and a SHA-256-verified Node 24 runtime from nodejs.org; it builds the Keychain helper locally with Apple Command Line Tools (`xcode-select --install` if missing; installing those tools may prompt for administrator approval), and creates a user-owned AppleScript URL handler in `~/Applications` without a `.pkg`. The handler trusts only the Control Plane origin used during setup. Then click **Run in Terminal**, approve the browser's “Open Bitbucket PR Worker Portable” prompt, and leave Terminal open. Existing pairing and Keychain credentials are reused for subsequent runs; set jobs to **Local Worker** mode. The bootstrap route contains no credentials and does not grant pairing: the owner session/CSRF still creates a ten-minute pairing code, and the Bitbucket token is delivered through the existing encrypted Worker envelope. The local handler is ad-hoc signed (not Apple-notarized); inspect the command before running and do not disable Gatekeeper globally.

Run the setup from the Mac user's normal Terminal session, **never from a root shell or with `sudo`**. Otherwise `~/Applications` and the Worker Keychain would belong to root rather than to the browser user; the setup refuses root before downloading anything. If a root-shell attempt failed during Swift compilation, exit that shell and copy a fresh setup command from the website in the normal user's Terminal.

Public HTTP/IP access cannot bootstrap or pair a Worker in production. Confirm the HTTPS domain has a valid certificate before running the setup command; do not add `curl -k` or bypass certificate verification. The old local-only **Run in Terminal** path remains available when the Control Plane itself runs on the Mac.

For local Compose validation, copy `.env.example` to `.env`, replace the two values, then run `docker compose up --build`. Never reuse a production data volume as a local test volume.
