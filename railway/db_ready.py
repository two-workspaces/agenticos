# Exits 0 when the database is at the newest migration this image carries, 1 otherwise. Read
# only: `agenticos db current` goes through Alembic's migration context, which creates the
# version table when it is missing, and on a fresh database that raced the API's first
# migration ("duplicate key ... alembic_version", seen on Railway 2026-12-01).
import os
import sys

import psycopg2
from alembic.config import Config
from alembic.script import ScriptDirectory

heads = set(ScriptDirectory.from_config(Config("/app/alembic.ini")).get_heads())
try:
    conn = psycopg2.connect(
        host=os.environ["POSTGRES_HOST"],
        port=int(os.environ.get("POSTGRES_PORT") or 5432),
        user=os.environ["POSTGRES_USER"],
        password=os.environ["POSTGRES_PASSWORD"],
        dbname=os.environ["POSTGRES_DB"],
        connect_timeout=5,
    )
    with conn, conn.cursor() as cur:
        cur.execute("select to_regclass('public.alembic_version') is not null")
        if not cur.fetchone()[0]:
            sys.exit(1)
        cur.execute("select version_num from alembic_version")
        have = {row[0] for row in cur.fetchall()}
except psycopg2.Error:
    sys.exit(1)
sys.exit(0 if have == heads else 1)
