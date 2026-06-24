"""Stateless FastAPI service deployed to AWS Lambda via a container image.

Two endpoints:
  GET /health  -> liveness + the git commit SHA baked in at build time
  GET /quote   -> a trivial canned quote

The commit SHA is the linchpin of the CI/CD smoke test: the build bakes the
real SHA in, and the post-deploy smoke test asserts the live function reports
that exact SHA before the `live` alias is promoted.
"""

from __future__ import annotations

import os
from datetime import datetime, timezone
from pathlib import Path

from fastapi import FastAPI
from mangum import Mangum

APP_VERSION = "1.0"
_COMMIT_SHA_FILE = Path("/var/task/.commit_sha")


def _resolve_commit_sha() -> str:
    """Resolve the commit SHA from the environment, then the baked-in file.

    Order: COMMIT_SHA env var (set by the Dockerfile / Lambda config), then the
    `/var/task/.commit_sha` file written at image build time, then "unknown".
    """
    env_sha = os.environ.get("COMMIT_SHA")
    if env_sha:
        return env_sha.strip()
    try:
        baked = _COMMIT_SHA_FILE.read_text().strip()
        if baked:
            return baked
    except OSError:
        pass
    return "unknown"


app = FastAPI(title="resume-api", version=APP_VERSION)


@app.get("/health")
def health() -> dict:
    return {
        "status": "ok",
        "version": APP_VERSION,
        "commit_sha": _resolve_commit_sha(),
        "timestamp": datetime.now(timezone.utc).isoformat(),
    }


@app.get("/quote")
def quote() -> dict:
    return {
        "quote": "Ship it on a Tuesday; roll it back by lunch if it sulks.",
        "author": "Anonymous SRE",
    }


# Lambda entrypoint (container CMD = "main.handler").
handler = Mangum(app)


if __name__ == "__main__":
    # Local convenience: `python app/main.py` runs a dev server.
    import uvicorn

    uvicorn.run("main:app", host="0.0.0.0", port=8000, reload=True)
