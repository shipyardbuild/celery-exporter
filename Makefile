.PHONY: help clean test docker_build docker_push
.DEFAULT_GOAL := help

# Core pulls the exporter from here (shipyard/settings.py, docker-compose.yml).
# Release a new tag; never overwrite one that is already deployed.
DOCKER_REPO="us-east4-docker.pkg.dev/shipyard-infra/shipyardbuild/celery-prometheus-exporter"
DOCKER_VERSION="1.1.1"

define PRINT_HELP_PYSCRIPT
import re, sys

for line in sys.stdin:
	match = re.match(r'^([a-zA-Z_-]+):.*?## (.*)$$', line)
	if match:
		target, help = match.groups()
		print("%-20s %s" % (target, help))
endef
export PRINT_HELP_PYSCRIPT

all: clean test docker_build ## Clean and Build

clean: ## Clean folders
	rm -rf dist/ *.egg-info

test: ## Run tests and coverage
	coverage run -m pytest test/ \
  && coverage report

docker_build: ## Build Docker file
	export DOCKER_REPO
	export DOCKER_VERSION

	docker build \
		--platform linux/amd64 \
		--target app \
		--build-arg DOCKER_REPO=${DOCKER_REPO} \
		--build-arg VERSION=${DOCKER_VERSION} \
		--build-arg VCS_REF=`git rev-parse --short HEAD` \
		--build-arg BUILD_DATE=`date -u +%Y-%m-%dT%H:%M:%SZ` \
		-f ./Dockerfile \
		-t ${DOCKER_REPO}:${DOCKER_VERSION} \
		.

docker_push: docker_build ## Build and push DOCKER_REPO:DOCKER_VERSION (fails if the tag exists)
	@if docker manifest inspect ${DOCKER_REPO}:${DOCKER_VERSION} >/dev/null 2>&1; then \
		echo "${DOCKER_REPO}:${DOCKER_VERSION} already exists; bump DOCKER_VERSION"; exit 1; \
	fi
	docker push ${DOCKER_REPO}:${DOCKER_VERSION}

help: ## Print this help
	@python -c "$$PRINT_HELP_PYSCRIPT" < $(MAKEFILE_LIST)
          
