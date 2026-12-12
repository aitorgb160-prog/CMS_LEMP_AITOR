#!/bin/bash
# Configura HTTPS en Nginx con un certificado autofirmado
set -e

RUTA=/var/www/wordpress
URL=https://localhost:$HOST_HTTPS_PORT
PHP_VER=$(ls /etc/php | tail -1)

wp() {
  sudo -u www-data env WP_CLI_CACHE_DIR=/var/cache/wp-cli /usr/local/bin/wp --path=$RUTA "$@"
}

# Certificado autofirmado válido para localhost (con SAN)
openssl req -x509 -nodes -newkey rsa:2048 -days 365 \
  -keyout /etc/ssl/private/wordpress.key -out /etc/ssl/certs/wordpress.crt \
  -subj "/CN=localhost" -addext "subjectAltName=DNS:localhost"

# Fichero para las reglas del refuerzo (de momento vacío)
touch /etc/nginx/snippets/refuerzo.conf

cat > /etc/nginx/sites-available/wordpress <<EOF
# HTTP: redirige siempre a HTTPS.
# Hay que poner el puerto 8443 porque el navegador no entra por el 443.
server {
    listen 80 default_server;
    server_name localhost;
    return 301 https://localhost:$HOST_HTTPS_PORT\$request_uri;
}

# HTTPS con HTTP/2
server {
    listen 443 ssl http2 default_server;
    server_name localhost;

    ssl_certificate /etc/ssl/certs/wordpress.crt;
    ssl_certificate_key /etc/ssl/private/wordpress.key;

    root /var/www/wordpress;
    index index.php;

    include /etc/nginx/snippets/refuerzo.conf;

    location / {
        try_files \$uri \$uri/ /index.php?\$args;
    }

    location ~ \.php\$ {
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:/run/php/php$PHP_VER-fpm.sock;
    }
}
EOF
nginx -t
systemctl restart nginx

# WordPress con HTTPS (evita contenido mixto)
wp option update home $URL
wp option update siteurl $URL
wp config set FORCE_SSL_ADMIN true --raw
chmod 640 $RUTA/wp-config.php
