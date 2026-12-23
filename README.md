# NGINX Docker image

A configurable NGINX image based on the [official NGINX Alpine images](https://hub.docker.com/_/nginx).
It includes predefined templates for static sites, single-page applications,
reverse proxies and PHP frameworks.

Image: [luxurydab/nginx on Docker Hub](https://hub.docker.com/r/luxurydab/nginx)

## Getting started

Install [Docker](https://docs.docker.com/get-docker/) and serve a dedicated
public directory on loopback:

```sh
mkdir -p html
test -e html/index.html || printf 'Hello from NGINX\n' > html/index.html
docker run --rm -p 127.0.0.1:8080:80 \
  -e NGINX_PREDEFINED_TEMPLATE=default.conf.template \
  -v "$PWD/html:/usr/share/nginx/html:ro" \
  luxurydab/nginx:stable
```

Open [http://localhost:8080](http://localhost:8080). Without a selected template,
the default server closes connections with status 444.

For templates, environment variables, custom configuration, authentication and TLS,
see the [image documentation](README-DOCKERHUB.md).

## Tags and platforms

| Tag | Base image |
| --- | --- |
| `stable`, `latest` | `nginx:stable-alpine` |
| `mainline` | `nginx:mainline-alpine` |
| `X.Y`, `X.Y.Z` | Corresponding NGINX version |

Images support `linux/amd64` and `linux/arm64`. Version tags can be refreshed
when the image configuration or packages are rebuilt. Both channels are checked
hourly.

## Building and testing

Docker, Buildx, curl and OpenSSL are required. Build and test both channels:

```sh
docker build --pull --no-cache -t local/nginx:stable .
docker build --pull --no-cache --build-arg NGINX_IMAGE=nginx:mainline-alpine -t local/nginx:mainline .
sh tests/smoke.sh local/nginx:stable
sh tests/smoke.sh local/nginx:mainline
```

The smoke tests pull `php:8.4-fpm-alpine` and `node:24-alpine` for disposable
backend fixtures and create temporary containers, a network and certificates.
Local builds use the host architecture by default.

Inspect the NGINX build and available dynamic modules:

```sh
docker run --rm local/nginx:stable nginx -V
docker run --rm local/nginx:stable ls /etc/nginx/modules
```

## CI and publishing

On pushes to `main` and hourly runs, GitHub Actions
compares the commit SHA and each base image's multi-platform digest with the
`org.opencontainers.image.revision` and `org.opencontainers.image.base.digest`
annotations on the corresponding Docker Hub channel. A channel builds if either
value differs or the tag or annotations are missing. This detects upstream
rebuilds even when the NGINX version stays the same. Alpine package updates
alone do not trigger a build or scan.

Manual runs of **Build and publish** always bypass the change check. Select
`All` (default) to rebuild both channels, or `stable` or `mainline` to rebuild
only that channel. Manual runs publish only from `main`.

Pull requests targeting `main` validate both channels without publishing.
The workflow tests native `linux/amd64` and `linux/arm64` images
before publishing their digests as multi-platform manifests. Only the stable
channel updates `latest`.

Maintainers publishing to Docker Hub must configure the GitHub Actions
`production` environment with the `DOCKERHUB_USERNAME` variable and
`DOCKERHUB_TOKEN` secret. The credentials must be authorized to push to
`luxurydab/nginx`. The workflow pushes per-run staging tags to that repository
before promoting the tested digests to the public tags. Environment protection
rules apply to the trusted build and publish jobs. Scheduled workflows run on
the default branch, which must be `main`.

## Security scanning

Use [Trivy](https://trivy.dev/) to check both published images rather than a
locally cached tag:

```sh
trivy image --image-src remote --platform linux/amd64 luxurydab/nginx:latest
trivy image --image-src remote --platform linux/arm64 luxurydab/nginx:latest
```

CI builds without Docker's layer cache so `apk upgrade` runs even when the
base digest is unchanged. It upgrades `busybox`, `busybox-binsh`, `ssl_client`
and `zlib` to the latest revisions available in the base image's Alpine
repositories. Alpine can backport fixes without changing the upstream version.

Before pushing, CI scans each channel and architecture and fails on any
vulnerability with a known fix, regardless of severity. The GitHub Actions run
summary shows the Trivy report for each scanned channel and architecture,
including scans that block publication. The commands above
also show findings without a fix; monitor those for a vendor update.

## Contributing

Issues and pull requests are welcome.

### Check staged changes for secrets

Install the [Betterleaks CLI](https://github.com/betterleaks/betterleaks#installation)
(v2; `brew install betterleaks` on macOS). From the repository root,
enable the pre-commit hook once per clone:

```sh
git config --local core.hooksPath .githooks
```

If you already use custom Git hooks, call [the pre-commit hook](.githooks/pre-commit)
from your existing hook instead of replacing your hooks path.
Run `.githooks/pre-commit` for the same check manually after `git add`.
It scans staged changes without contacting credential providers, redacts detected secrets, and blocks the
commit if it finds a potential leak or cannot run the scan. Remove any
secret from the staged changes and re-stage the fix before retrying.

## License

[MIT License](LICENSE).
