"""Comportamentos da aplicação dos quais o deploy depende (banco fora do ar)."""
import logging
import os
import socket
import subprocess
import sys
import time
from pathlib import Path
from unittest.mock import MagicMock

import pytest

SRC = Path(__file__).resolve().parents[1]


def import_main(**env):
    return subprocess.run(
        [sys.executable, "-c", "import main; print(main.app.config['SECRET_KEY'])"],
        cwd=SRC, env={**os.environ, **env}, capture_output=True, text=True, timeout=60,
    )


@pytest.fixture
def client():
    from main import app
    return app.test_client()


def test_app_starts_with_database_down_and_secret_key_from_env():
    result = import_main(SECRET_KEY="valor-do-ambiente")
    assert result.returncode == 0, result.stderr[-500:]
    assert result.stdout.strip().endswith("valor-do-ambiente")


def test_app_refuses_to_start_with_empty_secret_key():
    result = import_main(SECRET_KEY="")
    assert result.returncode != 0
    assert "SECRET_KEY" in result.stderr


def test_liveness_does_not_depend_on_database(client):
    assert client.get("/health/live").status_code == 200


def test_readiness_is_503_when_database_is_down(client):
    assert client.get("/health/ready").status_code == 503


def test_readiness_is_200_when_database_answers(client, monkeypatch):
    from sqlalchemy import create_engine
    from core import database
    monkeypatch.setattr(database, "engine", create_engine("sqlite://"))
    assert client.get("/health/ready").status_code == 200


def test_database_connection_gives_up_when_server_hangs():
    from sqlalchemy.exc import OperationalError
    from core.database import build_engine
    with socket.create_server(("127.0.0.1", 0)) as hung:
        port = hung.getsockname()[1]
        start = time.monotonic()
        with pytest.raises(OperationalError):
            build_engine(f"postgresql://a:b@127.0.0.1:{port}/c").connect()
        assert time.monotonic() - start < 10


def test_metrics_are_not_public(client):
    assert client.get("/metrics").status_code == 404


def test_home_shows_error_page_when_database_is_down(client):
    response = client.get("/")
    assert response.status_code == 500
    assert "Erro ao carregar eventos" in response.get_data(as_text=True)


@pytest.fixture
def log_lines():
    lines = []

    class Capture(logging.Handler):
        def emit(self, record):
            lines.append(self.format(record))  # inclui o traceback

    handler = Capture()
    logger = logging.getLogger("encontros-tech")
    previous_level = logger.level
    logger.addHandler(handler)
    logger.setLevel(logging.DEBUG)
    yield lines
    logger.removeHandler(handler)
    logger.setLevel(previous_level)


def test_request_log_does_not_contain_edit_token(client, log_lines):
    token = "0f8fad5b-d9cb-469f-a165-70867728950e"
    client.get(f"/events/edit/{token}")
    assert any("/events/edit/" in line for line in log_lines)
    assert not any(token in line for line in log_lines)


def test_event_creation_log_does_not_contain_edit_token(log_lines):
    import datetime
    from schemas.event import EventCreate
    from services import event_service
    token = "0f8fad5b-d9cb-469f-a165-70867728950e"
    db = MagicMock()
    db.refresh.side_effect = lambda e: setattr(e, "edit_token", token)
    event_service.create_event(
        db, EventCreate(title="T", date=datetime.datetime(2026, 1, 1), location="L"))
    assert any("Evento criado" in line for line in log_lines)
    assert not any(token in line for line in log_lines)
