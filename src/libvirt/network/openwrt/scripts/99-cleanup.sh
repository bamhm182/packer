#!/bin/sh
set -eu

###########################################################################
# SSH host keys and the web UI's certificate (both regenerated on start)  #
###########################################################################
rm -f /etc/dropbear/dropbear_*_host_key
rm -f /etc/uhttpd.crt /etc/uhttpd.key

################
# Clean up apk #
################
rm -rf /var/cache/apk/* /tmp/apk-*

#############################
# Clean up temp directories #
#############################
rm -rf /tmp/* 2>/dev/null || true

############################
# Logs and history         #
############################
# logd keeps its log in memory; only shell history is on disk
rm -f /root/.ash_history

sync
