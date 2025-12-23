#!/usr/bin/env bash

###=============== USER CONFIG ===============
CTID="106"
HOSTNAME="centos-stream-10-base"
BRIDGE="vmbr0"

IP_CIDR="192.168.3.150/24"
GATEWAY="192.168.3.1"
DNS="192.168.3.1"

STORAGE="local-lvm"
DISK_SIZE="12G"
MEMORY_MB="2048"
SWAP_MB="512"

INSTALLROOT="/tmp/cs10"
TEMPLATE_NAME="centos-stream-10-base.tar.zst"
TEMPLATE_PATH="/var/lib/vz/template/cache/${TEMPLATE_NAME}"
###============================================

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || { echo "Missing command: $1"; exit 1; }
}

echo "==> Checking required host commands..."
require_cmd dnf || echo "NOTE: Install 'dnf' package"
require_cmd tar
require_cmd zstd || echo "NOTE: Install 'zstd' package"
require_cmd pct

echo "==> Preparing install at ${INSTALLROOT}..."
rm -rf "${INSTALLROOT}"
mkdir -p "${INSTALLROOT}/etc/yum.repos.d"

echo "==> Writing CentOS Stream 10 repo file inside root install..."
cat > "${INSTALLROOT}/etc/yum.repos.d/centos-stream-10.repo" <<'EOF'
[baseos]
name=CentOS Stream 10 - BaseOS
baseurl=https://mirror.stream.centos.org/10-stream/BaseOS/$basearch/os/
enabled=1
gpgcheck=0

[appstream]
name=CentOS Stream 10 - AppStream
baseurl=https://mirror.stream.centos.org/10-stream/AppStream/$basearch/os/
enabled=1
gpgcheck=0
EOF

echo "==> Installing base packages into installroot (CentOS Stream 10)..."

dnf -y --installroot="${INSTALLROOT}" --releasever=10 \
  --setopt=install_weak_deps=False --nodocs --nogpgcheck \
  install \
  systemd systemd-udev \
  dnf dnf-plugins-core \
  ca-certificates \
  passwd shadow-utils sudo \
  openssh-server openssh-clients \
  NetworkManager \
  iproute iputils net-tools \
  procps-ng psmisc util-linux \
  nano vim-minimal less which \
  tar gzip xz unzip \
  rsync curl wget git \
  screen \
  cronie \
  tzdata

echo "==> Disabling systemd-firstboot inside template"
rm -f "${INSTALLROOT}/usr/lib/systemd/system/sysinit.target.wants/systemd-firstboot.service" || true

# OPTIONAL FOR SCREEN PROGRAM
#echo "==> Adding screen tmpfiles rule so /run/screen exists on boot..."
#mkdir -p "${INSTALLROOT}/etc/tmpfiles.d"
#cat > "${INSTALLROOT}/etc/tmpfiles.d/screen.conf" <<'EOF'
#d /run/screen 0777 root root -
#EOF

echo "==> OPTIONAL: Enable EPEL (for htop/fastfetch etc.)"
EPEL_RPM_URL="https://dl.fedoraproject.org/pub/epel/epel-release-latest-10.noarch.rpm"
dnf -y --installroot="${INSTALLROOT}" --releasever=10 --nogpgcheck install "${EPEL_RPM_URL}" || true

echo "==> OPTIONAL: Install htop + fastfetch from EPEL (if available)..."
dnf -y --installroot="${INSTALLROOT}" --releasever=10 --nogpgcheck install htop fastfetch || true

echo "==> Packaging template to ${TEMPLATE_PATH}..."
mkdir -p "$(dirname "${TEMPLATE_PATH}")"

tar --numeric-owner --xattrs \
  --exclude='./proc' --exclude='./sys' --exclude='./dev' --exclude='./run' \
  -I zstd -cf "${TEMPLATE_PATH}" -C "${INSTALLROOT}" .

echo "==> Template created: ${TEMPLATE_PATH}"
echo

echo "==> Creating container CT ${CTID} from template..."
if pct status "${CTID}" >/dev/null 2>&1; then
  echo "ERROR: CT ${CTID} already exists. Choose a different CTID."
  exit 1
fi

pct create "${CTID}" "local:vztmpl/${TEMPLATE_NAME}" \
  --hostname "${HOSTNAME}" \
  --ostype centos \
  --unprivileged 1 \
  --features nesting=1 \
  --rootfs "${STORAGE}:${DISK_SIZE}" \
  --memory "${MEMORY_MB}" --swap "${SWAP_MB}" \
  --net0 "name=eth0,bridge=${BRIDGE},ip=${IP_CIDR},gw=${GATEWAY}" \
  --onboot 1

echo "==> Starting CT ${CTID}..."
pct start "${CTID}"

echo "==> Bootstrapping networking inside CT using NetworkManager (nmcli inside CT)..."

pct exec "${CTID}" -- bash -lc "set -e
systemctl enable --now NetworkManager || true

# Create/replace a static connection for eth0
nmcli con delete 'eth0-static' >/dev/null 2>&1 || true
nmcli con add type ethernet ifname eth0 con-name 'eth0-static' ipv4.method manual ipv4.addresses '${IP_CIDR}' ipv4.gateway '${GATEWAY}' ipv4.dns '${DNS}' autoconnect yes
nmcli con up 'eth0-static' || true

# Enable extra services
systemctl enable --now sshd || true
systemctl enable --now crond || true

# Optional
# Ensure screen runtime dir exists now (boot also handled by tmpfiles rule)
#systemd-tmpfiles --create /etc/tmpfiles.d/screen.conf || true


echo
echo "==> Done."
echo "CT ${CTID} is reachable at: ${IP_CIDR%/*}"
echo "Run: ssh root@${IP_CIDR%/*}"
