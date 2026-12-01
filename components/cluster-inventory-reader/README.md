# cluster-inventory-reader

A read-only, cluster-wide ServiceAccount that lets automation (the mintmaker-query dashboard CI job)
list every Konflux `Component` and `Application` on a cluster without a personal login.

## What it can do

`ClusterRole/cluster-inventory-reader` has exactly one rule, bound by `ClusterRoleBinding/cluster-inventory-reader`
to `ServiceAccount/cluster-inventory-reader` in namespace `cluster-inventory-reader`:

| apiGroups | resources | verbs |
|---|---|---|
| `appstudio.redhat.com` | `applications`, `components` | `get`, `list` |

That is enough for `oc get components.appstudio.redhat.com -A -o json` and
`oc get applications.appstudio.redhat.com -A -o json`. It has no `watch`, no write verbs, no secrets,
pods or PipelineRuns. Do not extend it; create a separate role for a different consumer.

## Namespace

The namespace must **not** be labelled `konflux-ci.dev/type: tenant`. The tenant policies deny
`kubernetes.io/service-account-token` Secrets in tenant namespaces and generate tenant bootstrap resources.

## Token

`Secret/cluster-inventory-reader-token` is a long-lived `kubernetes.io/service-account-token` Secret. Once Argo CD
syncs it, the token controller fills in `.data.token`. The token never expires.

Read it (cluster-admin, or anyone with `get secrets` in the namespace) straight into the clipboard, without
printing it, and paste it into the masked CI variable for that cluster:

```bash
oc -n cluster-inventory-reader get secret cluster-inventory-reader-token -o jsonpath='{.data.token}' | base64 -d | pbcopy
```

- **Rotate or invalidate a leaked token:** delete the Secret. The old token stops working at once and Argo CD
  recreates the Secret with a new token.
- **Remove access entirely:** revert the PR that deployed the component to that cluster. Deleting the
  ClusterRoleBinding by hand is not durable, because `selfHeal` recreates it.

## Deployment

The component is deployed to a fixed list of clusters, set by the `nameNormalized` selector in each
`cluster-inventory-reader-appset.yaml` under `argo-cd-apps/overlays/`. It is not deployed to new clusters
automatically. Each ring has a directory per cluster under `rings/`.
