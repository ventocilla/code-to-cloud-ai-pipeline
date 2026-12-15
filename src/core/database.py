from sqlalchemy import create_engine, text
from sqlalchemy.orm import sessionmaker
from contextlib import contextmanager
from core.settings import settings

def build_engine(url: str):
    # Sem timeout, um banco que não responde prende o worker até as probes reiniciarem o pod
    # hide_parameters: mensagens de erro não expõem o token de edição nos logs
    # pool_pre_ping: substitui conexões que o banco encerrou (manutenção, reinício)
    return create_engine(
        url, connect_args={"connect_timeout": 3}, hide_parameters=True, pool_pre_ping=True)

engine = build_engine(settings.DATABASE_URL)

SessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)

def ping():
    """Lança exceção se o banco não responder"""
    with engine.connect() as connection:
        connection.execute(text("SELECT 1"))

@contextmanager
def get_db():
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()
