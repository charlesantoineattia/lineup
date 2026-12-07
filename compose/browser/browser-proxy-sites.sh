#!/bin/sh
# Run before the filtering proxy starts (the browser-proxy-sites service, compose/browser.yml;
# docs/browser.md): writes what Squid reads about the sites that refuse a server.
# - vpn-sites.txt: BROWSER_VPN_SITES, reached through the VPN from the shared window;
# - home-sites.txt: BROWSER_HOME_SITES, reached through your home connection;
#   both comma-separated in the settings, one per line here, each with its subdomains (a
#   leading dot). Empty: an empty list, and nothing goes that way.
# - home-peer.conf: the home connection's proxy (BROWSER_HOME_PROXY, http://host:port) as
#   Squid's parent for the home sites, or nothing when it is unset.
#
# A non-empty list also carries the bot check's own domains (BOT_CHECK_SITES): DataDome
# serves its check and collects the browser's signals from them, compares the address they
# see with the site's, and blocks a visitor seen from two. Squid sends a domain in both
# lists through the home connection.
set -eu

BOT_CHECK_SITES="${BOT_CHECK_SITES-captcha-delivery.com,datadome.co}"
OUT="${SITES_DIR:-/sites}"

write_list() {
  sites="$1"
  if [ -n "$(printf '%s' "$sites" | tr -d ', ')" ]; then
    sites="$sites,$BOT_CHECK_SITES"
  fi
  printf '%s\n' "$sites" | tr ', ' '\n\n' | sed -e '/^$/d' -e 's/^\.*/./' > "$2.tmp"
  mv "$2.tmp" "$2"
  chmod 644 "$2"
}

write_peer() {
  proxy="${BROWSER_HOME_PROXY:-}"
  : > "$1.tmp"
  if [ -n "$proxy" ]; then
    address=${proxy#*://}
    address=${address%%/*}
    host=${address%:*}
    port=${address##*:}
    case "$port" in
      '' | *[!0-9]*)
        echo "browser-proxy-sites: BROWSER_HOME_PROXY ($proxy) must be http://host:port" >&2
        exit 1
        ;;
    esac
    printf '%s\n' \
      "cache_peer $host parent $port 0 no-query no-digest name=home connect-timeout=15" \
      "cache_peer_access home deny abroad" \
      "cache_peer_access home allow home_sites" \
      "cache_peer_access home deny all" > "$1.tmp"
  fi
  mv "$1.tmp" "$1"
  chmod 644 "$1"
}

write_list "${BROWSER_VPN_SITES:-}" "$OUT/vpn-sites.txt"
write_list "${BROWSER_HOME_SITES:-}" "$OUT/home-sites.txt"
write_peer "$OUT/home-peer.conf"
