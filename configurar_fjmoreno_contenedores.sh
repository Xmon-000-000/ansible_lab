#!/bin/bash
set -euo pipefail

HOSTS="debian1 debian2 rocky1 rocky2 ubuntu1 mysql1 tomcat1 tomcat2"
USER_NAME="fjmoreno"
KEY_PATH="/home/fjmoreno/.ssh/id_ed25519.pub"

echo "🔑 Verificando clave pública de $USER_NAME..."

if [ ! -f "$KEY_PATH" ]; then
  echo "❌ No existe $KEY_PATH"
  echo "Ejecuta:"
  echo "ssh-keygen -t ed25519"
  exit 1
fi

PUBKEY="$(cat "$KEY_PATH")"

if [ -z "$PUBKEY" ]; then
  echo "❌ La clave pública está vacía"
  exit 1
fi

echo "⚙️ Configurando usuario $USER_NAME en contenedores..."

for host in $HOSTS; do
  echo "--------------------------------------"
  echo "👉 Configurando $host"
  echo "--------------------------------------"

  docker exec -i -e PUBKEY="$PUBKEY" -e USER_NAME="$USER_NAME" "$host" bash <<'EOF'
set -euo pipefail

echo "[1] Verificando herramientas base..."

if command -v apt-get >/dev/null 2>&1; then
    apt-get update -qq
    DEBIAN_FRONTEND=noninteractive apt-get install -y sudo openssh-server python3 python3-apt procps iproute2 passwd >/dev/null
elif command -v dnf >/dev/null 2>&1; then
    dnf install -y sudo openssh-server python3 procps-ng iproute passwd >/dev/null
else
    echo "❌ No encuentro apt-get ni dnf"
    exit 1
fi

echo "[2] Creando usuario $USER_NAME..."

if ! id "$USER_NAME" >/dev/null 2>&1; then
    useradd -m -s /bin/bash "$USER_NAME"
fi

echo "$USER_NAME:$USER_NAME" | chpasswd

echo "[3] Configurando sudo sin password..."

if ! grep -q "^$USER_NAME ALL=(ALL) NOPASSWD:ALL" /etc/sudoers; then
    echo "$USER_NAME ALL=(ALL) NOPASSWD:ALL" >> /etc/sudoers
fi

echo "[4] Configurando SSH..."

mkdir -p /run/sshd /var/run/sshd
chmod 755 /run/sshd /var/run/sshd
ssh-keygen -A

mkdir -p "/home/$USER_NAME/.ssh"
printf '%s\n' "$PUBKEY" > "/home/$USER_NAME/.ssh/authorized_keys"

chmod 700 "/home/$USER_NAME/.ssh"
chmod 600 "/home/$USER_NAME/.ssh/authorized_keys"
chown -R "$USER_NAME:$USER_NAME" "/home/$USER_NAME/.ssh"

if [ -f /etc/ssh/sshd_config ]; then
    sed -i 's/^#PasswordAuthentication yes/PasswordAuthentication yes/' /etc/ssh/sshd_config || true
    sed -i 's/^PasswordAuthentication no/PasswordAuthentication yes/' /etc/ssh/sshd_config || true
    sed -i 's/^#PubkeyAuthentication yes/PubkeyAuthentication yes/' /etc/ssh/sshd_config || true
fi

echo "[5] Reiniciando sshd..."

pkill sshd >/dev/null 2>&1 || true
/usr/sbin/sshd

sleep 1

if ps aux | grep '[s]shd' >/dev/null 2>&1; then
    echo "✅ sshd funcionando"
else
    echo "❌ sshd no está funcionando"
    exit 1
fi

echo "✅ Usuario $USER_NAME configurado correctamente"
EOF

done

echo ""
echo "✅✅✅ Usuario fjmoreno preparado en todos los contenedores ✅✅✅"
