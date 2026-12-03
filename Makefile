IMAGE ?= ghcr.io/tukue/devsecops-advisor:0.1.0
ADVISOR_REPO ?= https://github.com/tukue/devsecops-platform-agent.git

.PHONY: help doctor bootstrap build load deploy undeploy validate policy render destroy clean

help:
	@echo "Targets: doctor bootstrap build load deploy undeploy validate policy render destroy clean"

doctor:
	@for cmd in kind kubectl docker git python3; do command -v $$cmd >/dev/null || { echo "Missing required command: $$cmd"; exit 1; }; done

bootstrap: doctor
	./scripts/bootstrap-kind.sh

build:
	@if docker image inspect $(IMAGE) >/dev/null 2>&1; then echo "image already present"; \
	else tmpdir=$$(mktemp -d) && git clone --depth 1 $(ADVISOR_REPO) $$tmpdir/advisor \
	&& docker build -t $(IMAGE) $$tmpdir/advisor && rm -rf $$tmpdir; fi

load: build
	kind load docker-image $(IMAGE) --name idp

deploy:
	kubectl apply -k gitops

undeploy:
	-kubectl delete -k gitops

render:
	kubectl kustomize gitops > /dev/null
	kubectl kustomize platform > /dev/null
	kubectl kustomize apps > /dev/null
	@echo "all kustomizations render OK"

policy:
	@command -v conftest >/dev/null || { echo "Missing conftest. Install: https://www.conftest.dev/"; exit 1; }
	conftest verify --policy policies/kubernetes
	kubectl kustomize apps | conftest test --policy policies/kubernetes --all-namespaces --output github -

validate: render policy

destroy:
	kind delete cluster --name idp

clean:
	rm -rf /tmp/idp-*
