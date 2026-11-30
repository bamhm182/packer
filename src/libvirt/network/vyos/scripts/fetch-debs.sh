#!/bin/sh
set -eu

# Runs on the build host. Finds each package in DEBS ("<file> <sha256> <url>",
# one per line) in SEARCH_DIRS (first match wins), else downloads it to
# DOWNLOAD_DIR, checks its sum and copies it to STAGE_DIR for upload.

: "${DEBS:?}" "${SEARCH_DIRS:?}" "${DOWNLOAD_DIR:?}" "${STAGE_DIR:?}"

mkdir -p "$STAGE_DIR"
printf '%s\n' "$DEBS" | while read -r file sum url; do
  [ -n "$file" ] || continue
  deb=""
  for dir in $SEARCH_DIRS; do
    if [ -f "$dir/$file" ]; then
      deb="$dir/$file"
      break
    fi
  done
  if [ -z "$deb" ]; then
    mkdir -p "$DOWNLOAD_DIR"
    curl -fL --retry 3 -o "$DOWNLOAD_DIR/$file.part" "$url"
    mv "$DOWNLOAD_DIR/$file.part" "$DOWNLOAD_DIR/$file"
    deb="$DOWNLOAD_DIR/$file"
  fi
  echo "$sum  $deb" | sha256sum -c -
  cp "$deb" "$STAGE_DIR/$file"
done
