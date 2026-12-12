#!/bin/bash
# Instala la pila LEMP: Nginx, PHP-FPM y MariaDB
set -e
export DEBIAN_FRONTEND=noninteractive

# Paquetes (PHP con las extensiones que necesita WordPress)
apt-get update
apt-get install -y nginx mariadb-server php-fpm php-mysql php-curl php-gd \
  php-mbstring php-xml php-zip php-intl php-imagick php-cli curl openssl

# En Debian 12 la versión de PHP es la 8.2
PHP_VER=$(ls /etc/php | tail -1)

# MariaDB: solo escucha en local
cat > /etc/mysql/mariadb.conf.d/99-local.cnf <<EOF
[mysqld]
bind-address = 127.0.0.1
EOF
systemctl restart mariadb

# Base de datos y usuario con permisos solo sobre esa base de datos
mariadb <<EOF
CREATE DATABASE IF NOT EXISTS $DB_NAME CHARACTER SET utf8mb4;
CREATE USER IF NOT EXISTS '$DB_USER'@'localhost' IDENTIFIED BY '$DB_PASS';
GRANT ALL PRIVILEGES ON $DB_NAME.* TO '$DB_USER'@'localhost';
FLUSH PRIVILEGES;
EOF

# PHP: subida de ficheros de 64 MB
cat > /etc/php/$PHP_VER/fpm/conf.d/99-wordpress.ini <<EOF
upload_max_filesize = 64M
post_max_size = 64M
memory_limit = 256M
expose_php = Off
EOF
systemctl restart php$PHP_VER-fpm

# Nginx: subida de 64 MB y sitio de WordPress (por ahora solo HTTP)
echo "client_max_body_size 64M;" > /etc/nginx/conf.d/subidas.conf
rm -f /etc/nginx/sites-enabled/default
mkdir -p /var/www/wordpress

cat > /etc/nginx/sites-available/wordpress <<EOF
server {
    listen 80 default_server;
    server_name localhost;
    root /var/www/wordpress;
    index index.php;

    location / {
        try_files \$uri \$uri/ /index.php?\$args;
    }

    location ~ \.php\$ {
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:/run/php/php$PHP_VER-fpm.sock;
    }
}
EOF
ln -sf /etc/nginx/sites-available/wordpress /etc/nginx/sites-enabled/wordpress
nginx -t
systemctl restart nginx
