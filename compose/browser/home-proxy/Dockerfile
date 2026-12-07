FROM alpine:3.20
RUN apk add --no-cache tinyproxy iproute2 iptables ip6tables
COPY start.sh /start.sh
ENTRYPOINT ["/bin/sh", "/start.sh"]
