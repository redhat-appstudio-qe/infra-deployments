#!/bin/env bash

set -euo pipefail

# Retry the pinned action-setup-kustomize installer.
#
# A workflow `uses` step cannot loop, and that action is a composite action,
# so this runs its setup.sh from the same commit until it succeeds.
#
# Usage: setup-kustomize-with-retry.sh <version>
# Env:
#   KUSTOMIZE_SETUP_ATTEMPTS - max attempts (default 5)
#   KUSTOMIZE_SETUP_RETRY_DELAY - seconds between attempts (default 2)
#   OUTPUT=GITHUB - emit GitHub Actions warnings on retry

version="${1:?kustomize version required}"
max_attempts="${KUSTOMIZE_SETUP_ATTEMPTS:-5}"
retry_delay="${KUSTOMIZE_SETUP_RETRY_DELAY:-2}"
action_ref="bf96e027caf74ab03bb3f79bac2addb331b28f1d"

script="$(mktemp)"
cleanup() {
  rm -f "${script}"
}
trap cleanup EXIT

curl -fsSL \
  --retry 5 \
  --retry-delay 2 \
  --retry-all-errors \
  -o "${script}" \
  "https://raw.githubusercontent.com/multani/action-setup-kustomize/${action_ref}/setup.sh"

attempt=1
while true; do
  if bash "${script}" "${version}"; then
    exit 0
  fi

  if (( attempt >= max_attempts )); then
    printf 'Setup Kustomize failed after %s attempts\n' "${max_attempts}" >&2
    exit 1
  fi

  if [[ "${OUTPUT:-}" == "GITHUB" ]]; then
    printf '::warning::Setup Kustomize failed (attempt %s/%s), retrying in %ss\n' \
      "${attempt}" "${max_attempts}" "${retry_delay}" >&2
  else
    printf 'Setup Kustomize failed (attempt %s/%s), retrying in %ss\n' \
      "${attempt}" "${max_attempts}" "${retry_delay}" >&2
  fi

  sleep "${retry_delay}"
  attempt=$((attempt + 1))
done
