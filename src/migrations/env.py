import logging

from alembic import context

from core.database import engine
from models.event import Base

logging.basicConfig(level=logging.INFO)


def run(connection):
    context.configure(connection=connection, target_metadata=Base.metadata)
    with context.begin_transaction():
        context.run_migrations()


# Os testes fornecem a própria conexão
connection = context.config.attributes.get("connection")
if connection is not None:
    run(connection)
else:
    with engine.connect() as connection:
        run(connection)
