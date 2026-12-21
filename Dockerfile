# Python 3.13.18 on Alpine 3.24. Pinned by digest so rebuilds are reproducible;
# bump the tag and digest together.
ARG PYTHON_IMAGE=python:3.13.18-alpine3.24@sha256:9ef1a599f863231c3d91e941389bfdc4a2d6070557243d54df1a4e57015b960e

FROM ${PYTHON_IMAGE} AS base-image

ENV LANG=C.UTF-8

# Pick up Alpine security fixes released after the base image was built.
# libgcc is needed at runtime by the Rust extension.
# The version floors make the build fail, rather than ship a known CVE, if the
# mirror ever serves an older package:
#   sqlite-libs 3.54.1-r0: CVE-2026-119373, CVE-2026-119374, CVE-2026-119379
#   sqlite-libs 3.54.1-r1: CVE-2026-119586
RUN apk upgrade --no-cache && \
    apk add --no-cache libgcc 'sqlite-libs>=3.54.1-r1'

FROM base-image AS build-rs

WORKDIR /src

# Alpine's own Rust toolchain: no rustup download, works on amd64 and arm64.
RUN apk add --no-cache cargo musl-dev && \
    pip install --no-cache-dir maturin==1.16.0

COPY Cargo.toml Cargo.lock pyproject.toml README.md ./
COPY src/ ./src
COPY celery_exporter/  ./celery_exporter/

# Plain linux tag: the wheel only runs in the app stage below, which has libgcc,
# so there is nothing to bundle.
RUN maturin build --release --locked --compatibility linux --out /src/wheelhouse

# Runs the unit tests against the built wheel: docker build --target test .
FROM base-image AS test

WORKDIR /app/
COPY requirements/ ./requirements
RUN pip install --no-cache-dir -r ./requirements/requirements_test.txt
COPY --from=build-rs /src/wheelhouse/ /app/wheelhouse/
RUN pip install --no-cache-dir --no-deps wheelhouse/*.whl
COPY test/ ./test
RUN python -m pytest -q test/

FROM base-image AS app

ARG BUILD_DATE
ARG DOCKER_REPO
ARG VERSION
ARG VCS_REF

LABEL org.label-schema.schema-version="1.0" \
      org.label-schema.build-date=$BUILD_DATE \
      org.label-schema.name=$DOCKER_REPO \
      org.label-schema.version=$VERSION \
      org.label-schema.description="Prometheus metrics exporter for Celery" \
      org.label-schema.vcs-ref=$VCS_REF \
      org.label-schema.vcs-url="https://github.com/shipyardbuild/celery-exporter"

WORKDIR /app/

COPY requirements/ ./requirements
RUN pip install --no-cache-dir -r ./requirements/requirements.txt

COPY --from=build-rs /src/wheelhouse/ /app/wheelhouse/
# pip is not needed at runtime, and its vendored urllib3, msgpack and
# setuptools are what scanners flag, so it is removed once installs are done.
RUN pip install --no-cache-dir --no-deps wheelhouse/*.whl && \
    rm -rf wheelhouse && \
    pip check && \
    pip uninstall -y pip

RUN adduser -D -H -u 10001 exporter
USER 10001

ENTRYPOINT ["celery-exporter"]
CMD []

EXPOSE 9540
