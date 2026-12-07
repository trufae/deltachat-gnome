DOCKER ?= docker
IMAGE ?= parla-cli:local
CONTAINER ?= parla-cli
STORE_DIR ?= $(HOME)/.local/share/parla-docker/vault
MEMORY ?= 1g
APPARMOR_PROFILE ?=
export STORE_DIR

DOCKER_DIR := $(dir $(abspath $(lastword $(MAKEFILE_LIST))))
ROOT := $(abspath $(DOCKER_DIR)/../..)
APP_UID := $(shell id -u)
APP_GID := $(shell id -g)
VAULT_MOUNT = --mount "type=bind,\"source=$$vault_path\",target=/var/lib/parla/vault"
BASE_FLAGS = --rm --init --read-only --log-driver=none --cap-drop=ALL \
	--security-opt=no-new-privileges --ulimit core=0:0
FUSE_FLAGS = --device /dev/fuse:/dev/fuse:rw --cap-add=SYS_ADMIN \
	$(if $(APPARMOR_PROFILE),--security-opt "apparmor=$(APPARMOR_PROFILE)")
OWNER_FLAGS = --env PARLA_UID=$(APP_UID) --env PARLA_GID=$(APP_GID) \
	--cap-add=SETUID --cap-add=SETGID --cap-add=CHOWN --cap-add=DAC_OVERRIDE

.PHONY: all build run start repl stop delete init reset help

all: build

build:
	$(DOCKER) build -t "$(IMAGE)" -f "$(DOCKER_DIR)Dockerfile" "$(ROOT)"

run start repl:
	@umask 077; mkdir -p -- "$$STORE_DIR"
	@set -e; vault_path=$$(cd -- "$$STORE_DIR" && pwd -P); \
		run_dir=$$(mktemp -d "$${TMPDIR:-/tmp}/parla-docker.XXXXXX"); \
		cidfile=$$run_dir/container; \
		cleanup() { \
			if test -s "$$cidfile"; then \
				$(DOCKER) stop "$$(cat "$$cidfile")" >/dev/null 2>&1 || true; \
			fi; \
			rm -f -- "$$cidfile"; \
			rmdir -- "$$run_dir"; \
		}; \
		trap cleanup EXIT; \
		trap 'exit 1' HUP INT TERM; \
		$(DOCKER) run -ti $(BASE_FLAGS) --name "$(CONTAINER)" --cidfile "$$cidfile" $(FUSE_FLAGS) \
		$(OWNER_FLAGS) --cap-add=KILL $(VAULT_MOUNT) \
		--memory "$(MEMORY)" --memory-swap "$(MEMORY)" \
		--tmpfs /run/parla:rw,nosuid,nodev,noexec,mode=0755 \
		--tmpfs /tmp:rw,nosuid,nodev,noexec,mode=1777 "$(IMAGE)" $(if $(filter repl,$@),repl)

stop:
	$(DOCKER) stop "$(CONTAINER)"

delete:
	$(DOCKER) image rm "$(IMAGE)"

init:
	@umask 077; mkdir -p -- "$$STORE_DIR"
	vault_path=$$(cd -- "$$STORE_DIR" && pwd -P) && \
		$(DOCKER) run -ti $(BASE_FLAGS) --network=none $(OWNER_FLAGS) $(VAULT_MOUNT) "$(IMAGE)" init

reset:
	@test "$(RESET)" = 1 || { printf '%s\n' 'Reset permanently deletes the vault. To confirm, run make reset RESET=1.' >&2; exit 1; }
	@if test -d "$$STORE_DIR"; then \
		vault_path=$$(cd -- "$$STORE_DIR" && pwd -P) && \
			$(DOCKER) run $(BASE_FLAGS) --network=none --cap-add=DAC_OVERRIDE $(VAULT_MOUNT) "$(IMAGE)" reset; \
	fi

help:
	@printf '%s\n' 'build  Build the Docker image (default)' \
		'run    Open an interactive Parla session (also start)' \
		'repl   Open the line-oriented Parla session for account setup and RPC' \
		'stop   Stop the running session' \
		'delete Delete the image' \
		'init   Create the encrypted store without starting Parla' \
		'reset  Delete the encrypted store with RESET=1'
