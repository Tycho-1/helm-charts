# 05. OCI publish (GHCR)

The classic repository and the OCI registry are published by the same workflow, [`.github/workflows/publish-helm.yml`](../.github/workflows/publish-helm.yml). A push to `main` packages chart versions that are not on `gh-pages` yet, and `helm push`es any current chart version that is not on GHCR yet.

| Destination | Address |
|-------------|---------|
| Classic repository | `https://tycho-1.github.io/helm-charts/` |
| OCI chart | `oci://ghcr.io/tycho-1/charts/<chart name>` |

`helm push` receives `oci://ghcr.io/<owner>/charts`. Helm appends the chart `name` from `Chart.yaml`, so chart `example` at version `0.1.0` is stored as `ghcr.io/tycho-1/charts/example:0.1.0`. The owner is lowercased (`Tycho-1` → `tycho-1`). GHCR allows this extra `charts/` path; Docker Hub does not.

---

## When a chart is pushed

On **push to `main`**, after the Pages packaging step:

1. Log in to `ghcr.io` with `GITHUB_TOKEN`. The publish job sets `packages: write`. No Docker Hub secret and no extra personal access token.
2. For each chart under `charts/*/`, read `name` and `version` from `Chart.yaml`.
3. If `helm show chart oci://ghcr.io/<owner>/charts/<name> --version <version>` succeeds, skip it.
4. Otherwise `helm push` the `.tgz`. The file already on `gh-pages` is used when it exists, so the OCI artifact matches the classic package.
5. Try to set that package's visibility to **public**. If the API call is refused, the log prints the package settings URL and the job continues. The Pages deploy still runs when the packaging step found a new chart version.

An unchanged version is not pushed again. Published tags are not overwritten or deleted.

A chart that is already on `gh-pages` but missing from GHCR (the current `example` `0.1.0`) is pushed on the next run, even when Pages has nothing new to deploy.

Pull requests lint only. They do not push.

---

## Install

```bash
helm install my-release oci://ghcr.io/tycho-1/charts/example --version 0.1.0
```

There is no `helm repo add` and no `helm repo update`. Pin the chart version with `--version`. The tag is the chart version.

A public GHCR package can be pulled without `helm registry login`. Container packages created under a personal account start **private** until visibility is changed. If Helm asks for credentials:

1. Open the package (the workflow log links to **Package settings** when it cannot set visibility itself).
2. **Package settings → Change visibility → Public**.

Do this once per chart. Later versions of that chart stay on the same package.

---

## What this does not do

- It does not replace the Pages index. `helm repo add tycho-1 https://tycho-1.github.io/helm-charts/` keeps working.
- It does not publish charts under `starters/`.
- It does not delete a GHCR tag when a chart is removed from `charts/`. Delete a tag from the package page on GitHub. See [Removing published charts](04-helm-oci.md#removing-published-charts-from-the-registry).

---

## Related

- [docs/02-publish-helm-workflow.md](02-publish-helm-workflow.md) — lint, Pages index, and this GHCR step
- [docs/04-helm-oci.md](04-helm-oci.md) — OCI concepts, including Docker Hub path rules
- [docs/06-migrate-to-oci.md](06-migrate-to-oci.md) — moving consumers from the classic URL to `oci://`
