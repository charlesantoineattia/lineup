# lineup-agent.tech: the pages site/build.py writes, served by nginx as an unprivileged user.
# Built from the repository's root (site/compose.yml sets the context).
FROM python:3.13-alpine AS build
WORKDIR /repo
COPY src/intelligent_home_agent/link_host.py src/intelligent_home_agent/link_host.py
COPY site/build.py site/build.py
COPY site/src site/src
ARG LINEUP_SITE_URL
ARG LINEUP_SITE_APP_IDS
ARG LINEUP_SITE_APP_STORE_ID
ARG LINEUP_SITE_REPO_URL
ARG LINEUP_SITE_DOCS_URL
ARG LINEUP_SITE_GITHUB_SPONSORS
ARG LINEUP_SITE_BUY_ME_A_COFFEE
RUN python3 site/build.py --out /out

FROM nginxinc/nginx-unprivileged:stable-alpine
COPY site/nginx.conf /etc/nginx/nginx.conf
COPY site/site-headers.conf /etc/nginx/site-headers.conf
COPY --from=build /out /usr/share/nginx/html
EXPOSE 8080
