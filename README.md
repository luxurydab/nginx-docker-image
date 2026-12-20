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
when the image configuration or packages are rebuilt. Both channels are rebuilt
daily.

## Building and testing

Docker, Buildx, curl and OpenSSL are required. Build and test both channels:

```sh
docker build --pull -t local/nginx:stable .
docker build --pull --build-arg NGINX_IMAGE=nginx:mainline-alpine -t local/nginx:mainline .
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

GitHub Actions builds both channels on pushes to `main`, pull requests targeting
`main`, manual dispatch and a daily schedule. Pull requests validate without
publishing. The workflow tests native `linux/amd64` and `linux/arm64` images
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

You can scan an image locally with [Trivy](https://trivy.dev/):

```sh
trivy image luxurydab/nginx:stable
```

The build upgrades `busybox`, `busybox-binsh`, `ssl_client` and `zlib` from
the base image's Alpine repositories. To pick up package fixes when the base
digest has not changed, rebuild with `--pull --no-cache` before scanning.

## Contributing

Issues and pull requests are welcome.

## License

[MIT License](LICENSE).
