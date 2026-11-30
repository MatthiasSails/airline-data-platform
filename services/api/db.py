import os

from sqlalchemy.ext.asyncio import AsyncEngine, async_sessionmaker, create_async_engine

DATABASE_URL = os.environ["DATABASE_URL"]

# Table to read: map1 in production, q_map1 in Q. Allowlisted because a table name cannot
# be a bind parameter.
MAP_TABLE = os.environ.get("MAP_TABLE", "map1")
if MAP_TABLE not in {"map1", "q_map1"}:
    raise ValueError(f"MAP_TABLE must be 'map1' or 'q_map1', got {MAP_TABLE!r}")

# Supabase hands out postgresql://, which makes SQLAlchemy pick psycopg2; this service
# only has asyncpg.
if DATABASE_URL.startswith("postgresql://"):
    DATABASE_URL = DATABASE_URL.replace("postgresql://", "postgresql+asyncpg://", 1)
elif DATABASE_URL.startswith("postgres://"):
    DATABASE_URL = DATABASE_URL.replace("postgres://", "postgresql+asyncpg://", 1)

engine: AsyncEngine = create_async_engine(
    DATABASE_URL,
    pool_size=2,
    max_overflow=3,
    pool_pre_ping=True,
)

async_session = async_sessionmaker(engine, expire_on_commit=False)
