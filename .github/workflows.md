# GitHub Actions

One workflow. A push to `main` updates the classic repository and GHCR together.

## workflows/publish-helm.yml

**Helm lint and publish.** Classic repo on the `gh-pages` branch, and the same chart versions on GHCR.

| Event | What runs |
|-------|-----------|
| Pull request to `main` | `helm lint` on every chart under `charts/*/`. Dependencies are downloaded with `scripts/helm-dep-build.sh` first. |
| Pull request that changes a chart | One chart per PR. The title must start with `[<folder>] ` (for `charts/example`, `[example] …`). `version` in `Chart.yaml` must be higher than on `main`. A new chart is allowed. `starters/` and docs-only PRs skip this. |
| Push to `main` | Lint, then package only versions that are not already on `gh-pages`, merge them into `index.yaml`, and deploy. Each current chart version that is not yet on GHCR is `helm push`ed to `oci://ghcr.io/<owner>/charts`. A version already on that destination is skipped. Published versions are not deleted. |

Login uses the workflow `GITHUB_TOKEN` (`packages: write`). No registry secret is required.

After the first successful run, set **Settings → Pages** to branch `gh-pages`, folder `/`.

A package on a personal account can start private. If `helm pull` asks for a login, open the package settings and set visibility to **Public** once.

Details: [docs/02-publish-helm-workflow.md](../docs/02-publish-helm-workflow.md) and [docs/05-publish-helm-oci-workflow.md](../docs/05-publish-helm-oci-workflow.md).
