#!/usr/bin/env bash
set -eu

# Prints the image metadata.
# services:     {"<Pretty Name>": {"proto": "ssh|rdp|vnc|http|https|tcp|udp", "port": <number>}, ...}
# capabilities: ["needs-host-cpu", "no-coder-agent", ...]
# icon:         "/icon/ubuntu.svg" (a coder/coder site/static path or a URL), or "" for none
# STANDARD_USER:  only for images that ship an unprivileged account; unset (or "none") leaves
#                 standard_user out
# The default passwords baked into the image are recorded when the template
# passes them (PRIVILEGED_PASSWORD / STANDARD_PASSWORD), so whoever uses the
# image can log in before changing them; an unset or empty value leaves the
# key out.
#
# METADATA_ONLY=1 prints the metadata from the template's environment and stops
# before anything touches a build; disk_size is then empty (only a build knows
# it).
metadata() {
  jq -n \
    --arg template_name "${TEMPLATE_NAME}" \
    --arg hostname "${HOSTNAME}" \
    --arg disk_size "${DISK_SIZE:-}" \
    --arg firmware "${FIRMWARE:-bios}" \
    --arg pretty_name "${PRETTY_NAME}" \
    --arg icon "${ICON:-}" \
    --arg build_time "${BUILD_TIME}" \
    --arg standard_user "${STANDARD_USER:-}" \
    --arg privileged_user "${PRIVILEGED_USER}" \
    --arg standard_password "${STANDARD_PASSWORD:-}" \
    --arg privileged_password "${PRIVILEGED_PASSWORD:-}" \
    --argjson services "${SERVICES:-{\}}" \
    --argjson capabilities "${CAPABILITIES:-[]}" '
    ["ssh", "rdp", "vnc", "http", "https", "tcp", "udp"] as $protos
    | ($services | to_entries | map(select((.value.proto | IN($protos[]) | not) or (.value.port | type != "number")) | .key)) as $bad
    | if ($bad | length) > 0 then error("invalid proto or port for service(s): \($bad | join(", "))") else . end
    | {
      template_name:   $template_name,
      hostname:        $hostname,
      disk_size:       $disk_size,
      firmware:        $firmware,
      pretty_name:     $pretty_name,
      icon:            $icon,
      build_time:      $build_time,
      privileged_user: $privileged_user,
      services:        $services,
      capabilities:    $capabilities
    }
    + (if $standard_user != "" and $standard_user != "none" then { standard_user: $standard_user } else {} end)
    + (if $standard_password != "" then { standard_password: $standard_password } else {} end)
    + (if $privileged_password != "" then { privileged_password: $privileged_password } else {} end)
    '
}

if [ -n "${METADATA_ONLY:-}" ]; then
  metadata
  exit 0
fi

set -x

IMAGE_NAME="${TEMPLATE_NAME}_${HOSTNAME}"
FULL_BUILD_DIR="${BUILD_DIR}/${IMAGE_NAME}_${BUILD_TIME}"

DISK_SIZE="$(qemu-img info --output=json ${FULL_BUILD_DIR}/${IMAGE_NAME}.qcow2 | jq -r '."virtual-size" | tonumber / 1073741824 | ceil')"

# Tracing is off so the passwords stay out of the build log
set +x
metadata > "${BASELINES_DIR}/${IMAGE_NAME}.metadata"
set -x

mv "${FULL_BUILD_DIR:-/tmp/failsafedir}/${IMAGE_NAME}.qcow2" "${BASELINES_DIR:-/tmp/failsafedir}/"
[ -d "${FULL_BUILD_DIR:-/tmp/failsafedir}" ] && rm -rf "${FULL_BUILD_DIR:-/tmp/failsafedir}"
