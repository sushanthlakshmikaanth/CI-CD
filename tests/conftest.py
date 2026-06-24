"""Pytest fixtures.

Adds the `app/` directory to sys.path so `import main` works the same way it
does inside the Lambda container (where the app lives at the task root), then
yields a real Starlette TestClient that drives the FastAPI app in-process.
"""

import sys
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

APP_DIR = Path(__file__).resolve().parent.parent / "app"
sys.path.insert(0, str(APP_DIR))

from main import app  # noqa: E402  (import after sys.path mutation)


@pytest.fixture()
def client() -> TestClient:
    with TestClient(app) as test_client:
        yield test_client
