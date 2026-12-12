# Despliegue de WordPress con pila LEMP, HTTPS y auditoría con WPScan
 
**Autor:** Aitor Guerrero Barrero  
**Ciclo:** IAW-ASIR2  
**Vídeo:** https://drive.google.com/file/d/1MsqSHmxBbM4Oo3nxkovzt8rg24lXtuB2/view?usp=sharing

---

## Índice
 
1. [Introducción](#1-introducción)
2. [Comienzo](#2-comienzo)
3. [Infraestructura: Vagrantfile y fichero .env](#3-infraestructura-vagrantfile-y-fichero-env)
4. [Pila LEMP (`provision/lemp.sh`)](#4-pila-lemp-provisionlempsh)
5. [WordPress con WP-CLI (`provision/wordpress.sh`)](#5-wordpress-con-wp-cli-provisionwordpresssh)
6. [HTTPS en Nginx (`provision/https.sh`)](#6-https-en-nginx-provisionhttpssh)
7. [Seguridad y auditoría con WPScan](#7-seguridad-y-auditoría-con-wpscan)
8. [Problemas encontrados y soluciones](#8-problemas-encontrados-y-soluciones)
9. [Bibliografía y uso de IA](#9-bibliografía-y-uso-de-ia)
 
---

## 1. Introducción
 
En esta tarea se despliega el CMS **WordPress** en una única máquina con una **pila LEMP**, todo el despliegue es automatizado.
 
Además, el sitio se sirve por **HTTPS** con HTTP/2, se refuerza su seguridad y se audita con **WPScan** antes y después del refuerzo.
 
**Infraestructura utilizada:**
 
| Elemento | Valor |
|---|---|
| Máquina virtual | Debian 12 (`debian/bookworm64`) |
| Nombre de la máquina | `lempAitor` |
| Memoria | 2048 MB |
| Puertos mapeados | 8080 (anfitrión) -> 80 (máquina) y 8443 (anfitrión) -> 443 (máquina) |
| Servidor web | Nginx 1.22 |
| PHP | PHP 8.2 con PHP-FPM |
| Base de datos | MariaDB 10.11 |
| Gestión de WordPress | WP-CLI |
 
![Estado de la máquina tras vagrant up](img/vagrant_up.png)
 
![Hostname de la máquina](img/hostname.png)
 
---

## 2. Comienzo

Al terminar el vagrant up, el sitio está disponible en **https://localhost:8443**. Cualquier petición a `http://localhost:8080` se redirige automáticamente a HTTPS.
 
El refuerzo de seguridad no forma parte de vagrant up, porque primero hay que auditar el sitio sin reforzar. Se lanza después con:
 
```
vagrant provision --provision-with hardening
```

---

## 3. Infraestructura: Vagrantfile y fichero .env
 
### 3.1. Fichero `.env`
 
Todas las variables (usuarios, contraseñas, nombre del sitio, puertos...) están en un fichero `.env`. En el repositorio solo se sube `.env.example`, con valores de ejemplo. El `.env` real no se sube a GitHub por seguridad.
 
| Variable | Uso |
|---|---|
| `VM_NAME`, `HOST_HTTP_PORT`, `HOST_HTTPS_PORT` | Nombre de la máquina y puertos del anfitrión |
| `DB_NAME`, `DB_USER`, `DB_PASS` | Base de datos de WordPress y su usuario |
| `WP_TITLE`, `WP_THEME`, `WP_PLUGINS` | Título del sitio, tema y plugins |
| `WP_ADMIN_*`, `WP_EDITOR_*`, `WP_AUTHOR_*`, `WP_CONTRIBUTOR_*` | Usuarios de WordPress y sus contraseñas |
| `WPSCAN_API_TOKEN` | Token de la API de WPScan (solo en el anfitrión) |


### 3.2. Vagrantfile
 
El `Vagrantfile` lee el fichero `.env` y guarda las variables en un diccionario.
 
```
env_file = File.exist?(File.join(__dir__, ".env")) ? ".env" : ".env.example"
```
 
Después define la máquina:
 
- Box `debian/bookworm64` y nombre `lempAitor` (que también es el hostname).
- Carpeta compartida desactivada: los scripts se envían con los aprovisionadores `shell`.
- Puertos mapeados 8080→80 y 8443→443.
- 2048 MB de memoria en VirtualBox.

Los aprovisionadores se ejecutan en este orden y todos reciben las variables del `.env`:
 
```
config.vm.provision "lemp",      type: "shell", path: "provision/lemp.sh",      env: env
config.vm.provision "wordpress", type: "shell", path: "provision/wordpress.sh", env: env
config.vm.provision "https",     type: "shell", path: "provision/https.sh",     env: env
config.vm.provision "hardening", type: "shell", path: "provision/hardening.sh", env: env, run: "never"
```
 
El aprovisionador `hardening` lleva `run: "never"`, por que solo se ejecuta cuando se pide de forma explícita.
 
---

## 4. Pila LEMP (`provision/lemp.sh`)
 
El script usa `set -e` para detenerse ante cualquier error y `DEBIAN_FRONTEND=noninteractive` para que `apt` no haga preguntas.
 
**1. Paquetes.** Instala Nginx, MariaDB y PHP-FPM con las extensiones que necesita WordPress:
 
```
apt-get install -y nginx mariadb-server php-fpm php-mysql php-curl php-gd \
  php-mbstring php-xml php-zip php-intl php-imagick php-cli curl openssl
```
 
La versión de PHP se obtiene con `ls /etc/php` (en Debian 12 es la 8.2) y se guarda en la variable `PHP_VER`.
 
**2. MariaDB solo accesible desde la propia máquina.** Se crea el fichero `/etc/mysql/mariadb.conf.d/99-local.cnf` con `bind-address = 127.0.0.1` y se reinicia el servicio.
 
**3. Base de datos y usuario con permisos limitados.** El usuario solo existe para `localhost` y tiene permisos únicamente sobre la base de datos de WordPress:

```
CREATE DATABASE IF NOT EXISTS $DB_NAME CHARACTER SET utf8mb4;
CREATE USER IF NOT EXISTS '$DB_USER'@'localhost' IDENTIFIED BY '$DB_PASS';
GRANT ALL PRIVILEGES ON $DB_NAME.* TO '$DB_USER'@'localhost';
```

![Permisos del usuario de la base de datos](img/permisos_bd.png)  

**4. Tamaño de subida de 64 MB.** En PHP se crea `/etc/php/8.2/fpm/conf.d/99-wordpress.ini` con `upload_max_filesize = 64M` y `post_max_size = 64M` (además de `memory_limit = 256M` y `expose_php = Off`, que oculta la versión de PHP). En Nginx se crea `/etc/nginx/conf.d/subidas.conf` con `client_max_body_size 64M;`.

 **5. Sitio de Nginx.** Se elimina el sitio por defecto y se crea `/etc/nginx/sites-available/wordpress`, que de momento solo atiende por HTTP. El script `https.sh` lo sustituirá más adelante.

![Estado de los servicios](img/servicios.png)  

![Estado de los puertos](img/puertos.png)  


## 5. WordPress con WP-CLI (`provision/wordpress.sh`)
 
**1. Comprobación del administrador.** El script se detiene si el administrador se llama `admin`:
 
```
if [ "$WP_ADMIN_USER" = "admin" ]; then
  echo "El administrador no puede llamarse admin"
  exit 1
fi
```
 
**2. Instalación de WP-CLI.** Se descarga el fichero `wp-cli.phar` y se guarda como `/usr/local/bin/wp`. Para ejecutar WP-CLI con el usuario del servidor web se hace una función:
 
```
wp() {
  sudo -u www-data env WP_CLI_CACHE_DIR=/var/cache/wp-cli /usr/local/bin/wp --path=$RUTA "$@"
}
```

De esta forma, todos los ficheros que crea WP-CLI pertenecen a `www-data`.
 
**3. Descarga y configuración.** `wp core download` descarga WordPress y `wp config create` genera `wp-config.php` con los datos de la base de datos. Ambos pasos se omiten si ya existen, así que el script se puede lanzar varias veces sin romper nada.
 
**4. Instalación sin asistente.** Se instala con `wp core install`, usando directamente la URL HTTPS (`https://localhost:8443`) y el título del sitio, que lleva mi nombre (*Blog de Aitor Guerrero Barrero*).
 
**5. Idioma, zona horaria y enlaces:**
 
```
wp language core install es_ES --activate
wp option update timezone_string Europe/Madrid
wp rewrite structure '/%postname%/'
```

Los enlaces permanentes usan el nombre de la entrada:
 
![Enlaces permanentes con el nombre de la entrada](img/enlaces.png)

**6. Tema y plugins.** Se instala y activa el tema **Astra** y los plugins **Classic Editor** y **Duplicate Post**, que se leen de las variables `WP_THEME` y `WP_PLUGINS`.

**7. Usuarios.** Además del administrador (aitor_admin), se crean tres usuarios con los roles de editor, autor y colaborador:
 
![Lista de usuarios](img/user_list.png)  
 
![Lista de plugins](img/plugin_list.png)  
 
**8. Contenido.** Se crean desde el script una página y dos entradas.
 
**9. Propietario y permisos.** Todo pertenece a `www-data`, las carpetas tienen permisos 755, los ficheros 644 y `wp-config.php` 640:
 
```
chown -R www-data:www-data $RUTA
find $RUTA -type d -exec chmod 755 {} +
find $RUTA -type f -exec chmod 644 {} +
chmod 640 $RUTA/wp-config.php
```
 
![Propietario y permisos de WordPress](img/permisos_wp.png)  
![Página de inicio de WordPress](img/inicio.png)  

El usuario **colaborador** no puede publicar: al escribir una entrada solo dispone del botón **Enviar a revisión**.

![Usuario colaborador sin botón de publicar](img/colaborador.png)  

---

## 6. HTTPS en Nginx (`provision/https.sh`)
 
**1. Certificado autofirmado con SAN.** Se genera en el propio script, válido durante un año para `localhost`:
 
```
openssl req -x509 -nodes -newkey rsa:2048 -days 365 \
  -keyout /etc/ssl/private/wordpress.key -out /etc/ssl/certs/wordpress.crt \
  -subj "/CN=localhost" -addext "subjectAltName=DNS:localhost"
```
 
![Certificado visto desde el navegador](img/certificado.png)  

Comprobación del nombre alternativo (SAN) del certificado:
 
![Nombre alternativo (SAN) del certificado](img/san.png)  
 
**2. Redirección de HTTP a HTTPS.** El primer bloque `server` escucha en el puerto 80 y redirige siempre a HTTPS. Hay que indicar el puerto **8443**, porque el navegador del anfitrión no accede por el 443 de la máquina:
 
```
server {
    listen 80 default_server;
    server_name localhost;
    return 301 https://localhost:8443$request_uri;
}
```

![Redirección de HTTP a HTTPS](img/redireccion.png)  
 
**3. HTTPS con HTTP/2.** El segundo bloque escucha en el 443 con `ssl http2`, usa el certificado generado y envía los ficheros `.php` a PHP-FPM mediante su socket:
 
```
server {
    listen 443 ssl http2 default_server;
    server_name localhost;
    ssl_certificate     /etc/ssl/certs/wordpress.crt;
    ssl_certificate_key /etc/ssl/private/wordpress.key;
    ...
}
```

![Comprobación de HTTP/2](img/http2.png)  

**4. WordPress configurado para HTTPS.** Para evitar contenido mixto, se actualizan las opciones `home` y `siteurl` con la URL HTTPS y se fuerza HTTPS en el panel de administración:
 
```
wp option update home $URL
wp option update siteurl $URL
wp config set FORCE_SSL_ADMIN true --raw
```
 
---

## 7. Seguridad y auditoría con WPScan
 
### 7.1. Cómo se ejecuta WPScan
 
WPScan se ejecuta desde el anfitrión con el script `audit/wpscan.sh`. Recibe como parámetro la etiqueta del informe (`antes` o `despues`) y lo guarda en `audit/wpscan-<antes o despues>.txt`:
 
```
bash audit/wpscan.sh antes     # antes del refuerzo
bash audit/wpscan.sh despues   # después del refuerzo
```
 
Enumera plugins vulnerables, temas vulnerables y usuarios (`--enumerate vp,vt,u`), y desactiva la comprobación del certificado porque es autofirmado. El token de la API se lee del `.env`.
 
### 7.2. Auditoría previa al refuerzo
 
Informe completo: [`audit/wpscan-antes.txt`](audit/wpscan-antes.txt).  
 
![Resultado de WPScan antes del refuerzo](img/antes.png)  

### 7.3. Refuerzo (`provision/hardening.sh`)
 
Se lanza con `vagrant provision --provision-with hardening` y aplica estas medidas:
 
| Medida | Cómo se aplica |
|---|---|
| Prohibir la edición de temas y plugins desde el panel | `wp config set DISALLOW_FILE_EDIT true --raw` |
| Ocultar la versión de Nginx | `server_tokens off;` en `/etc/nginx/nginx.conf` |
| Ocultar la versión de WordPress | Must-use plugin `ocultar-version.php` que elimina la etiqueta `generator` de la cabecera y de los feeds |
| Eliminar ficheros informativos | `rm -f readme.html license.txt licencia.txt wp-config-sample.php` |
| Limitar los intentos de inicio de sesión | Plugin Limit Login Attempts Reloaded |
| Bloquear `xmlrpc.php` | `location = /xmlrpc.php { deny all; }` en Nginx |
| Devolver 404 en los ficheros informativos | Regla de Nginx en `/etc/nginx/snippets/refuerzo.conf` |
| Restablecer propietario y permisos | `chown`, `chmod` 755/644 y 640 para `wp-config.php` |
 
![Ejecución del refuerzo](img/hardening.png)
 
Tras el refuerzo, `readme.html` devuelve un error 404 y el menú Apariencia ya no muestra el editor de ficheros:
 
![readme.html devuelve 404](img/404.png)
 
![Panel de administración sin editor de ficheros](img/panel.png)  

Además, la cabecera `Server` ya no muestra la versión de Nginx, `xmlrpc.php` está bloqueado y la versión de WordPress no aparece en el código de la página:
 
![Cabeceras, xmlrpc.php y etiqueta generator tras el refuerzo](img/cabeceras.png)

El plugin de límite de intentos de inicio de sesión ya aparece instalado y activo:
 
![Lista de plugins después del refuerzo](img/plugins_despues.png)  

### 7.4. Auditoría posterior al refuerzo
 
Informe completo: [`audit/wpscan-despues.txt`](audit/wpscan-despues.txt).
 
![Resultado de WPScan después del refuerzo](img/despues.png)  

### 7.5. Informe de auditoría

| Hallazgo | Riesgo | Medida aplicada | Resultado después |
|---|---|---|---|
| Versión de Nginx expuesta en la cabecera `Server` (`nginx/1.22.1`) | Bajo | `server_tokens off;` | La cabecera `Server` solo muestra `nginx` |
| Versión de WordPress (7.2) expuesta en la etiqueta `generator` y en los feeds | Medio | Must-use plugin que elimina la etiqueta `generator` | WPScan indica que no puede detectar la versión de WordPress |
| `readme.html` accesible | Bajo | Fichero eliminado y regla de Nginx que devuelve 404 | `readme.html` devuelve 404 y WPScan ya no lo detecta |
| XML-RPC activado (`xmlrpc.php`) | Medio | `deny all` en Nginx | WPScan ya no detecta `xmlrpc.php` |
| Ataques de fuerza bruta contra el inicio de sesión | Alto | Plugin Limit Login Attempts Reloaded | Los intentos fallidos quedan limitados y bloqueados temporalmente |
| Edición de temas y plugins desde el panel | Alto | `DISALLOW_FILE_EDIT` | El editor de ficheros ya no aparece en el panel |
| Usuario `aitor_admin` enumerable mediante `wp-json/wp/v2/users` | Medio | No se bloquea el endpoint se mitiga con el límite de intentos | El usuario sigue siendo visible; el riesgo se reduce al limitar los intentos |
| `robots.txt` virtual de WordPress y WP-Cron accesible | Informativo | Ninguna: es el comportamiento de WordPress | Sin cambios |

## 8. Problemas encontrados y soluciones
 
| Problema | Solución |
|---|---|
| La redirección de HTTP a HTTPS enviaba al puerto 443, al que el navegador del anfitrión no llega | Escribir el puerto 8443 en el `return 301` de Nginx |
| Si WP-CLI se ejecuta como `root`, los ficheros de WordPress quedan con un propietario incorrecto | Ejecutar WP-CLI mediante una función que usa `sudo -u www-data` |
| Ejecutar el refuerzo con `vagrant up` impedía auditar el sitio sin reforzar | Aprovisionador `hardening` con `run: "never"`, que se lanza a mano después del primer WPScan |
| WPScan se lanza desde el anfitrión (Windows, mediante WSL), donde `localhost` no apunta a la máquina de Vagrant | `audit/wpscan.sh` calcula la IP del anfitrión y busca `https://<IP>:8443` |
| Tras el refuerzo, WPScan abortaba con "does not seem to be running WordPress" porque ya no encontraba las pistas que usa para detectar WordPress | Añadir la opción `--force` en `audit/wpscan.sh` para que escanee igualmente |

## 9. Bibliografía y uso de IA
 
### Bibliografía
 
- Material de clase del módulo.
- WPScan: https://wpscan.com/
- Claude: Apoyo para los scripts y errores durante la práctica.
