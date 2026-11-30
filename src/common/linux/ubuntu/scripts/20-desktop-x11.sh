#!/bin/bash

# Update the box
export DEBIAN_FRONTEND=noninteractive

apt-get -y update
apt-get -y upgrade

# Install XRDP and X11 dependencies for remote desktop access
apt-get -y install xrdp xorgxrdp dbus-x11

# Configure networking

systemctl disable systemd-networkd.service

# Disable Wayland and force X11 (required for XRDP)
sed -i 's/#WaylandEnable=false/WaylandEnable=false/' /etc/gdm3/custom.conf

# Configure XRDP

adduser xrdp ssl-cert

# Create proper startwm.sh for GNOME on X11
cat > /etc/xrdp/startwm.sh << 'EOF'
#!/bin/sh
# XRDP session startup script

# Use the logged-in user's runtime dir and systemd session bus, not whatever xrdp-sesman inherited. Unsetting
# them instead makes gnome-session start a private dbus-launch bus, and snaps (Firefox) then fail to start with
# "... is not a snap cgroup" because snap cannot reach systemd --user to create their scope
export XDG_RUNTIME_DIR="/run/user/$(id -u)"
export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
# xrdp-sesman writes the X cookie to ~/.Xauthority without exporting XAUTHORITY; snaps run with HOME under
# ~/snap, so they only find the cookie when XAUTHORITY names it
export XAUTHORITY="${XAUTHORITY:-$HOME/.Xauthority}"

# Set environment for GNOME on X11
export GNOME_SHELL_SESSION_MODE=ubuntu
export XDG_CURRENT_DESKTOP=ubuntu:GNOME
export XDG_SESSION_TYPE=x11
export GDK_BACKEND=x11

# Fix for GNOME polkit authentication dialog
if [ -r /etc/profile ]; then
    . /etc/profile
fi

# Start GNOME session
exec gnome-session --session=ubuntu
EOF

chmod +x /etc/xrdp/startwm.sh

# Configure XRDP to use Xorg instead of Xvnc
sed -i 's/^port=3389/port=3389\nuse_vsock=false/' /etc/xrdp/xrdp.ini

# Enable and start XRDP
systemctl enable xrdp.service

# Configure gnome

apt-get purge -y gnome-initial-setup ibus ibus-*

gsettings set org.gnome.desktop.session idle-delay 0
gsettings set org.gnome.desktop.screensaver lock-enabled false
gsettings set org.gnome.desktop.lockdown disable-lock-screen true

mkdir -p /etc/dconf/profile
echo -e "user-db:user\nsystem-db:local" > /etc/dconf/profile/user

mkdir -p /etc/dconf/db/local.d
cat > /etc/dconf/db/local.d/00-screensaver << EOF
[org/gnome/desktop/session]
idle-delay=uint32 0

[org/gnome/desktop/screensaver]
lock-enabled=false

[org/gnome/desktop/lockdown]
disable-lock-screen=true
EOF

dconf update
