#!/bin/sh
set -eu

image="${1:?Usage: tests/smoke.sh IMAGE}"
root="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
container=""
backend=""
network=""
cleanup() {
    if [ -n "$container" ]; then docker rm -f "$container" >/dev/null 2>&1 || true; fi
    if [ -n "$backend" ]; then docker rm -f "$backend" >/dev/null 2>&1 || true; fi
    if [ -n "$network" ]; then docker network rm "$network" >/dev/null 2>&1 || true; fi
    rm -rf "$tmp"
}
trap cleanup EXIT HUP INT TERM
fail() { echo "FAIL: $*" >&2; exit 1; }

openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj /CN=localhost \
    -keyout "$tmp/key.pem" -out "$tmp/cert.pem" > /dev/null 2>&1
openssl genpkey -genparam -algorithm DH -pkeyopt group:ffdhe2048 -out "$tmp/dh.pem" > /dev/null 2>&1
mkdir "$tmp/www"
printf 'SPA INDEX\n' > "$tmp/www/index.html"
printf 'ASSET\n' > "$tmp/www/test.css"
cp "$root/tests/fixtures/index.php" "$tmp/www/index.php"
chmod 755 "$tmp"

docker run --rm "$image" nginx -V >"$tmp/version" 2>&1
grep -q -- '--with-http_v2_module' "$tmp/version" || fail "HTTP/2 unavailable"
if grep -E 'headers.more|nchan' "$tmp/version"; then fail "unexpected third-party module"; fi

count=0
for template in "$root"/configs/general/predefined_templates/*.template; do
    name="$(basename "$template")"
    count=$((count + 1))
    if ! docker run --rm \
        -v "$tmp:/test:ro" \
        -e NGINX_PREDEFINED_TEMPLATE="$name" \
        -e PHP_HOST=127.0.0.1 \
        -e NGINX_PROXY_PASS_URL=http://127.0.0.1:8080 \
        -e NGINX_REDIRECT_DOMAIN=example.org -e NGINX_REDIRECT_CODE=302 \
        -e PATH_TO_SSL_CERTIFICATE_FILE=/test/cert.pem \
        -e PATH_TO_SSL_CERTIFICATE_KEY_FILE=/test/key.pem \
        "$image" nginx -g 'daemon off;' -t >"$tmp/log" 2>&1; then
        cat "$tmp/log" >&2
        fail "$name did not validate"
    fi
    if grep -i 'http2.*deprecated' "$tmp/log"; then fail "$name uses deprecated HTTP/2 syntax"; fi
done
[ "$count" = 24 ] || fail "expected 24 templates, got $count"

expect_failure() {
    if docker run --rm "$@" "$image" nginx -g 'daemon off;' -t >"$tmp/log" 2>&1; then
        fail "expected startup failure for $*"
    fi
    grep -q 'nginx configuration:' "$tmp/log" || { cat "$tmp/log" >&2; fail "missing actionable error"; }
}
expect_failure -e NGINX_PREDEFINED_TEMPLATE=missing.conf.template
expect_failure -e NGINX_PREDEFINED_TEMPLATE=default.conf.template -e NGINX_ENVSUBST_TEMPLATE_SUFFIX=.tmpl
expect_failure -e NGINX_PREDEFINED_TEMPLATE=php.conf.template
expect_failure -e NGINX_PREDEFINED_TEMPLATE=proxy.conf.template
expect_failure -e NGINX_PREDEFINED_TEMPLATE=redirect.conf.template
expect_failure -e NGINX_PREDEFINED_TEMPLATE=ssl_static.conf.template
expect_failure -e NGINX_BASIC_AUTH_USER=only-user
expect_failure -e NGINX_PREDEFINED_TEMPLATE=spa.conf.template -e NGINX_BASIC_AUTH_REQUIRED=1
expect_failure -e NGINX_PREDEFINED_TEMPLATE=spa.conf.template -e NGINX_BASIC_AUTH_FILE=/missing
expect_failure -e NGINX_CORS_ORIGIN=https://example.test/path
expect_failure -v "$tmp:/test:ro" -e NGINX_PREDEFINED_TEMPLATE=ssl_static.conf.template \
    -e PATH_TO_SSL_CERTIFICATE_FILE=/test/cert.pem -e PATH_TO_SSL_CERTIFICATE_KEY_FILE=/test/key.pem \
    -e NGINX_SSL_PORT='443 ssl bogus'

start() {
    container="$(docker run -d -p 127.0.0.1::80 "$@" "$image")"
    port="$(docker port "$container" 80/tcp | sed 's/.*://')"
    ready=0
    for i in 1 2 3 4 5 6 7 8 9 10; do
        if curl -sS -H 'Host: localhost' -o /dev/null "http://127.0.0.1:$port/" 2>/dev/null; then ready=1; break; fi
        sleep 1
    done
    if [ "$ready" != 1 ]; then docker logs "$container" >&2; fail "server did not become ready"; fi
}
stop() { docker rm -f "$container" >/dev/null; container=""; }

start -e NGINX_PREDEFINED_TEMPLATE=spa.conf.template -v "$tmp/www:/usr/share/nginx/html:ro" \
    -e NGINX_CORS_ORIGIN=https://example.test \
    -e NGINX_BASIC_AUTH_USER=test -e NGINX_BASIC_AUTH_PASSWORD=secret
[ "$(curl -s -o /dev/null -w '%{http_code}' -H 'Host: localhost' -H 'Origin: https://example.test' "http://127.0.0.1:$port/")" = 401 ] || fail "basic auth denial"
curl -sS -H 'Host: localhost' -H 'Origin: https://example.test' -D "$tmp/headers" -o /dev/null "http://127.0.0.1:$port/"
[ "$(grep -ic '^Access-Control-Allow-Origin:' "$tmp/headers")" = 1 ] || fail "CORS on auth failure"
curl -sS -H 'Host: localhost' -u test:secret "http://127.0.0.1:$port/client/route" | grep -q 'SPA INDEX' || fail "SPA fallback"
curl -sS -H 'Host: localhost' -u test:secret -D "$tmp/headers" -o /dev/null -H 'Origin: https://example.test' "http://127.0.0.1:$port/test.css"
[ "$(grep -ic '^Access-Control-Allow-Origin:' "$tmp/headers")" = 1 ] || fail "CORS header count"
grep -qi '^Vary:.*Origin' "$tmp/headers" || fail "missing Vary: Origin"
grep -qi '^Access-Control-Allow-Origin: https://example\.test[[:space:]]*$' "$tmp/headers" || fail "configured CORS origin"
grep -qi '^Access-Control-Allow-Credentials: true' "$tmp/headers" || fail "credentialed origin"
grep -qi '^Cache-Control:.*public' "$tmp/headers" || fail "public SPA asset cache"
for origin in https://example.test.other null ''; do
    curl -H 'Host: localhost' -fsS -u test:secret -D "$tmp/headers" -o /dev/null -H "Origin: $origin" "http://127.0.0.1:$port/test.css"
    if grep -qi '^Access-Control-Allow-' "$tmp/headers"; then fail "unexpected CORS permission"; fi
done
[ "$(curl -s -H 'Host: localhost' -u test:secret -o /dev/null -w '%{http_code}' "http://127.0.0.1:$port/missing.css")" = 404 ] || fail "missing asset should be 404"
docker restart "$container" >/dev/null
port="$(docker port "$container" 80/tcp | sed 's/.*://')"
ready=0
for i in 1 2 3 4 5 6 7 8 9 10; do
    if curl -sS -H 'Host: localhost' -u test:secret "http://127.0.0.1:$port/" 2>/dev/null | grep -q 'SPA INDEX'; then ready=1; break; fi
    sleep 1
done
[ "$ready" = 1 ] || { docker logs "$container" >&2; fail "built-in template repeat startup"; }
docker exec "$container" rm /etc/nginx/.htpasswd-users
[ "$(curl -H 'Host: localhost' -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$port/")" = 401 ] || fail "auth disabled after file removal"
stop

docker run --rm --entrypoint htpasswd "$image" -nb mounted secret > "$tmp/htpasswd"
chmod 644 "$tmp/htpasswd"
start -e NGINX_PREDEFINED_TEMPLATE=spa.conf.template -v "$tmp/htpasswd:/etc/nginx/.htpasswd-users:ro" \
    -v "$tmp/www:/usr/share/nginx/html:ro"
[ "$(curl -s -H 'Host: localhost' -o /dev/null -w '%{http_code}' "http://127.0.0.1:$port/")" = 401 ] || fail "mounted htpasswd denial"
curl -sS -H 'Host: localhost' -u mounted:secret "http://127.0.0.1:$port/" | grep -q 'SPA INDEX' || fail "mounted htpasswd success"
curl -H 'Host: localhost' -fsS -u mounted:secret -H 'Origin: https://example.test' -D "$tmp/headers" -o /dev/null "http://127.0.0.1:$port/"
if grep -qi '^Access-Control-Allow-' "$tmp/headers"; then fail "unexpected default CORS"; fi
stop

start -e NGINX_PREDEFINED_TEMPLATE=default.conf.template -v "$tmp/www:/usr/share/nginx/html:ro"
curl -H 'Host: localhost' -sS "http://127.0.0.1:$port/" | grep -q 'SPA INDEX' || fail "default template"
stop

printf 'server { listen 80; server_name localhost; location / { return 200 "${CUSTOM_VALUE} $uri"; } }\n' > "$tmp/custom.conf.template"
start -v "$tmp/custom.conf.template:/etc/nginx/templates/custom.conf.template:ro" \
    -e CUSTOM_VALUE=custom -e NGINX_ENVSUBST_FILTER='^(CUSTOM_VALUE)$'
curl -sS -H 'Host: localhost' "http://127.0.0.1:$port/path" | grep -q 'custom /path' || fail "custom template or runtime variable"
docker restart "$container" >/dev/null
port="$(docker port "$container" 80/tcp | sed 's/.*://')"
ready=0
for i in 1 2 3 4 5 6 7 8 9 10; do
    if curl -sS -H 'Host: localhost' "http://127.0.0.1:$port/path" >"$tmp/body" 2>/dev/null && grep -q 'custom /path' "$tmp/body"; then
        ready=1
        break
    fi
    sleep 1
done
if [ "$ready" != 1 ]; then docker logs "$container" >&2; fail "repeat startup"; fi
stop

for tls_port in '8443' '8443 ssl http2'; do
    dhparam=""
    [ "$tls_port" = '8443' ] || dhparam=/test/dh.pem
    start -p 127.0.0.1::8443 -v "$tmp:/test:ro" \
        -v "$tmp/www:/usr/share/nginx/html:ro" \
        -e NGINX_PREDEFINED_TEMPLATE=ssl_static.conf.template \
        -e 'NGINX_CORS_ORIGIN=*' \
        -e "NGINX_SSL_PORT=$tls_port" \
        -e PATH_TO_SSL_CERTIFICATE_FILE=/test/cert.pem \
        -e PATH_TO_SSL_CERTIFICATE_KEY_FILE=/test/key.pem \
        -e "PATH_TO_SSL_DHPARAM_FILE=$dhparam"
    secure_port="$(docker port "$container" 8443/tcp | sed 's/.*://')"
    curl -sS -H 'Host: localhost' -D "$tmp/headers" -o /dev/null "http://127.0.0.1:$port/path"
    grep -qi '^Location: https://localhost:8443/path' "$tmp/headers" || fail "HTTPS redirect authority"
    curl -ksS -H 'Host: localhost' -H 'Origin: https://example.test' -D "$tmp/headers" -o /dev/null "https://127.0.0.1:$secure_port/test.css"
    grep -qi '^Strict-Transport-Security:' "$tmp/headers" || fail "HSTS inheritance"
    [ "$(grep -ic '^Access-Control-Allow-Origin:' "$tmp/headers")" = 1 ] || fail "TLS CORS inheritance"
    grep -qi '^Access-Control-Allow-Origin: \*[[:space:]]*$' "$tmp/headers" || fail "public wildcard origin"
    if grep -qi '^Access-Control-Allow-Credentials:' "$tmp/headers"; then fail "credentialed wildcard"; fi
    for protocol in tls1_2 tls1_3; do
        if ! echo | openssl s_client -connect "127.0.0.1:$secure_port" "-$protocol" -alpn h2 >"$tmp/tls" 2>&1; then
            fail "$protocol handshake"
        fi
        grep -q 'ALPN protocol: h2' "$tmp/tls" || fail "HTTP/2 ALPN"
    done
    stop
done

network="nginx-smoke-$(basename "$tmp")-$$"
docker network create "$network" >/dev/null
backend="$(docker run -d --network "$network" --network-alias php -v "$tmp/www:/app:ro" php:8.4-fpm-alpine)"
start --network "$network" -v "$tmp/www:/app:ro" -e NGINX_ROOT=/app \
    -e NGINX_CORS_ORIGIN=https://example.test \
    -e NGINX_PREDEFINED_TEMPLATE=php_cors.conf.template -e PHP_HOST=php
for i in 1 2 3 4 5 6 7 8 9 10; do
    [ "$(curl -s -H 'Host: localhost' -o /dev/null -w '%{http_code}' "http://127.0.0.1:$port/index.php")" = 200 ] && break
    sleep 1
done
curl -sS -H 'Host: localhost' -H 'Origin: https://example.test' -D "$tmp/headers" \
    "http://127.0.0.1:$port/index.php/extra?hello=world" > "$tmp/body"
grep -q '"script_filename":"\\/app\\/index.php"' "$tmp/body" || fail "FastCGI script filename"
grep -q '"script_name":"\\/index.php"' "$tmp/body" || fail "FastCGI script name"
grep -q '"path_info":"\\/extra"' "$tmp/body" || fail "FastCGI path info"
grep -q '"query_string":"hello=world"' "$tmp/body" || fail "FastCGI query"
grep -q '"request_uri":"\\/extra?hello=world"' "$tmp/body" || fail "FastCGI request URI"
[ "$(grep -ic '^Access-Control-Allow-Origin:' "$tmp/headers")" = 1 ] || fail "duplicate upstream CORS"
curl -H 'Host: localhost' -sS -X OPTIONS -H 'Origin: https://unlisted.test' -D "$tmp/headers" -o /dev/null "http://127.0.0.1:$port/index.php"
if grep -qi '^Access-Control-Allow-' "$tmp/headers"; then fail "unexpected upstream CORS permission"; fi
status="$(curl -s -H 'Host: localhost' -H 'Origin: https://example.test' -D "$tmp/headers" -o /dev/null -w '%{http_code}' "http://127.0.0.1:$port/missing.php")"
[ "$status" = 404 ] || fail "missing PHP script"
[ "$(grep -ic '^Access-Control-Allow-Origin:' "$tmp/headers")" = 1 ] || fail "CORS on missing script"
stop
mkdir "$tmp/www/.private"
cp "$tmp/www/test.css" "$tmp/www/.private/test.css"
for framework in laravel symfony yii; do
    start --network "$network" -v "$tmp/www:/app:ro" -e NGINX_ROOT=/app \
        -e "NGINX_PREDEFINED_TEMPLATE=$framework.conf.template" -e PHP_HOST=php
    curl -sS -H 'Host: localhost' -D "$tmp/headers" "http://127.0.0.1:$port/route?hello=world" > "$tmp/body"
    grep -q '"script_filename":"\\/app\\/index.php"' "$tmp/body" || fail "$framework front controller"
    grep -q '"query_string":"hello=world"' "$tmp/body" || fail "$framework query"
    grep -qi '^Access-Control-Allow-Origin: https://upstream.invalid' "$tmp/headers" || fail "$framework upstream CORS unexpectedly hidden"
    if [ "$framework" = yii ]; then
        [ "$(curl -H 'Host: localhost' -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$port/.private/test.css")" = 403 ] || fail "Yii hidden asset"
        curl -H 'Host: localhost' -fsS "http://127.0.0.1:$port/test.css" | grep -q ASSET || fail "Yii public asset"
    fi
    stop
done
start --network "$network" -v "$tmp/www:/app:ro" -e NGINX_ROOT=/app \
    -e NGINX_CORS_ORIGIN=https://example.test \
    -e NGINX_PREDEFINED_TEMPLATE=php_cors.conf.template -e PHP_HOST=php -e PHP_PORT=1
status="$(curl -s -H 'Host: localhost' -H 'Origin: https://example.test' -D "$tmp/headers" -o /dev/null -w '%{http_code}' "http://127.0.0.1:$port/index.php")"
[ "$status" = 502 ] || { docker logs "$container" >&2; fail "expected upstream failure, got $status"; }
[ "$(grep -ic '^Access-Control-Allow-Origin:' "$tmp/headers")" = 1 ] || fail "CORS on upstream failure"
stop
docker rm -f "$backend" >/dev/null
backend="$(docker run -d --network "$network" --network-alias backend \
    -v "$root/tests/fixtures/backend.js:/backend.js:ro" node:24-alpine node /backend.js)"
start --network "$network" --network-alias frontend -e NGINX_PREDEFINED_TEMPLATE=proxy.conf.template \
    -e NGINX_PROXY_PASS_URL=http://backend:8080
for i in 1 2 3 4 5 6 7 8 9 10; do
    [ "$(curl -s -H 'Host: localhost' -o /dev/null -w '%{http_code}' "http://127.0.0.1:$port/")" = 200 ] && break
    sleep 1
done
curl -sS -H 'Host: localhost' "http://127.0.0.1:$port/" > "$tmp/body"
grep -q '"connection":"close"' "$tmp/body" || fail "plain proxy connection header"
grep -q '"forwardedProto":"http"' "$tmp/body" || fail "forwarded scheme"
docker run --rm --network "$network" -v "$root/tests/fixtures/websocket.js:/client.js:ro" \
    node:24-alpine node /client.js || fail "WebSocket upgrade and frame"
stop
docker rm -f "$backend" >/dev/null
backend="$(docker run -d --network "$network" --network-alias tlsbackend -v "$tmp:/test:ro" \
    -e NGINX_PREDEFINED_TEMPLATE=ssl_static.conf.template -e NGINX_ROOT=/test/www \
    -e PATH_TO_SSL_CERTIFICATE_FILE=/test/cert.pem -e PATH_TO_SSL_CERTIFICATE_KEY_FILE=/test/key.pem "$image")"
for trust in verified wrong-name untrusted; do
    set -- --network "$network" -e NGINX_PREDEFINED_TEMPLATE=proxy.conf.template -e NGINX_PROXY_PASS_URL=https://tlsbackend
    if [ "$trust" != untrusted ]; then set -- "$@" -v "$tmp/cert.pem:/test-ca.pem:ro" -e NGINX_PROXY_CA_FILE=/test-ca.pem; fi
    if [ "$trust" != wrong-name ]; then set -- "$@" -e NGINX_PROXY_TLS_NAME=localhost; fi
    start "$@"
    if [ "$trust" = verified ]; then
        curl -H 'Host: localhost' -fsS "http://127.0.0.1:$port/test.css" | grep -q ASSET || fail "trusted HTTPS upstream"
    else
        [ "$(curl -H 'Host: localhost' -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$port/test.css")" = 502 ] || fail "accepted $trust HTTPS upstream"
    fi
    stop
done
docker rm -f "$backend" >/dev/null
backend=""

container="$(docker run -d -p 127.0.0.1::80 "$image")"
port="$(docker port "$container" 80/tcp | sed 's/.*://')"
closed=0
for i in 1 2 3 4 5 6 7 8 9 10; do
    code=0
    curl -sS "http://127.0.0.1:$port/" >"$tmp/response" 2>/dev/null || code=$?
    case "$code" in 52|56) closed=1; break ;; 7) sleep 1 ;; *) fail "fallback request returned curl status $code" ;; esac
done
[ "$closed" = 1 ] || fail "fallback did not close connection"
stop

echo "PASS: $image ($count templates)"
