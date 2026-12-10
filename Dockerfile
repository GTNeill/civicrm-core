FROM civicrm/civicrm:6.21.2-php8.5@sha256:80d4c9cbddd1285cdf557fa0a4b8bc4b2c0be66d9ab4a68143a401ac2249bc97

# Supercronic preserves Railway's environment and logs runs to the container.
RUN set -eu; \
    case "$(dpkg --print-architecture)" in \
      amd64) arch=amd64; sha=feefa310da569c81b99e1027b86b27b51e6ee9ab647747b49099645120cfc671 ;; \
      arm64) arch=arm64; sha=f1f8585c66de020fef494dd636058f99949d108f569fef00016a1c8b9eb145b3 ;; \
      *) echo 'Unsupported architecture for Supercronic' >&2; exit 1 ;; \
    esac; \
    curl -fsSL --retry 3 --max-time 120 "https://github.com/aptible/supercronic/releases/download/v0.2.33/supercronic-linux-$arch" -o /usr/local/bin/supercronic; \
    echo "$sha  /usr/local/bin/supercronic" | sha256sum -c -; \
    chmod 0755 /usr/local/bin/supercronic; \
    command -v flock
COPY --chmod=0644 civicrm.crontab /etc/civicrm.crontab
RUN /usr/local/bin/supercronic -test /etc/civicrm.crontab

# PHP runs as an Apache module in this image. Keep only prefork enabled.
RUN set -eu; \
    a2dismod mpm_event mpm_worker; \
    a2enmod mpm_prefork; \
    apache2ctl configtest; \
    apache2ctl -M > /tmp/apache-modules; \
    test "$(grep -Ec '^[[:space:]]*mpm_.*_module[[:space:]]' /tmp/apache-modules)" -eq 1; \
    grep -Eq '^[[:space:]]*mpm_prefork_module[[:space:]]' /tmp/apache-modules; \
    rm /tmp/apache-modules

RUN set -eu; \
    mkdir /opt/civicrm-volume-seed; \
    for dir in private public ext; do \
      if [ ! -d "/var/www/html/$dir" ]; then \
        install -d -o www-data -g www-data -m 0755 "/var/www/html/$dir"; \
      fi; \
      mv "/var/www/html/$dir" "/opt/civicrm-volume-seed/$dir"; \
      ln -s "/data/$dir" "/var/www/html/$dir"; \
      chown -h www-data:www-data "/var/www/html/$dir"; \
    done
COPY --chmod=0755 railway-entrypoint.sh /usr/local/bin/railway-entrypoint
ENTRYPOINT ["/usr/local/bin/railway-entrypoint"]
CMD ["apache2-foreground"]
EXPOSE 80
