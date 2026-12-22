# excalidraw-image

> [!IMPORTANT]
> **Temporary repository.** Retire it (switch DevSecNinja/truenas-apps back to the upstream image, then archive this repository and delete the package) once upstream publishes working images again: [excalidraw/excalidraw#11781](https://github.com/excalidraw/excalidraw/issues/11781).

Builds the [Excalidraw](https://github.com/excalidraw/excalidraw) web app from upstream's `release` branch and publishes it as `ghcr.io/devsecninja/excalidraw` for [DevSecNinja/truenas-apps](https://github.com/DevSecNinja/truenas-apps).

## Why

Upstream's image build still succeeds, but its Docker Hub push fails with `insufficient_scope` ([excalidraw/excalidraw#11781](https://github.com/excalidraw/excalidraw/issues/11781)), so `docker.io/excalidraw/excalidraw:latest` has not moved since 2026-05-06. On 2026-12-20 that image had 80 fixable HIGH/CRITICAL findings (62 unique CVEs), all in its Alpine 3.21.3 base ([DevSecNinja/truenas-apps#693](https://github.com/DevSecNinja/truenas-apps/issues/693)).

Owner decisions, 2026-12-20:

> "How about we fork Excalidraw and set up automatic pulling from remote and then publish to our own gh image repo?"

> "Lets do a small builder repo indeed. Can we keep this minimal and easy to maintain? It will just be temporary until the GH issue is resolved."

## Using the image

[`compose.yaml`](compose.yaml) is a minimal, working example:

```yaml
services:
  excalidraw:
    image: ghcr.io/devsecninja/excalidraw:latest # or pin @sha256:<digest>
    ports:
      - "8080:8080"
    read_only: true
    tmpfs:
      - /tmp
    cap_drop:
      - ALL
    security_opt:
      - no-new-privileges:true
    restart: unless-stopped
```

- **Port 8080**, not upstream's 80: nginx runs unprivileged.
- **Non-root UID 65532.** Don't set `user: root`; the image needs no capabilities.
- **No volumes or environment variables.** Drawings live in the browser. `/tmp` is the only writable path.
- **Health check built in** (`wget` on `http://127.0.0.1:8080/`), so `docker compose up --wait` works without a `healthcheck:` block.
- **Platforms:** `linux/amd64` and `linux/arm64`.
- **Not soaked.** New builds are published without waiting; apply your own soak before deploying (see [Updates (no soak)](#updates-no-soak)). Pin an `X.Y.Z` release tag with its digest rather than `latest`.
- **Verify before pinning** a digest:

  ```sh
  gh attestation verify oci://ghcr.io/devsecninja/excalidraw@sha256:<digest> --owner DevSecNinja
  ```

## Contents

| File                                                         | Purpose                                                                                                                                           |
| ------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------- |
| [`compose.yaml`](compose.yaml)                               | Minimal example for running the image                                                                                                             |
| [`Dockerfile`](Dockerfile)                                   | Upstream's own build stage, unchanged apart from the registry prefix and dropping the source maps, on a `dhi.io/nginx` stable Alpine 3.23 runtime |
| [`image/nginx.conf`](image/nginx.conf)                       | Port 8080, every writable path under `/tmp`                                                                                                       |
| [`.github/workflows/build.yml`](.github/workflows/build.yml) | Build, scan and publish                                                                                                                           |
| [`renovate.json5`](renovate.json5)                           | Upstream commit tracking and update rules                                                                                                         |
| [`.mise.toml`](.mise.toml)                                   | Trivy version                                                                                                                                     |

The image runs as UID 65532 on port 8080 with no package manager. It needs no capabilities and works with `read_only: true` plus a `/tmp` tmpfs. The runtime ships busybox, and the health check is upstream's `wget` probe on `http://127.0.0.1:8080/`. The app uses upstream's `.env.production` unchanged, so it behaves like upstream's image: live collaboration, share links and libraries use excalidraw.com services.

Alpine 3.23 was chosen over the Debian 13 variant (twice the size, 42 unfixed findings, no shell) and over Alpine 3.24, where Trivy 0.77.0 detects no OS, so the scan gate would pass without scanning. DHI's `nginx-stable` package isn't in Alpine's advisory data, so nginx itself is tracked through DHI releases and Renovate rather than the scan.

## Build and publish

1. **Pin check.** `EXCALIDRAW_REF` must be on upstream's `release` branch, and the checkout must match it.
2. **Build and scan.** This job runs upstream code and has only `contents: read`. It builds `linux/amd64` and `linux/arm64` with an SBOM and `mode=max` provenance into an OCI archive. Trivy fails the run on any fixable HIGH or CRITICAL finding in either platform. A report-only Trivy scan of upstream's `pnpm-lock.yaml` goes to the job summary, because image scans can't see npm packages inside the bundled JavaScript.
3. **Publish** (release tags only). This job never runs upstream code. It pushes the archive by digest as `<upstream-sha12>-<repo-sha12>`, a non-release tag that traces the image back to both commits, checks the registry digest and attests build provenance. It then adds the release tag `X.Y.Z` and moves `latest`, unless a newer release already holds it. A release tag never moves: a different digest for an existing version fails the run. Publishing uses `crane push`, not `skopeo copy --preserve-digests`: with the workflow token, GHCR rejected the image index and skopeo hid its error ([#8](https://github.com/DevSecNinja/excalidraw-image/issues/8), [#9](https://github.com/DevSecNinja/excalidraw-image/pull/9)).
4. **GitHub Release** (release tags only). After the image is published and attested, it adds the image digest and the verify command to the draft release that Release Please created, and publishes it.

Releases follow [semantic versioning](https://semver.org). Release Please (`release-please.yml`) opens a release pull request from the Conventional Commits on `main`; merging it creates a draft GitHub Release and its `vX.Y.Z` tag, which runs all four steps and publishes the image as `X.Y.Z`, without the `v`. Pushes to `main` that are not released publish nothing.

Pull requests and pushes to `main` run steps 1 and 2. Pull requests then run a Publish dry run, with `0.0.0` as the release version, that runs step 3's setup and crane push, digest check and tag commands against a throwaway local registry; keep that shared part in sync with Publish. It skips GHCR login, attestation, push retries, the existing-release-tag path and the GitHub Release. Secrets are never available to pull requests from forks.

Verify an image:

```sh
gh attestation verify oci://ghcr.io/devsecninja/excalidraw@sha256:<digest> --owner DevSecNinja
```

## Updates (no soak)

> [!WARNING]
> **This repository does not soak.** New upstream commits and base image updates are built without waiting. Apply your own soak before deploying. The `X.Y.Z` release tags let you soak by tag age: DevSecNinja/truenas-apps uses [DevSecNinja/image-release-ledger](https://github.com/DevSecNinja/image-release-ledger), which records when each tag was first seen, and only takes a tag once it is 14 days old.

Renovate checks the build inputs weekly (Saturday morning, Europe/Amsterdam), in two PRs that merge on their own once the build and Trivy gate pass. Their commit types decide the next release:

- **`excalidraw release`** (`feat(deps)`, a minor release): a custom datasource reads upstream's `release` commits and proposes the newest one. `EXCALIDRAW_RELEASE` in `build.yml` is that commit's UTC committer time, and `EXCALIDRAW_REF` its SHA.
- **`build inputs`** (`fix(deps)`, a patch release): digest updates for `node:24`, and `dhi.io/nginx`, which stays on the nginx stable line (even minors) and Alpine 3.23. Move Alpine by hand once Trivy detects the newer one.

Our own fixes are `fix` commits and patch releases too. Merged updates publish nothing until the owner merges the next Release Please PR. Major updates, such as a new year in the upstream version, still need a manual merge.

## Setup

The repository is public, so GHCR storage and Actions minutes are free. The build pulls `dhi.io`, which needs a Docker Hub token. Create a **new read-only** Docker Hub personal access token used only for this repository, then run (each command prompts for the value):

```sh
gh secret set DOCKERHUB_USERNAME -R DevSecNinja/excalidraw-image
gh secret set DOCKERHUB_TOKEN -R DevSecNinja/excalidraw-image
```

Release Please runs as the DevSecNinja Automation GitHub App, which needs the `AUTOMATION_APP_ID` variable and the `AUTOMATION_APP_PRIVATE_KEY` secret in the `production` environment. Provision them as described in DevSecNinja/.github's [release-please onboarding](https://github.com/DevSecNinja/.github/blob/main/docs/release-please-onboarding.md#2-provision-the-credentials).

## Local build

```sh
git clone --branch release https://github.com/excalidraw/excalidraw.git upstream
git -C upstream checkout <EXCALIDRAW_REF>
docker buildx build --build-context config=image -f Dockerfile -t excalidraw:local upstream
```

With Podman, run `podman build` with the same arguments.

## Licensing

This repository's own files (the `Dockerfile`, workflows and configuration) are licensed under the [MIT License](LICENSE). The build stage in the `Dockerfile` follows excalidraw/excalidraw's Dockerfile, Copyright (c) 2020 Excalidraw, MIT License.

The published image combines software under several licenses:

- **Excalidraw**: [MIT](https://github.com/excalidraw/excalidraw/blob/release/LICENSE)
- **nginx**: [BSD-2-Clause](https://nginx.org/LICENSE)
- **Docker Hardened Images base `dhi.io/nginx`**: the image definitions are [Apache-2.0](https://github.com/docker-hardened-images/catalog/blob/main/LICENSE.txt)
- **Alpine packages in the base**, such as BusyBox and musl: their own upstream licenses, listed in each image's SBOM

The image label `org.opencontainers.image.licenses` is `MIT AND Apache-2.0 AND BSD-2-Clause`. It names the main components only. The SBOM lists the licenses of the packages it detects, including BusyBox (GPL-2.0), but not the npm packages bundled into Excalidraw's JavaScript: those keep the licenses each package declares in upstream's dependency tree (`pnpm-lock.yaml`). The license notices in the base layers are kept unchanged. Using these names implies no endorsement by Docker or Excalidraw.
