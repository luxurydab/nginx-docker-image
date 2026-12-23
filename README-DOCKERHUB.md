# luxurydab/nginx

A configurable NGINX image based on the official NGINX Alpine images.
Supported architectures are `linux/amd64` and `linux/arm64`.

## Tags

`stable` follows `nginx:stable-alpine`; `mainline` follows `nginx:mainline-alpine`.
`latest` follows the latest **stable** release. NGINX `X.Y` and `X.Y.Z`
tags follow the actual NGINX version. All tags can be refreshed for package
or configuration rebuilds. Hourly checks rebuild a channel only when its base
image digest or the repository commit changes. Each build refreshes BusyBox
from the base image's Alpine repositories. Both architectures must pass a Trivy scan for fixable
vulnerabilities before the public tags are updated.

## Getting started

Serve a dedicated public directory on loopback:

```sh
mkdir -p html
test -e html/index.html || printf 'Hello from NGINX\n' > html/index.html
docker run --rm -p 127.0.0.1:8080:80 \
  -e NGINX_PREDEFINED_TEMPLATE=default.conf.template \
  -v "$PWD/html:/usr/share/nginx/html:ro" luxurydab/nginx:latest
```

Open [http://localhost:8080](http://localhost:8080). Without a selected template,
the default server closes connections with status 444. For templates with a
configured server name, use that name in the HTTP Host header.

## Predefined templates

List the templates:

```sh
docker run --rm luxurydab/nginx:latest ls /etc/nginx/predefined_templates
```

or inspect one:

```sh
docker run --rm luxurydab/nginx:latest cat /etc/nginx/predefined_templates/symfony.conf.template
```

Select one filename with `NGINX_PREDEFINED_TEMPLATE`. The entrypoint copies it
to the official NGINX template directory, where environment variables are
substituted before NGINX starts.

| Template | Use |
| --- | --- |
| `default.conf.template` | Catch-all server for simple static files, using `index.html`. |
| `redirect.conf.template` | Redirect requests to another domain, preserving the scheme and request URI. Requires `NGINX_REDIRECT_DOMAIN` and `NGINX_REDIRECT_CODE` environment variables. |
| `static.conf.template` | Serve static files with gzip, static-file caching and CORS headers. |
| `spa.conf.template` | Serve a single-page application, falling back to `index.html` for client-side routes. Includes caching and CORS headers. |
| `proxy.conf.template` | Reverse proxy to `NGINX_PROXY_PASS_URL` environment variable, with WebSocket upgrade and forwarded headers. |
| `php.conf.template` | Serve PHP and static files, forwarding PHP requests to PHP-FPM server. |
| `laravel.conf.template` | Laravel framework routing through `index.php`, with PHP-FPM. |
| `symfony.conf.template` | Symfony framework routing through `index.php`, with PHP-FPM. |
| `yii.conf.template` | Yii routing through `index.php`, with PHP-FPM and rules restricting framework and hidden files. |

The PHP, Laravel, Symfony and Yii templates also have `_cors` variants, for
example `symfony_cors.conf.template`. They add CORS headers and replace the
corresponding headers from PHP-FPM responses. Static and SPA templates already
include CORS; proxy, redirect and default templates do not have `_cors` variants.

TLS versions are available by prefixing `ssl_` to static, SPA, proxy, PHP,
Laravel, Symfony and Yii template names, including the PHP and framework
`_cors` variants. For example, `ssl_symfony_cors.conf.template` combines
Symfony routing, CORS and TLS. These templates redirect HTTP to HTTPS and need
certificate files; see [TLS](#tls).

Static, SPA and `_cors` templates grant no cross-origin access by default.
Set `-e NGINX_CORS_ORIGIN=https://app.example.com` to allow credentialed
requests from that exact origin (scheme, hostname and optional port; no trailing
slash). For public resources, `-e 'NGINX_CORS_ORIGIN=*'` permits any origin
without credentials. Application responses still control OPTIONS handling.
Static and SPA asset caching remains public, even with Basic authentication:
do not place private assets behind a shared cache using these cache rules.

## Docker Compose examples

Save an example as `compose.yaml` and run `docker compose up -d`. Stop it with
`docker compose down`.

### Static site

Put an `index.html` in `./html`:

```yaml
services:
  nginx:
    image: luxurydab/nginx:latest
    environment:
      NGINX_PREDEFINED_TEMPLATE: default.conf.template
    ports:
      - "127.0.0.1:8080:80"
    volumes:
      - ./html:/usr/share/nginx/html:ro
```

Open [http://localhost:8080](http://localhost:8080). For static caching and CORS,
select `static.conf.template` instead; it uses `NGINX_SERVER_NAME=localhost` by
default.

### Symfony and PHP-FPM

Run this from a Symfony project directory with a `public/index.php`. NGINX and
PHP must see the application at the same container path.

```yaml
services:
  nginx:
    image: luxurydab/nginx:latest
    environment:
      NGINX_PREDEFINED_TEMPLATE: symfony.conf.template
      NGINX_SERVER_NAME: localhost
      NGINX_ROOT: /var/www/app/public
      PHP_HOST: php
    ports:
      - "127.0.0.1:8080:80"
    volumes:
      - .:/var/www/app:ro
    depends_on:
      - php

  php:
    image: php:8.5-fpm-alpine
    working_dir: /var/www/app
    volumes:
      - .:/var/www/app
```

### HTTPS static site

Obtain a certificate for `example.com` and place its full chain and private key
at `./certs/fullchain.pem` and `./certs/privkey.pem`. Put the site in `./html`.
Replace `example.com` with your hostname and point its DNS to this host.

```yaml
services:
  nginx:
    image: luxurydab/nginx:latest
    environment:
      NGINX_PREDEFINED_TEMPLATE: ssl_static.conf.template
      NGINX_SERVER_NAME: example.com
      PATH_TO_SSL_CERTIFICATE_FILE: /etc/nginx/certs/fullchain.pem
      PATH_TO_SSL_CERTIFICATE_KEY_FILE: /etc/nginx/certs/privkey.pem
    ports:
      - "80:80"
      - "443:443"
    volumes:
      - ./html:/usr/share/nginx/html:ro
      - ./certs:/etc/nginx/certs:ro
```

Visit `https://example.com`. HTTP requests redirect to HTTPS. This example does
not obtain or renew certificates; arrange renewal and reload NGINX after replacing
the files. Review the HSTS warning in [TLS](#tls) before deployment.

## Environment variables

Available variables depend on the selected template. Required values are noted
below; basic authentication and DH parameters are optional.

### General and template-specific variables

| Variable | Default | Description |
| --- | --- | --- |
| `NGINX_PREDEFINED_TEMPLATE` | unset | Filename of the predefined template to select, e.g. `php.conf.template`. It is copied to `/etc/nginx/templates` by default, then processed by the official envsubst hook. |
| `NGINX_PORT` | `80` | HTTP [listen](https://nginx.org/en/docs/http/ngx_http_core_module.html#listen) port inside the container, e.g. `8080`. Publish the corresponding container port. |
| `NGINX_SERVER_NAME` | `localhost` | NGINX [server_name](https://nginx.org/en/docs/http/ngx_http_core_module.html#server_name), e.g. `example.com`. The `default` template is a catch-all and does not use this variable. |
| `NGINX_ROOT` | `/usr/share/nginx/html` | NGINX document [root](https://nginx.org/en/docs/http/ngx_http_core_module.html#root), e.g. `/var/www/app/public`. |
| `PHP_HOST` | unset | Required PHP-FPM [upstream server](https://nginx.org/en/docs/http/ngx_http_upstream_module.html#server) hostname for PHP and framework templates, e.g. `php`. |
| `PHP_PORT` | `9000` | PHP-FPM upstream port, e.g. `9000`. |
| `NGINX_PROXY_PASS_URL` | unset | Required [proxy_pass](https://nginx.org/en/docs/http/ngx_http_proxy_module.html#proxy_pass) upstream URL for proxy templates, e.g. `http://app:8080`. |
| `NGINX_PROXY_CA_FILE` | `/etc/ssl/certs/ca-certificates.crt` | Trusted CA bundle for HTTPS upstreams. Mount a PEM bundle here for a private CA. |
| `NGINX_PROXY_TLS_NAME` | Upstream hostname (`$proxy_host`) | Expected certificate hostname and SNI name; override if the routing alias differs from the certificate name. |
| `NGINX_CORS_ORIGIN` | unset | One exact HTTP(S) origin for credentialed CORS, or `*` for public, noncredentialed access. |
| `NGINX_REDIRECT_CODE` | unset | Required [return](https://nginx.org/en/docs/http/ngx_http_rewrite_module.html#return) status code for the redirect template, e.g. `307`. |
| `NGINX_REDIRECT_DOMAIN` | unset | Required destination domain for the redirect template, e.g. `example.com`. |
| `NGINX_BASIC_AUTH_USER` | unset | Username for the generated basic-auth file, e.g. `username`. Requires `NGINX_BASIC_AUTH_PASSWORD`. |
| `NGINX_BASIC_AUTH_PASSWORD` | unset | Password for the generated basic-auth file. Requires `NGINX_BASIC_AUTH_USER`. |
| `NGINX_BASIC_AUTH_FILE` | `/etc/nginx/.htpasswd-users` | Path to the [basic-auth password file](https://nginx.org/en/docs/http/ngx_http_auth_basic_module.html#auth_basic_user_file), whether mounted or generated. |
| `NGINX_BASIC_AUTH_REQUIRED` | `0` | Set to `1` to require the password file even when using the default mount path. |

The redirect target is `$scheme://<domain><request-uri>`. Proxy templates forward
`X-Forwarded-Proto` from NGINX's own connection scheme; customize forwarding when
TLS is terminated by an external proxy.

### Basic authentication

For protected sites, set `NGINX_BASIC_AUTH_REQUIRED=1` and mount a readable
htpasswd file, explicitly set `NGINX_BASIC_AUTH_FILE` to the mounted path, or supply both
`NGINX_BASIC_AUTH_USER` and `NGINX_BASIC_AUTH_PASSWORD` to generate it.
Supplying only one credential or requesting a missing file fails startup.
SPA, proxy, PHP and framework templates (including TLS and CORS variants)
also recognize an existing file at the default path on startup. A default-path
mount alone cannot signal intent if it is missing; use the required flag.
Once enabled, losing the file does not disable authentication.
Default, static and redirect templates do not support Basic authentication. Credentials
passed as environment variables remain visible to privileged container
inspectors; use a mounted file if that is unsuitable.

### TLS

| Variable | Default | Description |
| --- | --- | --- |
| `NGINX_SSL_PORT` | `443` | HTTPS [listen](https://nginx.org/en/docs/http/ngx_http_core_module.html#listen) port inside the container. Numeric ports and forms such as `443 ssl http2` or `443 ssl` are accepted. |
| `PATH_TO_SSL_CERTIFICATE_FILE` | unset | Required readable [certificate](https://nginx.org/en/docs/http/ngx_http_ssl_module.html#ssl_certificate) file, e.g. `/etc/letsencrypt/live/example.com/fullchain.pem`. |
| `PATH_TO_SSL_CERTIFICATE_KEY_FILE` | unset | Required readable [private key](https://nginx.org/en/docs/http/ngx_http_ssl_module.html#ssl_certificate_key) file, e.g. `/etc/letsencrypt/live/example.com/privkey.pem`. |
| `PATH_TO_SSL_DHPARAM_FILE` | unset | Optional readable [DH parameters](https://nginx.org/en/docs/http/ngx_http_ssl_module.html#ssl_dhparam) file, e.g. `/etc/nginx/ssl/dhparam.pem`. |
| `NGINX_HTTPS_AUTHORITY` | server name and, for a non-443 TLS port, that port | Host and optional port used in HTTP-to-HTTPS redirects, e.g. `example.com:8443`. |

TLS 1.2/1.3 and HTTP/2 are enabled. Set `NGINX_HTTPS_AUTHORITY` explicitly when
the external hostname or published port differs. HSTS includes
`includeSubDomains; preload`: use TLS on every subdomain and understand preload
consequences before deployment.

## Custom templates

Mount custom templates in `/etc/nginx/templates` for the official envsubst hook,
or mount a selected filename under `/etc/nginx/predefined_templates`. The official
`NGINX_ENVSUBST_TEMPLATE_DIR`, `NGINX_ENVSUBST_TEMPLATE_SUFFIX`,
`NGINX_ENVSUBST_OUTPUT_DIR`, `NGINX_ENVSUBST_FILTER` and stream controls are
honored. A filter must include variables required by the selected template.
Avoid defining environment variables named like NGINX runtime variables.
Custom templates are responsible for validating their own required variables.

## Inspecting the image

```sh
docker run --rm luxurydab/nginx:latest nginx -V
docker run --rm luxurydab/nginx:latest ls /etc/nginx/modules
```
