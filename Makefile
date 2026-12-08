SHELL := /bin/bash

LAB  ?= labs/04-multivendor-ospf
NODE ?= cisco

.PHONY: help check images smoke up down status connect clean

help:
	@echo "Targets:"
	@echo "  make check                              # verify host and toolchain"
	@echo "  make images                             # compare netlab images with docker"
	@echo "  make smoke                              # toolchain test with public FRR image"
	@echo "  make up     LAB=labs/01-cisco-iol"
	@echo "  make status"
	@echo "  make connect LAB=labs/01-cisco-iol NODE=r1"
	@echo "  make down   LAB=labs/01-cisco-iol"
	@echo "  make clean  LAB=labs/01-cisco-iol       # down --cleanup --force"

check:
	./setup/check-host.sh

images:
	./images/check-images.sh

smoke:
	cd labs/00-smoke-frr && netlab up

up:
	cd $(LAB) && netlab up

down:
	cd $(LAB) && netlab down

status:
	netlab status

connect:
	cd $(LAB) && netlab connect $(NODE)

clean:
	cd $(LAB) && netlab down --cleanup --force
