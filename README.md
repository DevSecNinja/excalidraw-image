# excalidraw-image

> [!IMPORTANT]
> **Temporary repository.** Retire it (switch DevSecNinja/truenas-apps back to the upstream image, then archive this repository and delete the package) once upstream publishes working images again: [excalidraw/excalidraw#11781](https://github.com/excalidraw/excalidraw/issues/11781).

Builds the [Excalidraw](https://github.com/excalidraw/excalidraw) web app from a soaked upstream commit and publishes it as `ghcr.io/devsecninja/excalidraw` for [DevSecNinja/truenas-apps](https://github.com/DevSecNinja/truenas-apps).

## Why

Upstream's image build still succeeds, but its Docker Hub push fails with `insufficient_scope` ([excalidraw/excalidraw#11781](https://github.com/excalidraw/excalidraw/issues/11781)), so `docker.io/excalidraw/excalidraw:latest` has not moved since 2026-05-06. On 2026-12-20 that image had 80 fixable HIGH/CRITICAL findings (62 unique CVEs), all in its Alpine 3.21.3 base ([DevSecNinja/truenas-apps#693](https://github.com/DevSecNinja/truenas-apps/issues/693)).

Owner decisions, 2026-12-20:

> "How about we fork Excalidraw and set up automatic pulling from remote and then publish to our own gh image repo?"

> "Lets do a small builder repo indeed. Can we keep this minimal and easy to maintain? It will just be temporary until the GH issue is resolved."

## Contents

| File                                                                                       | Purpose                                                                                                              |
| ------------------------------------------------------------------------------------------ | -------------------------------------------------------------------------------------------------------------------- |
| [`Dockerfile`](Dockerfile)                                                                 | Upstream's own build stage, unchanged apart from the registry prefix, on a `dhi.io/nginx` stable Alpine 3.23 runtime |
| [`image/nginx.conf`](image/nginx.conf)                                                     | Port 8080, every writable path under `/tmp`                                                                          |
| [`.github/workflows/build.yml`](.github/workflows/build.yml)                               | Build, scan and publish                                                                                              |
| [`.github/workflows/renovate-pr-cooldown.yml`](.github/workflows/renovate-pr-cooldown.yml) | Central 14-day soak for `dhi.io` base image updates, which Renovate cannot soak natively                             |
| [`renovate.json5`](renovate.json5)                                                         | Upstream commit tracking and update rules                                                                            |
| [`.mise.toml`](.mise.toml)                                                                 | Trivy version                                                                                                        |

The image runs as UID 65532 on port 8080 with no package manager. It needs no capabilities and works with `read_only: true` plus a `/tmp` tmpfs. The runtime ships busybox, and the health check is upstream's `wget` probe on `http://127.0.0.1:8080/`. The app uses upstream's `.env.production` unchanged, so it behaves like upstream's image: live collaboration, share links and libraries use excalidraw.com services.

Alpine 3.23 was chosen over the Debian 13 variant (twice the size, 42 unfixed findings, no shell) and over Alpine 3.24, where Trivy 0.77.0 detects no OS, so the scan gate would pass without scanning. DHI's `nginx-stable` package isn't in Alpine's advisory data, so nginx itself is tracked through DHI releases and Renovate rather than the scan.

## Build and publish

1. **Pin check.** `EXCALIDRAW_REF` must be on upstream's `release` branch, and the checkout must match it.
2. **Build and scan.** This job runs upstream code and has only `contents: read`. It builds `linux/amd64` and `linux/arm64` with an SBOM and `mode=max` provenance into an OCI archive. Trivy fails the run on any fixable HIGH or CRITICAL finding in either platform. A report-only Trivy scan of upstream's `pnpm-lock.yaml` goes to the job summary, because image scans can't see npm packages inside the bundled JavaScript.
3. **Publish** (`main` only). This job never runs upstream code. It pushes the archive by digest as `<upstream-sha12>-<repo-sha12>`, checks the registry digest, attests build provenance, and then moves `latest`.

Pull requests run steps 1 and 2. Secrets are never available to pull requests from forks.

Verify an image:

```sh
gh attestation verify oci://ghcr.io/devsecninja/excalidraw@sha256:<digest> --owner DevSecNinja
```

## Updates and soak

- **Upstream commit**: a Renovate custom datasource reads the commits on upstream's `release` branch with their committer dates. Renovate proposes the newest commit that is at least 14 days old, and the owner reviews and merges it. `EXCALIDRAW_RELEASE` in `build.yml` is that commit's UTC committer time.
- **`node:24`** (build stage): digest updates soak natively on Docker Hub.
- **`dhi.io/nginx`**: the `pr-cooldown` check holds each update for 14 days. Renovate keeps it on the nginx stable line (even minors) and on Alpine 3.23. Move to a newer Alpine by hand once Trivy detects it.
- **truenas-apps** pins the published digest. That digest PR is reviewed by hand without a second soak, because every input already soaked here.

## Setup

The repository is public, so GHCR storage and Actions minutes are free. The build pulls `dhi.io`, which needs a Docker Hub token. Create a **new read-only** Docker Hub personal access token used only for this repository, then run (each command prompts for the value):

```sh
gh secret set DOCKERHUB_USERNAME -R DevSecNinja/excalidraw-image
gh secret set DOCKERHUB_TOKEN -R DevSecNinja/excalidraw-image
```

## Local build

```sh
git clone --branch release https://github.com/excalidraw/excalidraw.git upstream
git -C upstream checkout <EXCALIDRAW_REF>
docker buildx build --build-context config=image -f Dockerfile -t excalidraw:local upstream
```

With Podman, run `podman build` with the same arguments.

## License

The build stage in the `Dockerfile` follows excalidraw/excalidraw's Dockerfile, Copyright (c) 2020 Excalidraw, MIT License.
