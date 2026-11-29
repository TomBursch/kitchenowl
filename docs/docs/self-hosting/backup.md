# Backup & Restore

A complete KitchenOwl backup consists of two parts:

1. **Database** — either the SQLite file (`STORAGE_PATH/database.db`, default `/data/database.db`) or your PostgreSQL database.
2. **Uploaded files** — recipe, item, and profile images stored in `STORAGE_PATH/upload` (default `/data/upload`).

## SQLite (Default)

When using the default SQLite database, everything lives inside the `/data` volume (`kitchenowl_data`).

### Backing up

To guarantee a consistent SQLite snapshot, stop the backend container briefly before archiving the volume:

```bash
docker compose stop back
docker run --rm \
  -v kitchenowl_data:/data:ro \
  -v "$(pwd)":/backup \
  alpine tar czf /backup/kitchenowl-backup-$(date +%F).tar.gz -C /data .
docker compose start back
```

### Restoring

```bash
docker compose stop back
docker run --rm \
  -v kitchenowl_data:/data \
  -v "$(pwd)":/backup:ro \
  alpine sh -c "rm -rf /data/* && tar xzf /backup/kitchenowl-backup-YYYY-MM-DD.tar.gz -C /data"
docker compose start back
```

## PostgreSQL

When using PostgreSQL, back up the database with `pg_dump` and archive the `/data/upload` directory from your KitchenOwl volume.

### Backing up

```bash
# Dump the PostgreSQL database
docker compose exec -T db pg_dump -U kitchenowl kitchenowl > kitchenowl-db-$(date +%F).sql

# Archive uploaded images
docker run --rm \
  -v kitchenowl_data:/data:ro \
  -v "$(pwd)":/backup \
  alpine tar czf /backup/kitchenowl-uploads-$(date +%F).tar.gz -C /data upload
```

### Restoring

```bash
docker compose stop back

# Restore the PostgreSQL database
cat kitchenowl-db-YYYY-MM-DD.sql | docker compose exec -T db psql -U kitchenowl kitchenowl

# Restore uploaded images
docker run --rm \
  -v kitchenowl_data:/data \
  -v "$(pwd)":/backup:ro \
  alpine tar xzf /backup/kitchenowl-uploads-YYYY-MM-DD.tar.gz -C /data

docker compose start back
```

!!! tip "Keep your `JWT_SECRET_KEY`"
    Your `JWT_SECRET_KEY` is stored in your environment/compose configuration rather than `/data`. If you restore onto a new server with a different `JWT_SECRET_KEY`, existing users will simply need to log in again.
