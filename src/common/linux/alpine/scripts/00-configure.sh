#!/bin/sh
set -eu

#########################################
# Bring the installed system up to date #
#########################################
apk update
apk upgrade
