# AGENTS.md

## Repository

This repository builds the `luxurydab/nginx` image from the official NGINX
Alpine image. It provides templates for static sites, proxies and PHP
applications; it is not an application itself. `README.md` documents building
and contributing, and `README-DOCKERHUB.md` documents image usage.

## Layout and behavior

- `Dockerfile` uses `NGINX_IMAGE` to select the base image, installs
  `apache2-utils`, copies configuration and entrypoint scripts, and runs `nginx -t`.
- `configs/general/` contains shared NGINX configuration, snippets and
  predefined templates. Without a selected template, the default server
  closes connections with status 444.
- `docker-entrypoint.d/15-configure.envsh` validates configuration, selects a
  predefined or custom template and generates basic-auth credentials when
  requested. The official entrypoint performs environment substitution.
  `99-validate.envsh` validates the resulting NGINX configuration.
- `tests/smoke.sh` and `tests/fixtures/` cover runtime behavior using disposable
  backend containers.
- `.github/workflows/docker.yml` builds and tests the stable and mainline
  channels for AMD64 and ARM64, and publishes manifests on eligible runs.
  The stable channel supplies `latest`.

When changing configuration, templates, environment variables or image behavior,
update the relevant documentation and test both channels.

## Validation

```sh
docker build --pull --no-cache -t local/nginx:stable .
docker build --pull --no-cache --build-arg NGINX_IMAGE=nginx:mainline-alpine -t local/nginx:mainline .
sh tests/smoke.sh local/nginx:stable
sh tests/smoke.sh local/nginx:mainline
```

Smoke tests require Docker, curl and OpenSSL and pull PHP and Node backend images.
Publishing is handled by GitHub Actions and is not a validation step.
