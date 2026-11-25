# syntax=docker/dockerfile:1

# Base image: Node 22 (LTS) on Alpine. Pin it by digest in CI / ECR (BASE_IMAGE=node:22-alpine3.22@sha256:...) so a rebuild
# never changes the base without a review; rebuild regularly so the OS packages are patched.
ARG BASE_IMAGE=node:22-alpine3.22


# ---- Stage 1: production dependencies -------------------------------------------------------------------------
FROM ${BASE_IMAGE} AS deps
WORKDIR /build

# The lockfile is part of the build (`npm ci`), so every build installs exactly the versions that were reviewed.
COPY src/package.json src/package-lock.json ./

# --omit=dev: no test or lint tools in the image. --ignore-scripts: skips the `prepare` script (husky, a dev tool).
# No native add-ons in the tree.
RUN npm ci --omit=dev --ignore-scripts --no-audit --no-fund \
 && npm cache clean --force


# ---- Stage 2: the image that runs -------------------------------------------------------------------------------
FROM ${BASE_IMAGE} AS runtime

# Pick up OS package fixes released since the base image was built.
RUN apk upgrade --no-cache

WORKDIR /var/src
COPY --from=deps /build/node_modules ./node_modules
COPY src ./

# Never run as root. The app writes nothing to disk, so the files stay owned by root (read-only for the app).
USER node

EXPOSE 3123

# Liveness only: healthy when the app accepts connections on its port.
HEALTHCHECK --interval=30s --timeout=5s --start-period=60s --retries=3 \
  CMD node -e "const s=require('net').connect(process.env.APPLICATION_PORT||3123,'127.0.0.1');s.on('connect',()=>process.exit(0));s.on('error',()=>process.exit(1));setTimeout(()=>process.exit(1),4000)"

# The environment is set by the deployment, not by the image.
CMD ["node", "app.js"]
