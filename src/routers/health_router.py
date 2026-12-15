from flask import Blueprint
from sqlalchemy.exc import SQLAlchemyError

from core import database
from core.logging import get_logger

logger = get_logger("health_router")
bp = Blueprint('health', __name__)


@bp.route("/health/live")
def live():
    # Não consulta o banco: reiniciar o pod não resolve um banco fora do ar
    return {"status": "ok"}


@bp.route("/health/ready")
def ready():
    try:
        database.ping()
    except SQLAlchemyError as e:
        logger.warning(f"Banco de dados indisponível: {type(e).__name__}")
        return {"status": "unavailable"}, 503
    return {"status": "ok"}
