# 🖥️ MyKidsTube VPS Media Streaming Server

<p align="center">
  <strong>Ultra-low footprint, high-concurrency Nginx media streaming service optimized for 1GB VPS hardware.</strong>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Docker-Compose-2496ED?logo=docker&logoColor=white" alt="Docker Compose">
  <img src="https://img.shields.io/badge/Nginx-Alpine-009639?logo=nginx&logoColor=white" alt="Nginx Alpine">
  <img src="https://img.shields.io/badge/RAM-<25MB-green" alt="Memory">
  <img src="https://img.shields.io/badge/Protocol-HTTP%20206%20Byte--Range-blue" alt="Protocol">
</p>

---

## 🌟 Overview

The **MyKidsTube Media Server** is a lightweight, zero-overhead static streamer engineered to run flawlessly on low-cost VPS instances (e.g., 1 vCPU, 1 GB RAM, 80 GB SSD). 

It offloads heavy video decoding to client devices while serving optimized MP4 files (`<youtube_id>.mp4`) with instant byte-range seeks, aggressive caching headers, and rate limiting.

---

## 🚀 Key Specifications

- **Memory Consumption:** `< 25 MB RAM` using Nginx Alpine.
- **Streaming Protocol:** HTTP 206 Partial Content (Byte-Range requests for instant scrubbing without full file buffering).
- **Storage Layout:**
  - Videos: `/var/www/media/videos/*.mp4`
  - Thumbnails: `/var/www/media/thumbs/*.webp`
- **Security & Maintenance:** Built-in secret-authenticated cleanup microservice (`cleanup_service.py`) for automatic pruning of deleted media.

---

## 🛠️ Deployment Instructions

### 1. Dokploy (Traefik Compose — Recommended)
Deploy `apps/server` cleanly behind Dokploy's built-in Traefik reverse proxy without port `80`/`443` conflicts:

1. On your VPS host, create persistent media directories:
   ```bash
   sudo mkdir -p /opt/mykidstube/media/videos /opt/mykidstube/media/thumbs
   sudo chmod -R 755 /opt/mykidstube/media
   ```
2. In **Dokploy**, create a new **Compose** service connected to this GitHub repository:
   - **Compose Path:** `apps/server/docker-compose.dokploy.yml`
3. In Dokploy **Environment Variables**, set:
   ```env
   CLEANUP_SECRET=<generate-a-long-random-hex-string>
   MEDIA_VIDEOS_DIR=/opt/mykidstube/media/videos
   MEDIA_THUMBS_DIR=/opt/mykidstube/media/thumbs
   ```
4. In Dokploy **Domains**, add your media domain (e.g. `kidsapi.yourdomain.com`):
   - **Service Name:** `nginx`
   - **Container Port:** `80`
   - **HTTPS:** Enabled (`Let's Encrypt`)
5. Deploy the service and verify `https://kidsapi.yourdomain.com/health` returns `200 OK`.
6. In Cloudflare Workers (`apps/portal`), configure matching variables/secrets so the portal points to your Dokploy media domain:
   ```bash
   cd apps/portal
   npx wrangler secret put VPS_CLEANUP_SECRET   # Must match Dokploy CLEANUP_SECRET
   npx wrangler secret put VPS_API_URL          # e.g. https://kidsapi.yourdomain.com
   npm run db:migrate:remote
   npm run deploy
   ```

### 2. Standalone Docker Compose (Direct Port 80/443)
```bash
cd apps/server

# Copy environment template
cp .env.example .env

# Generate TLS certificates for local domain or IP
../../scripts/make-dev-cert.sh localhost

# Start container in detached mode
docker compose up -d
```

### 2. Native Systemd / Nginx Host
If running directly on Ubuntu/Debian:
```bash
sudo cp nginx/nginx.conf /etc/nginx/sites-available/kidstube.conf
sudo ln -s /etc/nginx/sites-available/kidstube.conf /etc/nginx/sites-enabled/
sudo nginx -t && sudo systemctl reload nginx
```

---

## 📡 Endpoints Exposed

| Path | Protocol | Purpose |
| :--- | :--- | :--- |
| `http://<IP>:8080/health` | HTTP | Health check probe (returns `200 OK`) |
| `http://<IP>:8080/media/videos/{id}.mp4` | HTTP 206 | Byte-range video stream |
| `http://<IP>:8080/media/thumbs/{id}.webp` | HTTP 200 | WebP thumbnail image |
| `https://<IP>:8443/media/...` | HTTPS | Encrypted TLS streaming endpoint |

---

## 📄 License
Released under the **MIT License**.
