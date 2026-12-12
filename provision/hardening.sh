#!/bin/bash
# Refuerzo de seguridad. Se lanza después del primer WPScan:
#   vagrant provision --provision-with hardening
set -e

RUTA=/var/www/wordpress

wp() {
  sudo -u www-data env WP_CLI_CACHE_DIR=/var/cache/wp-cli /usr/local/bin/wp --path=$RUTA "$@"
}

# 1. Prohibir la edición de temas y plugins desde el panel
wp config set DISALLOW_FILE_EDIT true --raw

# 2. Ocultar la versión de Nginx
sed -i 's/^\s*#\?\s*server_tokens.*/\tserver_tokens off;/' /etc/nginx/nginx.conf

# 3. Ocultar la versión de WordPress
mkdir -p $RUTA/wp-content/mu-plugins
cat > $RUTA/wp-content/mu-plugins/ocultar-version.php <<EOF
<?php
// Quita la etiqueta generator de la cabecera y de los feeds
remove_action('wp_head', 'wp_generator');
add_filter('the_generator', '__return_empty_string');
EOF

# 4. Borrar ficheros que dan información
rm -f $RUTA/readme.html $RUTA/license.txt $RUTA/licencia.txt $RUTA/wp-config-sample.php

# 5. Limitar los intentos de inicio de sesión con un plugin
wp plugin install limit-login-attempts-reloaded --activate

# 6. Bloquear xmlrpc.php y los ficheros de información en Nginx
cat > /etc/nginx/snippets/refuerzo.conf <<EOF
location = /xmlrpc.php { deny all; }
location ~* ^/(readme\.html|license\.txt|licencia\.txt)\$ { return 404; }
EOF

# Permisos otra vez, por si han cambiado
chown -R www-data:www-data $RUTA
find $RUTA -type d -exec chmod 755 {} +
find $RUTA -type f -exec chmod 644 {} +
chmod 640 $RUTA/wp-config.php

nginx -t
systemctl restart nginx
