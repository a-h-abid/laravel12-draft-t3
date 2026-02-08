#!/usr/bin/env sh

set -e

php artisan config:cache
php artisan package:discover --ansi
php artisan event:cache
php artisan route:cache
php artisan view:cache

exec "$@"
