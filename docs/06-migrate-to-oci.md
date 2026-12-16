# 06. Migrating a Helm chart repository to OCI

Migration from an **HTTP chart repository** (`index.yaml` + `.tgz`, `helm repo add`) to **OCI** (`helm push` / `helm install oci://…`).

This repository publishes **both** from [`.github/workflows/publish-helm.yml`](../.github/workflows/publish-helm.yml):

| Model | Output |
|--------|--------|
| **Classic** | GitHub Pages — `index.yaml` + `.tgz` at `https://tycho-1.github.io/helm-charts/` |
| **OCI** | GHCR — `oci://ghcr.io/tycho-1/charts/<chart>` |

A full cutover is not required. Both are updated on merge to `main`. Move consumers chart by chart, then retire the classic repository when nothing depends on it.

**Related docs**

- [docs/04-helm-oci.md](04-helm-oci.md) — OCI concepts, Docker Hub path rules, local testing
- [docs/02-publish-helm-workflow.md](02-publish-helm-workflow.md) — classic GitHub Pages publish workflow
- [docs/05-publish-helm-oci-workflow.md](05-publish-helm-oci-workflow.md) — GHCR push in the publish workflow
- [docs/07-artifact-hub.md](07-artifact-hub.md) — listing charts on Artifact Hub (HTTP and OCI)

Official Helm reference: [Use OCI-based registries](https://helm.sh/docs/topics/registries/).

---

## Recommended approach

```text
charts/*  ──►  publish-helm.yml  ──►  GitHub Pages (index.yaml)  ──►  helm repo add
                                 └──►  GHCR (oci://ghcr.io/<owner>/charts/<chart>)
```

1. **Publish OCI** alongside the classic index (already what this workflow does).
2. **Smoke-test** one chart end to end.
3. **Migrate consumers** one at a time.
4. **Deprecate** the classic repo URL.
5. **Disable** classic publish when the last consumer has moved.

---

## Phase 0 — Decide scope (before changing anything)

### 1. Pick your OCI registry

| Registry | Good if… | Watch out for |
|----------|----------|---------------|
| **GHCR** (this repo) | Charts live next to the GitHub repo; `GITHUB_TOKEN` can push | Personal-account packages start private until you set **Public** |
| **Docker Hub** | Simple public charts, one namespace per user/org | **`helm push`** path is **namespace only** — see [04-helm-oci.md § Docker Hub](04-helm-oci.md#docker-hub-hostname-vs-profile-url-vs-username) |
| **ECR / ACR / Harbor** | You already push container images there | Path depth rules differ from Docker Hub |

This repo pushes to **GHCR** at **`oci://ghcr.io/<owner>/charts`**. Helm appends the chart name. See [05-publish-helm-oci-workflow.md](05-publish-helm-oci-workflow.md).

### 2. Public vs private

- A **classic GitHub Pages** repo is usually **public** — anyone can `helm repo add`.
- A **private OCI** registry requires **`helm registry login`** on every laptop and CI job that installs charts.

### 3. Inventory consumers

List every place that runs:

```bash
helm repo add …
helm install myrepo/<chart> --version …
```

Also check:

- **Argo CD** / **Flux** (GitOps)
- **Terraform** `helm_release`
- **CI pipelines** and internal runbooks
- **Artifact Hub** (if you list charts there)

---

## Phase 1 — Prepare publishing (maintainer side)

### What stays the same

- Chart **source** in git (`charts/*/`, `Chart.yaml`, templates, values)
- **`helm package`**
- **Version bumps** in `Chart.yaml`
- **Lint / test** (`helm lint`, `helm template`, etc.)

### What changes

| Classic | OCI |
|---------|-----|
| `helm repo index` | **Not needed** |
| Upload to static host / `gh-pages` | **`helm push oci://ghcr.io/<owner>/charts`** |
| Merge to `main` publishes a new chart version to Pages | The same merge pushes that version to GHCR if the tag is missing |
| Delete = remove `.tgz` + regenerate `index.yaml` | Delete = remove **tag** in the GHCR package UI or with **`crane`** / **`regctl`** |

### Steps for this repo

1. Merge to **`main`**. The publish job logs in to **`ghcr.io`** with **`GITHUB_TOKEN`**. No Docker Hub secret.
2. Confirm naming:
   - Folder: `charts/example`
   - `Chart.yaml`: `name: example`, `version: 0.1.0`
   - GHCR: `ghcr.io/tycho-1/charts/example`, tag `0.1.0`
3. If **`helm pull`** asks for a login, set that package to **Public** once (the workflow log links to the settings page when it cannot do this itself).
4. Install: **`helm install myrelease oci://ghcr.io/tycho-1/charts/example --version 0.1.0`**.

### Release model

**Classic and OCI** ([`publish-helm.yml`](../.github/workflows/publish-helm.yml)):

- A push to **`main`** packages chart versions not yet on `gh-pages` and merges them into `index.yaml`. The same version is pushed to GHCR when that tag is missing. A version already on a destination is left there. Chart file edits without a higher `version` are not packaged again.
- Do not reuse a version for different chart content. Bump **`version`** and publish a new tag.

**Convention:** Keep each chart’s **folder name** under `charts/` the same as **`name:`** in **`Chart.yaml`**. Packaging and the GHCR repository use **`name`** from **`Chart.yaml`**.

---

## Phase 2 — Migrate consumers

### Install commands

**Before (classic):**

```bash
helm repo add myorg https://myorg.github.io/my-helm-repo/
helm repo update
helm install myrelease myorg/example --version 0.1.0
```

**After (OCI, GHCR):**

```bash
helm install myrelease oci://ghcr.io/tycho-1/charts/example --version 0.1.0
```

There is no **`helm repo add`** or **`helm repo update`**. Pin versions with **`--version`** (OCI tag = chart version).

### What consumers must update

| Area | Classic | OCI |
|------|---------|-----|
| Discovery | `index.yaml`, `helm search repo` | Known `oci://` URL + registry tags / UI |
| Auth | Often none (public HTTP) | **`helm registry login`** in CI and on dev machines |
| CI | `helm repo add` step | `helm registry login` + full `oci://…/chart` URL |
| Pinning | `--version 0.1.0` | Same |
| Upgrade | `helm upgrade … myorg/chart` | `helm upgrade … oci://…/chart` |

### GitOps (Argo CD / Flux)

- **Argo CD** supports OCI Helm sources; the Application spec changes from an HTTP `repoURL` to an OCI reference. Confirm your Argo CD version supports OCI Helm charts.
- **Flux** uses different resource types for HTTP repos vs OCI — plan manifest updates per app.

Migrate **one application at a time**, not the whole estate in a single change.

### Chart dependencies (`Chart.yaml`)

If charts depend on other charts in your org, update dependency **`repository`** fields:

```yaml
dependencies:
  - name: shared-lib
    version: "1.2.0"
    repository: "oci://ghcr.io/tycho-1/charts"
```

Run **`helm dependency update`** and **`helm package`** locally before relying on CI.

---

## Phase 3 — Discovery, docs, and tooling

### Differences from a classic repository

- A single **`index.yaml`** listing all charts and versions
- **`helm search repo`** against one repo alias
- “Browse all charts” via one HTTPS URL

### Mitigations

| Need | Option |
|------|--------|
| Human discovery | README table of `oci://…` URLs; internal docs |
| Catalog | [Artifact Hub](07-artifact-hub.md) (OCI has separate setup from HTTP repos) |
| Automation | Registry API; tools like **`crane ls`** |
| Transition period | Keep the classic repo running in parallel |

---

## Phase 4 — Security and operations

### Auth and secrets

- The publish job uses **`GITHUB_TOKEN`** with **`packages: write`**. No registry password is stored in the repo.
- A public GHCR package does not need **`helm registry login`** to install. A private package does.

### Immutability

- Do **not** overwrite an published OCI tag with different chart content.
- To fix a bad release: bump **`version`** in `Chart.yaml` (e.g. `0.1.1`) and publish a **new** tag.

### Deletion

- Helm has **no** remote delete command.
- Removing a tag breaks anyone pinning **`--version`** to that tag — coordinate before deleting production versions. See [Removing published charts](04-helm-oci.md#removing-published-charts-from-the-registry) in 04-helm-oci.md.

### Rate limits and cost

- Docker Hub free tier has pull/push limits.
- GHCR usage depends on your GitHub plan.
- Plan accordingly if many clusters pull charts frequently.

### Air-gapped / mirrored environments

- **Classic:** mirror `index.yaml` + `.tgz` to an internal HTTP server — well understood.
- **OCI:** mirror with **`helm pull`** + re-push, or registry replication (Harbor, etc.).
- Validate the mirror story **before** cutover if you have air-gapped clusters.

---

## Phase 5 — Cutover checklist

### Pre-cutover (parallel period)

- [ ] OCI workflow tested for at least one chart (e.g. `example`)
- [ ] At least one consumer installed successfully from `oci://…`
- [ ] CI/CD pipelines updated and tested
- [ ] GitOps applications updated (if applicable)
- [ ] Runbooks and install docs updated
- [ ] Artifact Hub updated (if used)
- [ ] Team knows **`helm registry login`** and OCI install URLs

### Cutover

- [ ] Announce deprecation date for the classic **`helm repo add`** URL
- [ ] Publish final/active chart versions to OCI (one tag per release)
- [ ] Switch all consumer configs to OCI URLs
- [ ] Monitor installs for one or two release cycles

### Post-cutover (decommission classic)

- [ ] Disable or remove [`.github/workflows/publish-helm.yml`](../.github/workflows/publish-helm.yml) (or stop publishing chart bumps via `main`)
- [ ] Leave `gh-pages` read-only for a grace period, or add a redirect notice
- [ ] Remove classic **`helm repo add`** instructions from team docs
- [ ] Archive old `.tgz` files if compliance requires retention

---

## Operational notes

1. **GHCR path** — **`helm push`** uses **`oci://ghcr.io/<owner>/charts`**. Install uses **`oci://ghcr.io/<owner>/charts/<chart>`**. Docker Hub is different: its push URL is **namespace only** ([04-helm-oci.md](04-helm-oci.md#docker-hub-hostname-vs-profile-url-vs-username)).
2. **Release model** — a merge to **`main`** publishes a new chart version to Pages and to GHCR. It does not republish versions that already exist.
3. **Folder name = `Chart.yaml` `name:`** — the GHCR repository uses **`name`** from **`Chart.yaml`**. Keep the chart folder name the same as **`name:`**.
4. **Consumer rewrites** — every **`helm repo add`** / **`myrepo/chart`** reference must change to **`oci://…/chart`**.
5. **Private registry auth** — a private GHCR package needs **`helm registry login`**. A public package does not. Classic public HTTP often required none.
6. **No central index** — plan how people discover charts without **`index.yaml`**.
7. **Chart dependencies** — update **`repository:`** to **`oci://…`** and re-test **`helm dependency update`**.
8. **GitOps** — Argo CD / Flux manifest changes; verify OCI support for your versions.
9. **Tag immutability** — never overwrite a published tag; bump chart **`version`** instead.
10. **Package visibility** — set each new GHCR package to **Public** once if anonymous **`helm pull`** fails.

---

## Suggested timeline (example)

| Week | Activity |
|------|----------|
| 1 | Merge to `main` so `example` is on GHCR; set the package **Public** if pull requires login |
| 2–3 | Both Pages and GHCR receive each new chart version |
| 4–6 | Migrate internal consumers; update CI and GitOps |
| 7 | Deprecation notice for classic repo URL |
| 8+ | Disable classic publish; OCI only |

Adjust the pace to your number of charts and downstream teams. A single chart and one consumer can move faster; a large monorepo with many dependents should keep the parallel period longer.

---

## First steps

1. Merge the GHCR workflow change to **`main`**, then **`helm pull oci://ghcr.io/tycho-1/charts/example --version 0.1.0`**.
2. From a test cluster: **`helm install … oci://ghcr.io/tycho-1/charts/example --version 0.1.0`**.
3. List every repo and script that uses your GitHub Pages **`helm repo add`** URL.
4. Pick one low-risk consumer to migrate first.
5. Keep the Pages half of **[`publish-helm.yml`](../.github/workflows/publish-helm.yml)** until the last consumer leaves the classic URL.

---

## Quick reference

| Action | Classic HTTP repo | OCI registry |
|--------|-------------------|--------------|
| Publish | `helm package` + `helm repo index` + upload | `helm package` + **`helm push`** |
| Configure client | `helm repo add` + `helm repo update` | **`helm registry login`** (if private) |
| Install | `helm install rel myrepo/chart --version x.y.z` | **`helm install rel oci://registry/…/chart --version x.y.z`** |
| Remove version | Remove `.tgz`, regenerate **`index.yaml`** | Delete **tag** in registry UI or CLI |
| This repo’s CI | Merge to **`main`** updates Pages | The same merge pushes a missing version to GHCR |
