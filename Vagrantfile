# Lee el fichero .env (o .env.example si todavía no existe) y guarda las variables en un hash
env = {}
env_file = File.exist?(File.join(__dir__, ".env")) ? ".env" : ".env.example"
File.readlines(File.join(__dir__, env_file)).each do |linea|
  linea = linea.strip
  next if linea.empty? || linea.start_with?("#")
  clave, valor = linea.split("=", 2)
  env[clave] = valor
end

Vagrant.configure("2") do |config|
  config.vm.box = "debian/bookworm64"
  config.vm.define env["VM_NAME"]
  config.vm.hostname = env["VM_NAME"]

  # No usamos la carpeta compartida: los scripts se envían con los provisioners
  config.vm.synced_folder ".", "/vagrant", disabled: true

  # Puertos: el 8080 del anfitrión al 80 y el 8443 al 443 de la máquina
  config.vm.network "forwarded_port", guest: 80, host: env["HOST_HTTP_PORT"].to_i
  config.vm.network "forwarded_port", guest: 443, host: env["HOST_HTTPS_PORT"].to_i

  config.vm.provider "virtualbox" do |vb|
    vb.name = env["VM_NAME"]
    vb.memory = 2048
  end

  # Cada script recibe las variables del .env
  config.vm.provision "lemp", type: "shell", path: "provision/lemp.sh", env: env
  config.vm.provision "wordpress", type: "shell", path: "provision/wordpress.sh", env: env
  config.vm.provision "https", type: "shell", path: "provision/https.sh", env: env

  # El refuerzo no se ejecuta con "vagrant up": se lanza después del primer WPScan
  config.vm.provision "hardening", type: "shell", path: "provision/hardening.sh", env: env, run: "never"
end
