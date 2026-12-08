#!/usr/bin/env bash
# Run under an Infra-approved identity after the guard and the pilot's ordinary RBAC are live.
set -euo pipefail

readonly server=https://api.stone-stage-p01.hpmt.p1.openshiftapps.com:6443
readonly account=cert-manager:trust-manager-tracking-cleanup
readonly role=trust-manager-tracking-cleanup-window
readonly policy=p01-trust-manager-tracking-cleanup.konflux-ci.dev
context=$(oc config current-context)
if [[ $(oc --context="$context" config view --minify -o jsonpath='{.clusters[0].cluster.server}') != "$server" ]]; then
  echo 'Select the stone-stage-p01 context before opening the cleanup window.' >&2
  exit 1
fi

cluster() {
  oc --context="$context" --server="$server" --namespace=cert-manager --request-timeout=10s "$@"
}

# This webhook metadata patch needs only the pilot's ordinary patch permission. A denial
# from RBAC or a different policy does not demonstrate that this guard is enforcing.
if output=$(cluster --as="system:serviceaccount:$account" annotate validatingwebhookconfiguration/trust-manager \
  konflux-ci.dev/cleanup-probe=true --overwrite --dry-run=server 2>&1); then
  echo 'The admission probe was accepted. No access window was opened.' >&2
  exit 1
fi
if [[ $output != *"ValidatingAdmissionPolicy '$policy' with binding '$policy' denied request"* ||
      $output != *'Remove only the expected P01 Argo CD tracking annotation.'* ]]; then
  printf 'The expected policy denial was not observed: %s\n' "$output" >&2
  exit 1
fi

# Unique names let us revoke both bindings after a partial create or a lost response.
binding="tm-tracking-window-$(uuidgen | tr '[:upper:]' '[:lower:]')"
for resource in rolebindings clusterrolebindings; do
  if ! cluster auth can-i delete "$resource.rbac.authorization.k8s.io/$binding" --quiet; then
    echo "Cannot revoke $resource/$binding. No access window was opened." >&2
    exit 1
  fi
done

timer=
revoke() {
  local status=$? resource attempt
  trap - EXIT
  trap '' HUP INT TERM
  if [[ -n $timer ]]; then kill "$timer" 2>/dev/null || true; fi
  for resource in rolebinding clusterrolebinding; do
    for attempt in 1 2 3; do
      if cluster delete "$resource/$binding" --ignore-not-found; then continue 2; fi
      if [[ $attempt != 3 ]]; then sleep 2; fi
    done
    printf 'Revocation failed. Remove %s/%s on P01 before continuing.\n' "$resource" "$binding" >&2
    status=1
  done
  exit "$status"
}
trap revoke EXIT
trap 'exit 1' HUP TERM
trap 'exit 0' INT

printf 'Temporary RoleBinding (cert-manager) and ClusterRoleBinding name: %s\n' "$binding"
cluster create rolebinding "$binding" --role="$role" --serviceaccount="$account"
cluster create clusterrolebinding "$binding" --clusterrole="$role" --serviceaccount="$account"
echo 'P01 cleanup access is open. This process will revoke it in 15 minutes, or on Ctrl+C.'
sleep 900 &
timer=$!
wait "$timer"
