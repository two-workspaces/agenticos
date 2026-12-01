# One-time setup on the first boot, decided by the database rather than a file, since the API
# has no volume: while there is no user yet, close sign-up to invitations (upstream's default
# is open, which on a public URL admits anyone), then create the owner from ADMIN_EMAIL and
# ADMIN_PASSWORD with upstream's own bootstrap (organization, model profile, demo agent).
# Sign-up is closed first, so a bootstrap that fails part-way never leaves it open; it runs
# again on the next boot for as long as no user exists.
import asyncio
import os
import subprocess
import sys

from sqlalchemy import text

from app.db.session import get_db_context
from app.repositories import deployment_settings_repo

PROVIDERS = ("openai", "anthropic", "google", "openrouter")


def log(msg: str) -> None:
    print(f"[railway] {msg}", flush=True)


async def users() -> int:
    async with get_db_context() as db:
        return (await db.execute(text("select count(*) from users"))).scalar_one()


async def close_signup() -> None:
    async with get_db_context() as db:
        await deployment_settings_repo.upsert(db, update_data={"signup_mode": "invite_only"})


def main() -> int:
    if asyncio.run(users()) > 0:
        return 0
    log("first boot: closing sign-up to invitations")
    asyncio.run(close_signup())

    provider = (os.environ.get("BOOTSTRAP_PROVIDER") or "openai").strip().lower()
    if provider not in PROVIDERS:
        log(f"BOOTSTRAP_PROVIDER '{provider}' is not one of {', '.join(PROVIDERS)}, using openai")
        provider = "openai"
    env = dict(os.environ)
    if not env.get("BOOTSTRAP_API_KEY", "").strip():
        env.pop("BOOTSTRAP_API_KEY", None)
    email = os.environ["ADMIN_EMAIL"].strip()
    log(f"first boot: creating the owner {email}")
    cmd = [
        "agenticos", "cmd", "bootstrap",
        "--email", email,
        "--password", os.environ["ADMIN_PASSWORD"],
        "--org", (os.environ.get("ORG_NAME") or "My Organization").strip() or "My Organization",
        "--provider", provider,
    ]
    return subprocess.run(cmd, env=env).returncode


if __name__ == "__main__":
    sys.exit(main())
