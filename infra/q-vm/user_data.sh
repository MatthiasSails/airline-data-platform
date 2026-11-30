#!/bin/sh
# Lightsail user_data, run once as root on first boot. POSIX sh only: Lightsail runs it
# with dash and ignores the shebang. No secrets: user_data is readable through the
# instance metadata service. Installs Docker; the Portainer agent is started over SSH.
set -eu

# 1 GiB swap: the 1 GB bundle runs at about 800 MiB, and the image has no swap.
fallocate -l 1G /swapfile
chmod 600 /swapfile
mkswap /swapfile
swapon /swapfile
echo '/swapfile none swap sw 0 0' >> /etc/fstab

# Docker's official convenience installer (adds apt repo, installs engine + compose plugin)
curl -fsSL https://get.docker.com | sh

# Let the default user run docker without sudo
usermod -aG docker ubuntu

systemctl enable --now docker
