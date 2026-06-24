# resume-api — FastAPI → AWS Lambda with alias-gated CI/CD

A stateless FastAPI service packaged as a container image and shipped to AWS
Lambda through a progressive, alias-gated GitHub Actions pipeline. The app is
deliberately trivial — two endpoints — because the point of the project is the
**delivery pipeline and infrastructure**, not the application.

---

## What It Demonstrates

| Concern | Approach | Why |
| --- | --- | --- |
| Auth | GitHub OIDC (keyless) | No AWS credentials in the repo or in GitHub secrets — ever |
| Artifacts | SHA-tagged, immutable ECR images | Every build is traceable to an exact git commit and can't be overwritten |
| Delivery | Staged aliases (`staging` → `live`) | A smoke test gates promotion, so a bad build never reaches the `live` alias |
| Rollback | Lambda alias indirection | Point the alias back at the previous version number — instant, atomic |
| Safety | Tests + `terraform validate` gate the pipeline | Broken code or invalid HCL never reaches a build or apply |
| Cost | Lambda free tier + scale-to-zero | A stateless API like this is effectively $0/month |
| Reproducibility | Container build | The image builds identically locally and in CI |

---

## The API

Two endpoints, both served over a Lambda Function URL (no API Gateway needed):

| Method | Path | Returns |
| --- | --- | --- |
| GET | `/health` | `{status, version, commit_sha, timestamp}` — `commit_sha` is baked in at build time |
| GET | `/quote` | `{quote, author}` |

The `commit_sha` is the linchpin of the pipeline: the build bakes the real git
SHA into the image, and the post-deploy smoke test asserts the running function
reports that exact SHA before the `live` alias is promoted.

---

## Architecture

```mermaid
flowchart LR
    dev[git push main] --> gh[GitHub Actions]

    subgraph CI [CI/CD pipeline]
        gh --> test[pytest + ruff gate]
        test --> tf[terraform fmt + validate gate]
        tf --> build[docker build<br/>--build-arg COMMIT_SHA]
        build --> push[push to ECR<br/>immutable SHA tag]
        push --> code[update-function-code<br/>+ set COMMIT_SHA + publish version]
        code --> stg[point staging alias at new version]
        stg --> smoke{smoke test<br/>staging /health<br/>sha == github.sha?}
        smoke -- pass --> live[promote live alias<br/>+ verify]
        smoke -- fail --> stop[stop · live unchanged]
    end

    gh -. OIDC AssumeRole .-> iam[IAM role<br/>least privilege]
```

Every push to `main`:

1. **Test gate** — `pytest` + `ruff`. A red test blocks everything downstream.
2. **Terraform gate** — `terraform fmt -check` + `terraform validate`.
3. **Build** — `docker build` with the commit SHA baked in as a build arg.
4. **Push** — to ECR under an immutable `:<sha>` tag (idempotent: a re-run on
   the same SHA skips the push rather than failing on the immutable tag).
5. **Deploy** — `update-function-code`, set the `COMMIT_SHA` env var, then
   `publish-version` so the numbered version snapshots both the image and the SHA.
6. **Stage** — point the `staging` alias at the new version.
7. **Smoke test** — poll `staging` `/health` until it reports `github.sha`
   (with retry/backoff for cold-start lag), and confirm `/quote` serves.
8. **Promote** — only if the smoke test passes, advance the `live` alias, then
   verify `live` post-promotion.

Deploys are serialized with a `concurrency` group, so two pushes to `main` can
never race the same function.

---

## Design Decisions

- **Why Lambda (container image):** zero idle cost, scales to zero, fits the
  permanent free tier. A container image keeps the build identical locally and
  in CI, and lets the commit SHA be baked in.
- **Why stateless:** no DB, no sessions — the function is a pure
  request→response unit, which is what makes scale-to-zero and instant rollback
  safe.
- **Why OIDC (keyless):** GitHub Actions assumes an IAM role via a short-lived
  OIDC token, with trust scoped to `repo:OWNER/REPO:ref:refs/heads/main`. There
  is **no `AWS_SECRET_ACCESS_KEY` anywhere** in the repo or its secrets —
  nothing to leak or rotate.
- **Why least-privilege IAM:** the deploy role gets a scoped inline policy on
  the specific ECR/Lambda ARNs — explicitly **not** `AdministratorAccess`.
- **Why alias-gated rollback:** each deploy publishes an immutable Lambda
  *version*. The `staging` alias points at the new version and is smoke-tested
  first; the public `live` alias only advances if that passes. Rollback is just
  pointing the alias back at the previous version number.
- **Why a SHA-asserting smoke test:** asserting the running function reports the
  expected commit SHA proves the deployed artifact is the one built from this
  commit — it catches a stale image or a broken bake, not just "something
  responds with 200".

---

## Project Structure

```
├── .github/
│   ├── workflows/deploy.yml   # CI/CD pipeline: test → validate → build → staging → smoke → live
│   └── dependabot.yml         # weekly bumps for actions, pip, and docker
├── app/
│   ├── main.py                # FastAPI service (/health, /quote) + Mangum Lambda handler
│   └── requirements.txt       # fastapi, mangum, uvicorn, pydantic
├── tests/
│   ├── conftest.py            # pytest fixtures (in-process TestClient)
│   └── test_app.py            # deploy-gating tests for both endpoints
├── infra/
│   ├── main.tf                # provider, variables, terraform version constraint
│   ├── iam.tf                 # OIDC provider, deploy role + least-privilege policy
│   ├── lambda.tf              # ECR repo, Lambda function, aliases, Function URLs + invoke permissions
│   ├── outputs.tf             # ECR URL, function name, role ARN, alias URLs
│   ├── terraform.tfvars       # region, app name, github_repo, OIDC toggle
│   └── .terraform.lock.hcl    # provider version lock (linux + darwin)
├── Dockerfile                 # Lambda container (Python 3.11) — bakes COMMIT_SHA
├── Makefile                   # local dev targets
└── README.md
```

---

## Local Development

```bash
make install   # pip install app deps + pytest + ruff
make test      # pytest
make lint      # ruff check
make build     # docker build (bakes the current git SHA)
make run       # run the Lambda container locally on :8000 (Runtime Interface Emulator)
```

Invoke the locally-running container with a Lambda-style event:

```bash
curl -XPOST "http://localhost:8000/2015-03-31/functions/function/invocations" \
  -d '{"version":"2.0","rawPath":"/health","requestContext":{"http":{"method":"GET"}}}'
```

`terraform fmt -check` and `terraform validate` run in CI on every push and PR
(the `validate-terraform` job) and gate the deploy, so malformed or invalid HCL
never reaches an apply.

---

## Running the Pipeline on Your Own AWS Account

The infrastructure is defined in `infra/` (Terraform). To stand it up:

1. Set `github_repo = "OWNER/REPO"` in `infra/terraform.tfvars` (this scopes who
   may assume the deploy role).
2. Bootstrap the container Lambda (it needs an image to exist before it can be
   created):

   ```bash
   cd infra
   terraform init
   terraform apply -target=aws_ecr_repository.app

   REPO=$(terraform output -raw ecr_repository_url)
   aws ecr get-login-password --region ap-south-1 | docker login --username AWS --password-stdin "${REPO%/*}"
   docker build --build-arg COMMIT_SHA=bootstrap -t "$REPO:bootstrap" ..
   docker push "$REPO:bootstrap"

   terraform apply          # creates the Lambda, aliases, Function URLs, IAM
   ```

3. Set the deploy role ARN as a repo **variable** named `AWS_DEPLOY_ROLE_ARN`
   (`terraform output github_actions_role_arn`).
4. Push to `main` — the pipeline takes over from there.

---

## Cost

ECR storage for a small image plus Lambda's permanent free tier (1M requests +
400k GB-seconds/month). For a service like this it is effectively **$0/month**.
