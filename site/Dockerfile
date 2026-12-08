# lineup-agent.tech: the pages site/build.py writes, served by nginx as an unprivileged user.
# Built from the repository's root (site/compose.yml sets the context), so the docs it renders
# are the checkout's: rebuild after a change to README.md, docs/ or site/ (docs/site.md).
FROM python:3.13-alpine AS build
WORKDIR /repo
COPY site/requirements.txt site/requirements.txt
RUN pip install --no-cache-dir --require-hashes --only-binary=:all: -r site/requirements.txt
COPY src/lineup_agent/link_host.py src/lineup_agent/link_host.py
COPY README.md CONTRIBUTING.md SECURITY.md ./
COPY docs docs
COPY deploy/cloud-init.yaml deploy/cloud-init.yaml
COPY site/build.py site/docsite.py site/
COPY site/src site/src
ARG LINEUP_SITE_URL
ARG LINEUP_SITE_APP_IDS
ARG LINEUP_SITE_APP_STORE_ID
ARG LINEUP_SITE_REPO_URL
ARG LINEUP_SITE_GITHUB_SPONSORS
ARG LINEUP_SITE_BUY_ME_A_COFFEE
ARG LINEUP_SITE_HOSTINGER_REFERRAL
ARG LINEUP_SITE_HOSTINGER_COMPOSE_URL
RUN python3 site/build.py --out /out

FROM nginxinc/nginx-unprivileged:stable-alpine
COPY site/nginx.conf /etc/nginx/nginx.conf
COPY site/site-headers.conf /etc/nginx/site-headers.conf
COPY --from=build /out /usr/share/nginx/html
EXPOSE 8080
