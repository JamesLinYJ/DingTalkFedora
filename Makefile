# SPDX-License-Identifier: Apache-2.0

.PHONY: test compat clean

SHELL := /usr/bin/bash

test:
	@bash -n install.sh scripts/*.sh scripts/lib/*.sh tests/*.sh packaging/files/dingtalk-wrapper
	@python3 -m py_compile scripts/safe-extract-tar.py
	@tests/run.sh

compat:
	@scripts/build-compat.sh dist

clean:
	@echo "Generated files live under .build/ and dist/; remove them manually if desired."
