# CentOS Stream 10 Container Template for Proxmox

Log in to proxmox host and as root perform the following:

Create temp directories
````
mkdir -p /tmp/cs10
mkdir -p /tmp/cs10/etc/yum.repos.d
````

Add repos
````
nano /tmp/cs10/etc/yum.repos.d/centos-stream-10.repo
````

````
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
````

Install minimal and some accessory packages for a decent server base
````
dnf -y \
  --installroot=/tmp/cs10 \
  --releasever=10 \
  --setopt=install_weak_deps=False \
  --nodocs \
  --nogpgcheck \
  install \
  systemd systemd-udev \
  dnf dnf-plugins-core \
  passwd shadow-utils sudo \
  ca-certificates \
  openssh-server openssh-clients \
  NetworkManager \
  iproute iputils net-tools \
  procps-ng util-linux psmisc \
  nano vim-minimal less which \
  tar gzip xz unzip \
  rsync curl wget git \
  screen \
  cronie \
  tzdata

````

Disable systemd firstboot

````
rm -f /tmp/cs10/usr/lib/systemd/system/sysinit.target.wants/systemd-firstboot.service
````

OPTJONAL - Enable EPEL repo

````
dnf -y \
  --installroot=/tmp/cs10 \
  --releasever=10 \
  --nogpgcheck \
  install https://dl.fedoraproject.org/pub/epel/epel-release-latest-10.noarch.rpm
````

Create/Finalize Template

````
tar --numeric-owner \
    --xattrs \
    --exclude='./proc' \
    --exclude='./sys' \
    --exclude='./dev' \
    --exclude='./run' \
    -I zstd \
    -cf /var/lib/vz/template/cache/centos-stream-10-base.tar.zst \
    -C /tmp/cs10 .

````

````
pct create 100 local:vztmpl/centos-stream-10-base.tar.zst \
  --hostname node-mcserver \
  --ostype centos \
  --unprivileged 1 \
  --features nesting=1 \
  --rootfs local-lvm:12G \
  --memory 4096 \
  --swap 512 \
  --net0 name=eth0,bridge=vmbr0,ip=192.168.10.140/24,gw=192.168.10.1 \
  --onboot 1
````

````
pct start IDHERE
pct enter IDHERE
````

Mandatory Network configuration after starting container

(If install failed for some reason)
````
dnf install -y NetworkManager
````

````
nmcli connection add type ethernet ifname eth0 con-name eth0-static \
  ipv4.method manual \
  ipv4.addresses 192.168.3.21/24 \
  ipv4.gateway 192.168.3.1 \
  ipv4.dns "192.168.3.1 1.1.1.1"
````

````
nmcli connection up eth0-static
````

````
systemctl enable --now NetworkManager
````

Enable extra services

````
systemctl enable --now sshd
systemctl enable --now crond
````

You should now be able to SSH into your container and you have a relatively barebones system with
some quality of life additions.
