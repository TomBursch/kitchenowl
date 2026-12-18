# Migrating from Older Versions

## v0.9.0

The default port of the frontend container (`tombursch/kitchenowl-web`) changed from `80` to `8080` to match the all-in-one image (see [#1241](https://github.com/TomBursch/kitchenowl/pull/1241)).

- If you use the **multiservice setup**, update your Docker port mapping (e.g. from `"80:80"` to `"80:8080"`) and any reverse proxy upstream pointing directly at the frontend container (e.g. `front:80` → `front:8080`).
- If you use the **all-in-one image** (`tombursch/kitchenowl`), no changes are needed as it already listens on port `8080`.

## v0.6.16

For OIDC users, the mobile redirect URI changed from `kitchenowl:///signin/redirect` to `kitchenowl:/signin/redirect` (see [#644](https://github.com/TomBursch/kitchenowl/issues/644) for details). If your OIDC provider requires the triple-slash format, see [Alternate mobile redirect URI](oidc.md#alternate-mobile-redirect-uri).

## v0.5.0

The frontend container is no longer required: `tombursch/kitchenowl:latest` is now an all-in-one container that hosts both the web application and backend. Take a look at the [installation instructions](index.md) if you want to switch your setup.

Existing setups don't need to be adapted—they will continue to work. A dedicated `tombursch/kitchenowl-backend:latest` image is now available specifically for split setups.

## v0.4.9

The frontend is now required, and the option to use the backend as a standalone HTTP server was removed.

## v0.3.3

Starting from version 0.3.3, `tombursch/kitchenowl-web:latest` ignores the `front_url` environment variable, and in most cases it is not needed in `tombursch/kitchenowl:latest`.

## v0.0.33

Starting from version 0.0.33, the frontend routes requests to the backend, so only one port has to be accessible.
