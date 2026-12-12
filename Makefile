# SPDX-License-Identifier: Apache-2.0

.PHONY: test check-shell compat clean

SHELL := /usr/bin/bash

test: check-shell
	@python3 -m py_compile scripts/safe-extract-tar.py
	@tests/run.sh

check-shell:
	@for script in install.sh scripts/*.sh scripts/lib/*.sh tests/*.sh packaging/files/dingtalk-wrapper; do \
		bash -n -- "$$script" || exit $$?; \
	done

compat:
	@scripts/build-compat.sh dist

clean:
	@echo "Generated files live under .build/ and dist/; remove them manually if desired."
