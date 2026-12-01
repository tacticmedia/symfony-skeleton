#syntax=docker/dockerfile:1

# Static Go binary driving the `cron` compose service. A version bump changes both checksums.
FROM scratch AS supercronic_amd64
ADD --checksum=sha256:cc232108374e8e2b537045f2d5eaa1229f619db314c3ba6a14d38b35dc0aa123 --chmod=755 \
    https://github.com/aptible/supercronic/releases/download/v0.2.51/supercronic-linux-amd64 /supercronic

FROM scratch AS supercronic_arm64
ADD --checksum=sha256:4ae22576a78223d8ccdf5f3b3660a5cbb5288416bf0ca96afc4a36d195932b94 --chmod=755 \
    https://github.com/aptible/supercronic/releases/download/v0.2.51/supercronic-linux-arm64 /supercronic

FROM supercronic_${TARGETARCH} AS supercronic

# Edited more often than the packages change, so the dev and prod images add these last.
FROM scratch AS frankenphp_files
COPY --link --chmod=755 frankenphp/docker-entrypoint.sh /usr/local/bin/docker-entrypoint
COPY --link --from=supercronic /supercronic /usr/local/bin/supercronic
COPY --link frankenphp/Caddyfile frankenphp/crontab /etc/frankenphp/

# Base FrankenPHP image
FROM dunglas/frankenphp:1.14.0-php8.6-trixie AS frankenphp_base

SHELL ["/bin/bash", "-euxo", "pipefail", "-c"]

WORKDIR /app

# persistent deps
# hadolint ignore=DL3008
RUN <<-EOF
    apt-get update
    apt-get install -y --no-install-recommends \
        file \
        git
    install-php-extensions \
        @composer \
        intl \
        mbstring \
        pcntl \
        xsl \
        zip
    # shortcut: APCu 5.1.28 does not build on PHP 8.6. When PECL has a release that does,
    # uncomment this and move ext-apcu from suggest back to require in composer.json.
    # install-php-extensions apcu
    rm -rf /var/lib/apt/lists/*
EOF

# https://getcomposer.org/doc/03-cli.md#composer-allow-superuser
ENV COMPOSER_ALLOW_SUPERUSER=1

ENV PHP_INI_SCAN_DIR=":$PHP_INI_DIR/app.conf.d"

# Installing the local CA needs root and write access to the trust stores, which only
# the dev image has. The dev stage clears this.
ENV CADDY_GLOBAL_OPTIONS=skip_install_trust

###> recipes ###
###> doctrine/doctrine-bundle ###
RUN install-php-extensions pdo_pgsql
###< doctrine/doctrine-bundle ###
###< recipes ###

COPY --link frankenphp/conf.d/10-app.ini $PHP_INI_DIR/app.conf.d/

# Dev FrankenPHP image
FROM frankenphp_base AS frankenphp_dev

ENV APP_ENV=dev
ENV XDEBUG_MODE=off
ENV FRANKENPHP_WORKER_CONFIG=watch
# Caddy adds its local CA to the system store and, via certutil from libnss3-tools, to
# the NSS database Chromium reads. The container's own browser then trusts https://php,
# so the e2e journeys are not restricted to plain HTTP.
ENV CADDY_GLOBAL_OPTIONS=""

###> symfony/panther ###
# Chromium and ChromeDriver
ENV PANTHER_NO_SANDBOX=1
# Not mandatory, but recommended
ENV PANTHER_CHROME_ARGUMENTS='--disable-dev-shm-usage'
# hadolint ignore=DL3008
RUN apt-get update && apt-get install -y --no-install-recommends chromium chromium-driver && rm -rf /var/lib/apt/lists/*
###< symfony/panther ###

# dev dependencies
RUN <<-EOF
    apt-get update
    # nodejs, npm: playwright-php runs its bridge on Node.js 20 or later.
    apt-get install -y --no-install-recommends libnss3-tools nodejs npm
    mv "$PHP_INI_DIR/php.ini-development" "$PHP_INI_DIR/php.ini"
    # gd: tacticmedia/qa-bundle
    install-php-extensions gd
    # shortcut: Xdebug 3.5 does not support PHP 8.6, uncomment when PECL has a 3.6 stable release.
    # install-php-extensions xdebug
    git config --system --add safe.directory /app
    # Chromium reads NSS, not the system bundle. Caddy only installs the CA into a
    # database that already exists, so create an empty one for it to write to.
    mkdir -p /root/.pki/nssdb
    certutil -N --empty-password -d sql:/root/.pki/nssdb
    rm -rf /var/lib/apt/lists/*
EOF

COPY --link frankenphp/conf.d/20-app.dev.ini $PHP_INI_DIR/app.conf.d/
# The entrypoint calls these when present, which is only ever in this image.
COPY --link --chmod=755 frankenphp/adopt-unversioned-schema.sh /usr/local/bin/adopt-unversioned-schema
COPY --link --chmod=755 frankenphp/trust-local-ca.sh /usr/local/bin/trust-local-ca
COPY --link --from=frankenphp_files / /

ENTRYPOINT ["docker-entrypoint"]

HEALTHCHECK --start-period=60s CMD php -r 'exit(false === @file_get_contents("http://localhost:2019/metrics", context: stream_context_create(["http" => ["timeout" => 5]])) ? 1 : 0);'
CMD [ "frankenphp", "run", "--config", "/etc/frankenphp/Caddyfile", "--watch" ]

# Builder for the prod FrankenPHP image
FROM frankenphp_base AS frankenphp_prod_builder

ENV APP_ENV=prod

RUN mv "$PHP_INI_DIR/php.ini-production" "$PHP_INI_DIR/php.ini"

COPY --link frankenphp/conf.d/20-app.prod.ini $PHP_INI_DIR/app.conf.d/

# prevent the reinstallation of vendors at every changes in the source code
COPY --link composer.* symfony.* ./
RUN composer install --no-cache --prefer-dist --no-dev --no-autoloader --no-scripts --no-progress

# copy sources
COPY --link --exclude=frankenphp/ . ./

RUN <<-EOF
    mkdir -p var/cache var/log var/share
    composer dump-autoload --classmap-authoritative --no-dev
    # Gzips the locale data; symfony/intl reads it compressed.
    php vendor/symfony/intl/Resources/bin/compress
    composer dump-env prod
    composer run-script --no-dev post-install-cmd
    php bin/console tailwind:build --minify
    php bin/console asset-map:compile
EOF

# The shared libraries FrankenPHP, PHP and the extensions load. The prod stage starts from plain Debian.
RUN <<-'EOF'
    mkdir /tmp/libs
    for target in /usr/local/bin/frankenphp /usr/local/bin/php "$(php -r 'echo ini_get("extension_dir");')"/*.so; do
        ldd "$target"
    done | awk '$3 ~ /^\// {print $3}' | sort -u | while read -r lib; do cp --update=none "$lib" /tmp/libs/; done
EOF

# The complete file tree of the prod image, an allow-list, so the prod stage copies it in one layer.
RUN <<-'EOF'
    rootfs=/rootfs
    mkdir -p $rootfs/app/assets $rootfs/app/bin $rootfs/app/var \
        $rootfs/usr/local/bin $rootfs/usr/local/lib/php $rootfs/usr/local/etc/php \
        $rootfs/usr/lib $rootfs/usr/share \
        $rootfs/etc/ssl/certs \
        $rootfs/data/caddy $rootfs/config/caddy

    # Kernel::getProjectDir() locates the project by composer.json. The entrypoint reads .env.
    cp -a composer.json .env .env.local.php config migrations public src templates translations vendor $rootfs/app/
    cp -a bin/console $rootfs/app/bin/
    # Read at run time: the email stylesheets (@email in twig.yaml) and the UX icons.
    cp -a assets/email assets/icons $rootfs/app/assets/
    cp -a var/cache var/log var/share $rootfs/app/var/

    cp -a /usr/local/bin/frankenphp /usr/local/bin/php /usr/local/bin/docker-php-entrypoint $rootfs/usr/local/bin/
    cp -a /usr/local/lib/php/extensions $rootfs/usr/local/lib/php/
    cp -a /usr/local/etc/php/conf.d /usr/local/etc/php/php.ini /usr/local/etc/php/app.conf.d $rootfs/usr/local/etc/php/
    cp -a /tmp/libs/. $rootfs/usr/lib/
    # Go's time package needs zoneinfo for the crontab's CRON_TZ; slim ships no tzdata.
    cp -a /usr/share/zoneinfo $rootfs/usr/share/
    # CA certificates for TLS. MIME type detection uses ext-fileinfo, so no `file` binary.
    cp -a /etc/ssl/certs/ca-certificates.crt $rootfs/etc/ssl/certs/
    cp -a /etc/ssl/openssl.cnf $rootfs/etc/ssl/

    # www-data is 33 in Debian. Group 0 + g=u for arbitrary-UID runtimes (e.g. OpenShift).
    chown -R 33:0 $rootfs/app/var
    chmod -R g=u $rootfs/app/var
    chown -R 33:33 $rootfs/data $rootfs/config
EOF

# Prod FrankenPHP image
FROM debian:13-slim@sha256:a29215f6a35e51e22adffa17f89e9d2ef06214e64a2bad10d765c46aea49f11f AS frankenphp_prod

SHELL ["/bin/bash", "-euxo", "pipefail", "-c"]

ENV APP_ENV=prod
ENV PHP_INI_SCAN_DIR=":/usr/local/etc/php/app.conf.d"
ENV OPENSSL_CONF=/etc/ssl/openssl.cnf XDG_CONFIG_HOME=/config XDG_DATA_HOME=/data
# This stage starts from Debian, so it does not inherit the base stage's value.
ENV CADDY_GLOBAL_OPTIONS=skip_install_trust

# Remove setuid/setgid bits
RUN find / -xdev -perm /6000 -type f -exec chmod a-s {} + 2>/dev/null || true

COPY --link --from=frankenphp_prod_builder /rootfs /
COPY --link --from=frankenphp_files / /

USER www-data

WORKDIR /app

ENTRYPOINT ["docker-entrypoint"]

HEALTHCHECK --start-period=60s CMD php -r 'exit(false === @file_get_contents("http://localhost:2019/metrics", context: stream_context_create(["http" => ["timeout" => 5]])) ? 1 : 0);'
CMD [ "frankenphp", "run", "--config", "/etc/frankenphp/Caddyfile" ]
