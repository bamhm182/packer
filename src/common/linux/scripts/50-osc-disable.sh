#!/bin/sh
set -eu

################################################################################
# Disable systemd OSC 3008 shell integration                                   #
# This script emits escape sequences before each prompt to report shell        #
# context (cwd, pid, exit status, etc.) to terminals that support OSC 3008.    #
# Terminals that don't (e.g. some web-based consoles) partially consume the escape prefix    #
# and leak the payload as raw text, cluttering the prompt.                     #
################################################################################
ln -sf /dev/null /etc/tmpfiles.d/20-systemd-osc-context.conf
rm -f /etc/profile.d/80-systemd-osc-context.sh

# Restore functionality:
#   rm -f /etc/tmpfiles.d/20-systemd-osc-context.conf && systemd-tmpfiles --create
