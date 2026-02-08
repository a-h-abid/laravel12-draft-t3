# syntax=docker/dockerfile:1

# ==============================================================================
# 1. Base Stage: Common dependencies and PHP extensions
# ==============================================================================
FROM serversideup/php:8.4-fpm-nginx AS base

LABEL maintainer="Ahmedul Haque Abid <a_h_abid@hotmail.com>"

ARG TIMEZONE="Asia/Dhaka"
ENV TZ="${TIMEZONE}"

USER root

# Install additional PHP extensions in a single layer
# Some may already be included in serversideup/php; install-php-extensions handles duplicates gracefully
# Sorted alphabetically for easier maintenance
RUN install-php-extensions \
    amqp \
    bcmath \
    curl \
    decimal \
    exif \
    ffi \
    fileinfo \
    gettext \
    grpc \
    intl \
    openssl \
    opentelemetry \
    pcntl \
    pdo \
    pdo_mysql \
    pdo_pgsql \
    protobuf \
    redis \
    sockets \
    uuid \
    zip

# Set working directory
WORKDIR /app

# Configure serversideup base directory and NGINX webroot
ENV APP_BASE_DIR="/app" \
    NGINX_WEBROOT="/app/public"

ENV PHP_INI_OUTPUT_BUFFERING=4096 \
    PHP_INI_MAX_EXECUTION_TIME=60 \
    PHP_INI_MAX_INPUT_TIME=60 \
    PHP_INI_MEMORY_LIMIT="1G" \
    PHP_INI_DISPLAY_ERRORS="Off" \
    PHP_INI_DISPLAY_STARTUP_ERRORS="Off" \
    PHP_INI_POST_MAX_SIZE="2M" \
    PHP_INI_FILE_UPLOADS="On" \
    PHP_INI_UPLOAD_MAX_FILESIZE="2M" \
    PHP_INI_MAX_FILE_UPLOADS="2" \
    PHP_INI_ALLOW_URL_FOPEN="On" \
    PHP_INI_ERROR_LOG="" \
    PHP_INI_DATE_TIMEZONE="${TIMEZONE}" \
    PHP_INI_SESSION_SAVE_HANDLER="files" \
    PHP_INI_SESSION_SAVE_PATH="/tmp" \
    PHP_INI_SESSION_USE_STRICT_MODE=0 \
    PHP_INI_SESSION_USE_COOKIES=1 \
    PHP_INI_SESSION_USE_ONLY_COOKIES=1 \
    PHP_INI_SESSION_NAME="APP_SSID" \
    PHP_INI_SESSION_COOKIE_SECURE="On" \
    PHP_INI_SESSION_COOKIE_LIFETIME=0 \
    PHP_INI_SESSION_COOKIE_PATH="/" \
    PHP_INI_SESSION_COOKIE_DOMAIN="" \
    PHP_INI_SESSION_COOKIE_HTTPONLY="On" \
    PHP_INI_SESSION_COOKIE_SAMESITE="" \
    PHP_INI_SESSION_UPLOAD_PROGRESS_NAME="APP_UPLOAD_PROGRESS" \
    PHP_INI_OPCACHE_ENABLE=1 \
    PHP_INI_OPCACHE_ENABLE_CLI=1 \
    PHP_INI_OPCACHE_MEMORY_CONSUMPTION=512 \
    PHP_INI_OPCACHE_INTERNED_STRINGS_BUFFER=32 \
    PHP_INI_OPCACHE_MAX_ACCELERATED_FILES=1000000 \
    PHP_INI_OPCACHE_MAX_WASTED_PERCENTAGE=25 \
    PHP_INI_OPCACHE_USE_CWD=0 \
    PHP_INI_OPCACHE_VALIDATE_TIMESTAMPS=0 \
    PHP_INI_OPCACHE_REVALIDATE_FREQ=0 \
    PHP_INI_OPCACHE_SAVE_COMMENTS=0 \
    PHP_INI_OPCACHE_ENABLE_FILE_OVERRIDE=1 \
    PHP_INI_OPCACHE_MAX_FILE_SIZE=0 \
    PHP_INI_OPCACHE_FAST_SHUTDOWN=1 \
    PHP_INI_OPCACHE_ERROR_LOG="" \
    PHP_INI_OPCACHE_PRELOAD="/app/preload.php" \
    PHP_INI_OPCACHE_PRELOAD_USER="appuser" \
    PHP_INI_OPCACHE_JIT="tracing" \
    PHP_INI_OPCACHE_JIT_BUFFER_SIZE="256M"

# ==============================================================================
# 2. Development Stage
# ==============================================================================
FROM base AS dev

# Composer is already included in serversideup/php image

# Install Xdebug for debugging
RUN install-php-extensions xdebug

# Copy development php.ini settings
COPY docker/php/php-ini/php.ini /usr/local/etc/php/conf.d/custom.ini
COPY docker/php/php-ini/xdebug.ini /usr/local/etc/php/conf.d/xdebug.ini

# Add non-root user for development with configurable UID and GID
ARG UID=1000
ARG GID=1000

RUN groupadd -g "${GID}" appuser \
    && useradd -u "${UID}" -g appuser -m appuser \
    && chown -R appuser:appuser /app

# Run PHP-FPM child processes as appuser
ENV PHP_FPM_CHILD_PROCESS_USER="appuser" \
    PHP_FPM_CHILD_PROCESS_GROUP="appuser"

ENV PHP_INI_XDEBUG_MODE="off" \
    PHP_INI_XDEBUG_OUTPUT_DIR="/tmp/xdebug/" \
    PHP_INI_XDEBUG_CLIENT_HOST="host.docker.internal" \
    PHP_INI_XDEBUG_CLIENT_PORT=10000 \
    PHP_INI_XDEBUG_START_WITH_REQUEST="yes"

# S6 Overlay manages NGINX and PHP-FPM processes - no CMD needed

# ==============================================================================
# 3. Production Build Stage (Prepare dependencies)
# ==============================================================================
FROM base AS build

# Composer is already included in serversideup/php image

# Copy composer files first to leverage Docker cache
COPY composer.json composer.lock ./

# Install dependencies (no dev packages, optimized autoloader)
RUN composer install --no-dev --no-scripts --no-autoloader --prefer-dist --no-progress

# Copy application files (order matters for cache efficiency)
# Copy directories that change less frequently first
COPY bootstrap/ bootstrap/
COPY config/ config/
COPY database/ database/
COPY public/ public/
COPY resources/ resources/
COPY routes/ routes/
COPY app/ app/
COPY artisan ./

# Finish composer setup with optimizations
RUN composer dump-autoload --optimize --no-dev --classmap-authoritative

# ==============================================================================
# 4. Production Stage
# ==============================================================================
FROM base AS prod

# Copy PHP config
COPY docker/php/php-ini/php.ini /usr/local/etc/php/conf.d/custom.ini

# Add non-root user with configurable UID and GID
ARG UID=1000
ARG GID=1000

RUN groupadd -g "${GID}" appuser \
    && useradd -u "${UID}" -g appuser -m appuser \
    && chown -R appuser:appuser /app

# Copy application from build stage
COPY --from=build --chown=appuser:appuser /app /app

# Run PHP-FPM child processes as appuser
ENV PHP_FPM_CHILD_PROCESS_USER="appuser" \
    PHP_FPM_CHILD_PROCESS_GROUP="appuser"

# Set production environment variables
ENV APP_ENV=production \
    APP_DEBUG=false \
    LOG_CHANNEL=stderr

# Copy entrypoint
COPY --chown=appuser:appuser --chmod=a+x docker/php/entrypoint.sh /usr/local/bin/entrypoint.sh
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]

# S6 Overlay init manages NGINX and PHP-FPM supervision
CMD ["/init"]

HEALTHCHECK --interval=30s --timeout=5s --start-period=5s --retries=3 \
    CMD curl -f http://localhost:8080/up || exit 1
