# syntax=docker/dockerfile:1

# ==============================================================================
# Base stage - Common dependencies for all stages
# ==============================================================================
FROM node:24-alpine AS base

# Install security updates and required packages
RUN apk update \
    && apk add --no-cache dumb-init \
    && rm -rf /var/cache/apk/*

# Set working directory
WORKDIR /app

# Create non-root user with configurable UID/GID
ARG UID=1000
ARG GID=1000
RUN if [ "${UID}" = "1000" ] && [ "${GID}" = "1000" ]; then \
        # Remove default node user when using default UID/GID
        deluser node 2>/dev/null || true; \
        delgroup node 2>/dev/null || true; \
    fi && \
    addgroup -g ${GID} -S appuser && \
    adduser -u ${UID} -S appuser -G appuser && \
    chown -R appuser:appuser /app

# Switch to non-root user
USER appuser

# ==============================================================================
# Dependencies stage - Install dependencies with layer caching
# ==============================================================================
FROM base AS dependencies

# Copy package files first for better layer caching
COPY --chown=appuser:appuser package.json package-lock.json* ./

# Install dependencies based on lock file
RUN --mount=type=cache,target=/home/appuser/.npm \
    npm ci --include=dev

# ==============================================================================
# Development stage - For local development with hot reload
# ==============================================================================
FROM dependencies AS development

ENV NODE_ENV=development

# Expose Vite dev server port
EXPOSE 5173

# Use dumb-init to handle signals properly
ENTRYPOINT ["/usr/bin/dumb-init", "--"]

# Default command for development
CMD ["npm", "run", "dev"]

# ==============================================================================
# Build stage - Build production assets
# ==============================================================================
FROM dependencies AS build

# Copy application source
COPY --chown=appuser:appuser . .

# Build the application
RUN npm run build

# ==============================================================================
# Production dependencies - Install only production dependencies
# ==============================================================================
FROM base AS prod-dependencies

# Copy package files
COPY --chown=appuser:appuser package.json package-lock.json* ./

# Install only production dependencies
RUN --mount=type=cache,target=/home/appuser/.npm \
    npm ci --omit=dev && \
    npm cache clean --force

# ==============================================================================
# Production stage - Optimized production image
# ==============================================================================
FROM base AS production

ENV NODE_ENV=production

# Copy production dependencies
COPY --from=prod-dependencies --chown=appuser:appuser /app/node_modules ./node_modules

# Copy package.json for metadata
COPY --chown=appuser:appuser package.json ./

# Copy built assets from build stage
COPY --from=build --chown=appuser:appuser /app/public/build ./public/build

# Expose application port
EXPOSE 5173

# Health check
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
    CMD node -e "require('http').get('http://localhost:5173/health', (r) => {process.exit(r.statusCode === 200 ? 0 : 1)})"

# Use dumb-init to handle signals properly
ENTRYPOINT ["/usr/bin/dumb-init", "--"]

# Default command for production
CMD ["node", "server.js"]
