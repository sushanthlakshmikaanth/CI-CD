"""Tests that gate the deploy.

These run in the GitHub Actions `test` job before any image is built. A red
test here blocks the deploy entirely (the build-and-deploy job `needs: test`).
"""

from datetime import datetime


def test_health_endpoint_returns_200_and_commit_sha(client):
    resp = client.get("/health")
    assert resp.status_code == 200

    body = resp.json()
    assert body["status"] == "ok"
    assert "commit_sha" in body

    # timestamp must be valid ISO 8601 (fromisoformat raises otherwise).
    parsed = datetime.fromisoformat(body["timestamp"])
    assert parsed is not None


def test_quote_endpoint_returns_200(client):
    resp = client.get("/quote")
    assert resp.status_code == 200

    body = resp.json()
    assert "quote" in body
    assert body["quote"]
    assert "author" in body


def test_health_commit_sha_not_empty(client):
    """Intentional gate: commit_sha must never be None/empty.

    Locally this is the "unknown" fallback; in CI the build bakes the real SHA.
    If the bake is ever wired up wrong such that the value is empty, this fails
    and the deploy is blocked. (The *correct* SHA is enforced separately by the
    post-deploy smoke test against the staging Function URL.)
    """
    body = client.get("/health").json()
    assert body["commit_sha"] is not None
    assert body["commit_sha"] != ""
