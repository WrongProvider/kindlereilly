#!/bin/sh
# KindleReilly KUAL Sync Script
# Runs directly on Kindle when triggered from KUAL menu

DIR="/mnt/us/extensions/kindlereilly"
OUTPUT_DIR="/mnt/us/documents/Oreilly"

mkdir -p "$OUTPUT_DIR"

if [ -f "$DIR/kindlereilly-arm" ]; then
    echo "Running KindleReilly ARM binary..."
    "$DIR/kindlereilly-arm" --config "$DIR/config.json"
elif which python3 >/dev/null 2>&1; then
    echo "Running KindleReilly Python..."
    python3 "$DIR/main.py" --config "$DIR/config.json"
else
    echo "Python3 or ARM binary not found in $DIR"
fi
