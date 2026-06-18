# ============================================================
# Per-site PHP runtime — Apache + mod_php (honors legacy .htaccess)
# Build is parameterized: legacy sites can pin an older PHP via
#   PHP_VERSION in the site's .env  (e.g. 7.4 for very old code).
# Document root is BIND-MOUNTED at runtime (see docker-compose.yml),
# so the image stays small and content/backups live on the host.
# ============================================================
ARG PHP_VERSION=8.2
FROM php:${PHP_VERSION}-apache

# --- OS deps for the common PHP extensions legacy PHP/MySQL sites need ---
RUN apt-get update && apt-get install -y --no-install-recommends \
        libpng-dev libjpeg-dev libfreetype6-dev libwebp-dev \
        libzip-dev libonig-dev libxml2-dev libicu-dev \
        default-mysql-client unzip curl \
 && docker-php-ext-configure gd --with-freetype --with-jpeg --with-webp \
 && docker-php-ext-install -j"$(nproc)" \
        mysqli pdo_mysql gd zip mbstring exif intl opcache \
 && a2enmod rewrite headers expires deflate remoteip \
 && rm -rf /var/lib/apt/lists/*

# --- Allow .htaccess overrides (cPanel sites rely on mod_rewrite) ---
RUN { \
      echo '<Directory /var/www/html/>'; \
      echo '    Options -Indexes +FollowSymLinks'; \
      echo '    AllowOverride All'; \
      echo '    Require all granted'; \
      echo '</Directory>'; \
      echo '# Deny direct download of dumps/backups/secrets that cPanel'; \
      echo '# exports leave in the docroot. Server-level guard for IP:port'; \
      echo '# mode (no edge nginx); mirrors the nginx vhost deny list.'; \
      echo '# Whitelist legit downloads per-site in public_html/.htaccess.'; \
      echo '<FilesMatch "(?i)\.(sql|sql\.gz|tar\.gz|tgz|tar|gz|bak|backup|old|orig|swp|env|log|ini|zip|rar|7z)$">'; \
      echo '    Require all denied'; \
      echo '</FilesMatch>'; \
    } > /etc/apache2/conf-available/zz-overrides.conf \
 && a2enconf zz-overrides

# --- Trust the edge proxy so $_SERVER['REMOTE_ADDR'] is the real client ---
RUN { \
      echo 'RemoteIPHeader X-Forwarded-For'; \
      echo 'RemoteIPTrustedProxy 172.16.0.0/12'; \
    } > /etc/apache2/conf-available/zz-remoteip.conf \
 && a2enconf zz-remoteip

# --- PHP + Opcache production tuning ---
COPY opcache.ini /usr/local/etc/php/conf.d/zz-opcache.ini
COPY php.ini     /usr/local/etc/php/conf.d/zz-app.ini

# --- Hide server banners ---
RUN sed -ri 's/^ServerTokens .*/ServerTokens Prod/'   /etc/apache2/conf-available/security.conf \
 && sed -ri 's/^ServerSignature .*/ServerSignature Off/' /etc/apache2/conf-available/security.conf

WORKDIR /var/www/html
HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 \
  CMD curl -fsS http://localhost/ >/dev/null || exit 1
