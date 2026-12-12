#!/bin/bash
# Instala y configura WordPress con WP-CLI
set -e

RUTA=/var/www/wordpress
URL=https://localhost:$HOST_HTTPS_PORT

# El administrador no puede llamarse admin
if [ "$WP_ADMIN_USER" = "admin" ]; then
  echo "El administrador no puede llamarse admin"
  exit 1
fi

# Instalar WP-CLI
if [ ! -f /usr/local/bin/wp ]; then
  curl -sSL -o /usr/local/bin/wp https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar
  chmod +x /usr/local/bin/wp
fi

# WP-CLI se ejecuta con el usuario www-data
mkdir -p /var/cache/wp-cli
chown www-data:www-data /var/cache/wp-cli /var/www/wordpress
wp() {
  sudo -u www-data env WP_CLI_CACHE_DIR=/var/cache/wp-cli /usr/local/bin/wp --path=$RUTA "$@"
}

# Descargar WordPress y crear wp-config.php
if [ ! -f $RUTA/wp-load.php ]; then
  wp core download
fi
if [ ! -f $RUTA/wp-config.php ]; then
  wp config create --dbname=$DB_NAME --dbuser=$DB_USER --dbpass=$DB_PASS
fi

# Instalación sin el asistente del navegador
if ! wp core is-installed; then
  wp core install --url=$URL --title="$WP_TITLE" --admin_user=$WP_ADMIN_USER \
    --admin_password=$WP_ADMIN_PASS --admin_email=$WP_ADMIN_EMAIL --skip-email
fi

# Intento de poner el idioma español; si no está disponible, se sigue en inglés
wp language core install es_ES --activate || true

# Zona horaria y enlaces permanentes
wp option update timezone_string Europe/Madrid
wp rewrite structure '/%postname%/'

# Tema y plugins
wp theme install $WP_THEME --activate
for p in $WP_PLUGINS; do
  wp plugin install $p --activate
done

# Usuarios con distintos roles
wp user create $WP_EDITOR_USER editor@example.com --role=editor --user_pass=$WP_EDITOR_PASS || true
wp user create $WP_AUTHOR_USER autor@example.com --role=author --user_pass=$WP_AUTHOR_PASS || true
wp user create $WP_CONTRIBUTOR_USER colaborador@example.com --role=contributor --user_pass=$WP_CONTRIBUTOR_PASS || true

# Una página y dos entradas
wp post create --post_type=page --post_status=publish --post_title="Sobre mí" \
  --post_content="Página de prueba creada desde el script." || true
wp post create --post_status=publish --post_title="Primera entrada" \
  --post_content="Entrada creada con WP-CLI." || true
wp post create --post_status=publish --post_title="Segunda entrada" \
  --post_content="Otra entrada creada con WP-CLI." || true

# Propietario y permisos: carpetas 755, ficheros 644 y wp-config.php 640
chown -R www-data:www-data $RUTA
find $RUTA -type d -exec chmod 755 {} +
find $RUTA -type f -exec chmod 644 {} +
chmod 640 $RUTA/wp-config.php
