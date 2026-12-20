ARG NGINX_IMAGE=nginx:stable-alpine
FROM ${NGINX_IMAGE}

RUN apk upgrade --no-cache busybox busybox-binsh ssl_client zlib \
    && apk add --no-cache apache2-utils \
    && nginx -v 2>&1 | sed 's@.*nginx/@@' | awk -F . '{ if ($1 < 1 || ($1 == 1 && ($2 < 29 || ($2 == 29 && $3 < 3)))) exit 1 }' \
    && sed '/^[[:space:]]*fastcgi_param[[:space:]]\+SCRIPT_NAME[[:space:]]/d; /^[[:space:]]*fastcgi_param[[:space:]]\+REQUEST_URI[[:space:]]/d' /etc/nginx/fastcgi_params > /etc/nginx/fastcgi_params_no_script
COPY configs/general/ /etc/nginx/
COPY --chmod=755 docker-entrypoint.d/ /docker-entrypoint.d/
RUN nginx -t
