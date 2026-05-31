#!/usr/bin/env bash
# bootstrap.sh — one-time setup for a dev machine.
#
#   1. Download python-build-standalone 3.11 (arm64) into Resources/python/.
#   2. pip install Sat's sidecar deps (mlx, librosa, …) into that interpreter.
#   3. Download MOSS-Audio-4B-Thinking-MLX-4bit weights into Resources/models/.
#
# Idempotent: re-running skips any step whose output already exists.

set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PYTHON_DIR="${PROJECT_DIR}/Resources/python"
MODEL_DIR="${PROJECT_DIR}/Resources/models/MOSS-Audio-4B-Thinking-MLX-4bit"
SIDECAR_REQS="${PROJECT_DIR}/Resources/sidecar/requirements.lock"

PYTHON_VERSION="3.11.9"
PYTHON_BUILD_DATE="20240814"
ARCH="$(uname -m)"
case "${ARCH}" in
    arm64|aarch64) PBS_ARCH="aarch64" ;;
    x86_64)        PBS_ARCH="x86_64" ;;
    *) echo "unsupported architecture: ${ARCH}" >&2; exit 1 ;;
esac

PBS_URL="https://github.com/indygreg/python-build-standalone/releases/download/${PYTHON_BUILD_DATE}/cpython-${PYTHON_VERSION}+${PYTHON_BUILD_DATE}-${PBS_ARCH}-apple-darwin-install_only.tar.gz"

log() { printf '\033[1;36m[bootstrap]\033[0m %s\n' "$*"; }

# 1. embedded Python --------------------------------------------------------
if [[ -x "${PYTHON_DIR}/bin/python3" ]]; then
    log "embedded Python already present at ${PYTHON_DIR}"
else
    log "downloading python-build-standalone ${PYTHON_VERSION} (${PBS_ARCH})"
    mkdir -p "${PYTHON_DIR}"
    tmp="$(mktemp -d)"
    curl -fL --progress-bar -o "${tmp}/python.tar.gz" "${PBS_URL}"
    tar -xzf "${tmp}/python.tar.gz" -C "${tmp}"
    # python-build-standalone unpacks into a directory called "python"
    mv "${tmp}/python/"* "${PYTHON_DIR}/"
    rm -rf "${tmp}"
    log "embedded Python ready"
fi

PY="${PYTHON_DIR}/bin/python3"

# 2. pip dependencies -------------------------------------------------------
log "installing sidecar dependencies"
"${PY}" -m pip install --upgrade pip wheel setuptools >/dev/null
"${PY}" -m pip install --requirement "${SIDECAR_REQS}"

# 3. MOSS weights -----------------------------------------------------------
if [[ -f "${MODEL_DIR}/config.json" ]]; then
    log "MOSS weights already present at ${MODEL_DIR}"
else
    log "downloading MOSS-Audio-4B-Thinking-MLX-4bit weights (~3 GB)"
    mkdir -p "${MODEL_DIR}"
    "${PY}" -m huggingface_hub download \
        --repo-id RumiLabs/MOSS-Audio-4B-Thinking-MLX-4bit \
        --local-dir "${MODEL_DIR}" \
        --local-dir-use-symlinks False
fi

log "done. Next: swift build -c release"
