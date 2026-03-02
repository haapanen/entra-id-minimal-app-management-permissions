#!/bin/bash
set -e

# Usage: ./orchestrate <prefix>

if [[ $# -ne 1 ]]; then
    echo "Usage: ./orchestrate <prefix>"
    echo "Example: ./orchestrate minimal-sp"
    exit 1
fi

PREFIX="$1"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

echo ""
echo "=== create.sh ==="
./create.sh "$PREFIX"

echo ""
echo "=== login.sh ==="
./login.sh

echo ""
echo "=== query-apps.sh ==="
./query-apps.sh || true

echo ""
echo "=== recreate-app-credentials.sh ==="
./recreate-app-credentials.sh || true

echo ""
echo "=== grant-owner.sh ==="
./grant-owner.sh

echo ""
echo "=== grant-ci-password-rotation.sh ==="
./grant-ci-password-rotation.sh

echo ""
echo "=== remove .env to refresh token ==="
rm -f .env

echo ""
echo "=== create.sh (refresh token) ==="
./create.sh "$PREFIX"

echo ""
echo "=== login.sh (refresh token) ==="
./login.sh

echo ""
echo "=== query-apps.sh ==="
./query-apps.sh || true

echo ""
echo "=== recreate-app-credentials.sh ==="
./recreate-app-credentials.sh || true

echo ""
echo "Orchestration completed successfully."
echo "Orchestration completed successfully."