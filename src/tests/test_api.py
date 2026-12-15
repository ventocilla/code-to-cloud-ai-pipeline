import pytest
from sqlalchemy import create_engine
from sqlalchemy.pool import StaticPool

from core import database
from main import app
from models.event import Base

EVENT = {
    "title": "Meetup",
    "description": "Kubernetes",
    "date": "2026-12-20T10:00:00",
    "location": "Online",
    "technologies": ["Docker"],
}


@pytest.fixture
def client():
    engine = create_engine(
        "sqlite://", poolclass=StaticPool, connect_args={"check_same_thread": False})
    Base.metadata.create_all(engine)
    database.SessionLocal.configure(bind=engine)
    yield app.test_client()
    database.SessionLocal.configure(bind=database.engine)


def test_create_returns_the_event_with_its_edit_token(client):
    response = client.post("/api/events/", json=EVENT)
    assert response.status_code == 200
    body = response.get_json()
    assert body.pop("edit_token")
    assert body == {**EVENT, "id": 1}


def test_list_returns_events_without_edit_token(client):
    client.post("/api/events/", json=EVENT)
    response = client.get("/api/events/")
    assert response.status_code == 200
    [event] = response.get_json()
    assert event["title"] == "Meetup"
    assert "edit_token" not in event


def test_get_and_update_by_token(client):
    token = client.post("/api/events/", json=EVENT).get_json()["edit_token"]
    url = f"/api/events/by-token/{token}"
    updated = client.put(url, json={**EVENT, "title": "Novo"})
    assert updated.status_code == 200
    assert updated.get_json()["title"] == "Novo"
    assert client.get(url).get_json()["title"] == "Novo"
