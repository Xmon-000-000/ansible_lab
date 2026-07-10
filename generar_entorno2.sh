#!/bin/bash
set -euo pipefail

# ==========================================================
# Entorno Docker para Ansible con IPs fijas + SSH + clave
# ==========================================================

declare -A HOSTS=(
  [debian1]=172.18.0.2
  [debian2]=172.18.0.3
  [rocky1]=172.18.0.5
  [rocky2]=172.18.0.6
  [ubuntu1]=172.18.0.8
  [mysql1]=172.18.0.10
  [tomcat1]=172.18.0.12
  [tomcat2]=172.18.0.13
)

KEY_PATH="/home/fjmoreno/.ssh/id_ed25519.pub"

echo "🔑 Verificando clave SSH del usuario fjmoreno..."

if [ ! -f "$KEY_PATH" ]; then
  echo "❌ ERROR: No existe $KEY_PATH"
  echo "Ejecuta como usuario fjmoreno:"
  echo "ssh-keygen -t ed25519"
  exit 1
fi

PUBKEY="$(sudo cat "$KEY_PATH")"

if [ -z "$PUBKEY" ]; then
  echo "❌ ERROR: La clave pública está vacía"
  exit 1
fi

echo "🧹 Limpiando entorno anterior..."

docker rm -f \
  debian1 debian2 \
  rocky1 rocky2 \
  ubuntu1 \
  mysql1 mysql2 \
  tomcat1 tomcat2 \
  2>/dev/null || true

docker network rm fjmoreno 2>/dev/null || true

echo "🌐 Creando red Docker fjmoreno..."

docker network create \
  --subnet=172.18.0.0/16 \
  fjmoreno >/dev/null

echo "🐳 Creando contenedores con IP fija..."

for host in "${!HOSTS[@]}"; do
  ip="${HOSTS[$host]}"

  case "$host" in
    rocky*)
      image="rockylinux:9"
      ;;
    ubuntu*)
      image="ubuntu:22.04"
      ;;
    *)
      image="debian:11"
      ;;
  esac

  echo "👉 Creando $host con IP $ip usando imagen $image"

  run_args=(
    --name "$host"
    --hostname "$host"
    --network fjmoreno
    --ip "$ip"
    --dns 1.1.1.1
    --dns 8.8.8.8
  )

  if [ "$host" = "debian1" ]; then
    run_args+=( -p 8080:80 )
  fi

  docker run -dit "${run_args[@]}" \
    "$image" \
    bash -lc "sleep infinity" >/dev/null
done

echo ""
echo "⚙️ Configurando SSH, usuario ansible y claves..."

for host in "${!HOSTS[@]}"; do
  echo "--------------------------------------"
  echo "👉 Configurando $host"
  echo "--------------------------------------"

  docker exec -i -e PUBKEY="$PUBKEY" "$host" bash <<'EOF'
set -euo pipefail

echo "[1] Detectando distribución..."

if command -v apt-get >/dev/null 2>&1; then
    DISTRO="debian"
elif command -v dnf >/dev/null 2>&1; then
    DISTRO="rocky"
else
    echo "❌ ERROR: No encuentro apt-get ni dnf"
    exit 1
fi

echo "[2] Instalando paquetes necesarios..."

if [ "$DISTRO" = "debian" ]; then
    apt-get update -qq
    DEBIAN_FRONTEND=noninteractive apt-get install -y \
      openssh-server \
      sudo \
      procps \
      iproute2 \
      passwd \
      >/dev/null
else
    dnf install -y \
      openssh-server \
      sudo \
      procps-ng \
      iproute \
      passwd \
      >/dev/null
fi

echo "[3] Verificando comandos críticos..."

command -v /usr/sbin/sshd >/dev/null 2>&1 || {
    echo "❌ ERROR: /usr/sbin/sshd no existe"
    exit 1
}

command -v ps >/dev/null 2>&1 || {
    echo "❌ ERROR: ps no existe"
    exit 1
}

command -v ssh-keygen >/dev/null 2>&1 || {
    echo "❌ ERROR: ssh-keygen no existe"
    exit 1
}

echo "[4] Creando usuario ansible..."

if ! id ansible >/dev/null 2>&1; then
    useradd -m -s /bin/bash ansible
fi

echo "ansible:ansible" | chpasswd

echo "[5] Configurando sudo sin password..."

if ! grep -q "^ansible ALL=(ALL) NOPASSWD:ALL" /etc/sudoers; then
    echo "ansible ALL=(ALL) NOPASSWD:ALL" >> /etc/sudoers
fi

echo "[6] Preparando directorios SSH..."

mkdir -p /run/sshd
mkdir -p /var/run/sshd
chmod 755 /run/sshd /var/run/sshd

echo "[7] Generando host keys SSH..."

ssh-keygen -A

echo "[8] Instalando clave pública del usuario ansible..."

mkdir -p /home/ansible/.ssh
printf '%s\n' "$PUBKEY" > /home/ansible/.ssh/authorized_keys

chmod 700 /home/ansible/.ssh
chmod 600 /home/ansible/.ssh/authorized_keys
chown -R ansible:ansible /home/ansible/.ssh

echo "[9] Ajustando configuración sshd..."

if [ -f /etc/ssh/sshd_config ]; then
    sed -i 's/^#PasswordAuthentication yes/PasswordAuthentication yes/' /etc/ssh/sshd_config || true
    sed -i 's/^PasswordAuthentication no/PasswordAuthentication yes/' /etc/ssh/sshd_config || true
    sed -i 's/^#PubkeyAuthentication yes/PubkeyAuthentication yes/' /etc/ssh/sshd_config || true
fi

echo "[10] Arrancando sshd..."

# Evitar error si ya estuviera arrancado
pkill sshd >/dev/null 2>&1 || true

/usr/sbin/sshd

sleep 1

echo "[11] Verificando sshd..."

if ps aux | grep '[s]shd' >/dev/null 2>&1; then
    echo "✅ sshd está funcionando"
else
    echo "❌ ERROR: sshd no está corriendo"
    exit 1
fi

EOF

  echo "✅ $host configurado correctamente"
done

echo ""
echo "✅✅✅ ENTORNO COMPLETO LISTO ✅✅✅"
echo ""
echo "Pruebas recomendadas:"
echo "ssh ansible@debian1"
echo "ssh ansible@rocky1"
echo "ssh ansible@ubuntu1"
echo "ssh ansible@tomcat1"
