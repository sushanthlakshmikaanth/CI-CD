# syntax=docker/dockerfile:1
#
# Container image for AWS Lambda (Mangum adapter).
# Base image already contains the Lambda Runtime Interface Client; the CMD is
# the handler path "<module>.<callable>" -> app/main.py exposes `handler`.

FROM public.ecr.aws/lambda/python:3.11

# Commit SHA baked at build time: passed by GitHub Actions as --build-arg.
ARG COMMIT_SHA=unknown
ENV COMMIT_SHA=${COMMIT_SHA}

# Install dependencies into the Lambda task root.
COPY app/requirements.txt ${LAMBDA_TASK_ROOT}/requirements.txt
RUN pip install --no-cache-dir -r ${LAMBDA_TASK_ROOT}/requirements.txt

# Application code + a baked copy of the SHA (env is the primary source; the
# file is a belt-and-suspenders fallback read by app/main.py).
COPY app/ ${LAMBDA_TASK_ROOT}/
RUN echo "${COMMIT_SHA}" > ${LAMBDA_TASK_ROOT}/.commit_sha

# "main" = app/main.py, "handler" = Mangum(app).
CMD ["main.handler"]
