.PHONY: help install test lint build run tf-init tf-plan tf-apply

COMMIT_SHA ?= $(shell git rev-parse HEAD 2>/dev/null || echo local)
IMAGE       ?= resume-api:local

help:
	@echo "Targets:"
	@echo "  install   - pip install app deps + test tooling"
	@echo "  test      - run pytest"
	@echo "  lint      - ruff check"
	@echo "  build     - docker build (bakes COMMIT_SHA)"
	@echo "  run       - run the container locally on :8000"
	@echo "  tf-plan   - terraform plan (in infra/)"
	@echo "  tf-apply  - terraform apply (in infra/)"

install:
	pip install -r app/requirements.txt pytest ruff httpx

test:
	pytest tests/ -v

lint:
	ruff check app/ tests/ --select=E,W,F

build:
	docker build --build-arg COMMIT_SHA=$(COMMIT_SHA) -t $(IMAGE) .

# Runs the Lambda container locally via the Runtime Interface Emulator on :8000.
# Invoke the handler with an API-GW-style event, e.g.:
#   curl -XPOST "http://localhost:8000/2015-03-31/functions/function/invocations" \
#     -d '{"version":"2.0","rawPath":"/health","requestContext":{"http":{"method":"GET"}}}'
run:
	docker run --rm -p 8000:8080 -e COMMIT_SHA=$(COMMIT_SHA) $(IMAGE)

tf-init:
	cd infra && terraform init

tf-plan:
	cd infra && terraform plan

tf-apply:
	cd infra && terraform apply
