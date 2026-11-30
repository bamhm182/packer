#!/bin/bash

# The 20.04 installer pins cloud-init to its own embedded config (datasource "None"),
# which hides the NoCloud disk attached to a VM cloned from this image.
rm -f /etc/cloud/cloud.cfg.d/99-installer.cfg
