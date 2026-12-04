# Getting Started

There are multiple ways you can install the KitchenOwl server.

## Official Installation

The official installation method is using [Docker](https://docs.docker.com/engine/install/) and [Docker Compose](https://docs.docker.com/compose/).

For most self-hosters, the **All-in-one** container (`tombursch/kitchenowl`) is the simplest option. Choose the **Multiservice** setup if you want to separate frontend and backend containers or scale them independently.

=== "Docker Compose (All-in-one)"
    1. Download [docker-compose-single.yml](https://github.com/TomBursch/kitchenowl/blob/main/docker-compose-single.yml) as `docker-compose.yml`:
    ```yml
    services:
      back:
        image: tombursch/kitchenowl:latest
        restart: unless-stopped
        ports:
          - "80:8080"
        environment:
          JWT_SECRET_KEY: PLEASE_CHANGE_ME
        volumes:
          - kitchenowl_data:/data

    volumes:
      kitchenowl_data:
    ```
    2. Replace `PLEASE_CHANGE_ME` with a strong random secret (e.g. `openssl rand -hex 32`)
    3. If you want to use PostgreSQL, OIDC, AI features, or other settings, take a look at the [advanced configuration](advanced.md)
    4. Run `docker compose up -d`

=== "Docker Compose (Multiservice)"
    1. Download [docker-compose.yml](https://github.com/TomBursch/kitchenowl/blob/main/docker-compose.yml):
    ```yml
    services:
      front:
        image: tombursch/kitchenowl-web:latest
        restart: unless-stopped
        # environment:
        #   BACK_URL: back:5000 # Change this if you rename the containers
        ports:
          - "80:8080"
        depends_on:
          - back
      back:
        image: tombursch/kitchenowl-backend:latest
        restart: unless-stopped
        environment:
          JWT_SECRET_KEY: PLEASE_CHANGE_ME
        volumes:
          - kitchenowl_data:/data

    volumes:
      kitchenowl_data:
    ```
    2. Replace `PLEASE_CHANGE_ME` with a strong random secret (e.g. `openssl rand -hex 32`)
    3. If you want to use PostgreSQL, change the container names, or set other options, take a look at the [advanced configuration](advanced.md)
    4. Run `docker compose up -d`

=== "Docker CLI (All-in-one)"
    1. Create a volume:
    ```bash
    docker volume create kitchenowl_data
    ```
    2. Start the container (replace `PLEASE_CHANGE_ME` with a strong random secret):
    ```bash
    docker run -d -p 8080:8080 -e "JWT_SECRET_KEY=PLEASE_CHANGE_ME" -v kitchenowl_data:/data tombursch/kitchenowl:latest
    ```

!!! danger "Important"
    We recommend running KitchenOwl behind a reverse proxy with HTTPS (e.g. [nginx](https://nginx.org/en/docs/http/configuring_https_servers.html), [Caddy](https://caddyserver.com/), or [Traefik](https://doc.traefik.io/traefik/)). Some [example configurations have been contributed](reverse-proxy.md).

    It is also important that you have HTTP Strict Transport Security enabled and the proper headers applied to your responses or you could be subject to a JavaScript hijack.

    Please see:

    - [MDN: Strict-Transport-Security](https://developer.mozilla.org/en-US/docs/Web/HTTP/Headers/Strict-Transport-Security)
    - [HTTP Security Headers](https://www.netsparker.com/blog/web-security/http-security-headers/)

    Make sure the reverse proxy supports WebSockets. Without WebSockets some API requests and real-time updates might be noticeably slower.

## Updating KitchenOwl

To upgrade a Docker Compose stack, run:

```bash
docker compose pull
docker compose up -d
```

Before major upgrades, consider creating a [backup](backup.md) and checking the [migration notes](migration.md).

## Community Installation Methods

Here is a list of community-maintained install methods:

- Unraid ([Source](https://codeberg.org/HanSolo97/unraid-templates) AGPL-3.0)
- [Cosmos](https://cosmos-cloud.io/proxy#cosmos-ui/market-listing/cosmos-cloud/KitchenOwl) ([Source](https://github.com/azukaar/cosmos-servapps-official/tree/master/servapps/Kitchenowl) AGPL-3.0)
- TrueNAS SCALE ([Source](https://github.com/truecharts/charts/tree/master/charts/stable/kitchenowl) BSD-3-Clause)
- NixOS ([Source](https://cyberchaos.dev/kloenk/nix/) AGPL-3.0)
- [Deploy KitchenOwl on Weeny Cloud](https://weeny.cloud/deploy/kitchenowl) uses the all-in-one container with private HTTPS and a persistent `/data` mount. See the [setup and backup guide](https://weeny.cloud/recipes/kitchenowl).
