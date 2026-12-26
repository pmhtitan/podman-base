# =============================================================================
#  Entorno Laravel + Vue + Vuetify + Apollo GraphQL + Redis sobre podman
#  `make help` para ver todos los comandos
# =============================================================================
SHELL   := /bin/bash
COMPOSE ?= podman-compose

# Variables del entorno podman (si .env no existe, make lo crea desde .env.example)
-include .env
CODE_PATH      ?= ./src
APP_PORT       ?= 8080
TEST_APP_PORT  ?= 8081
MYSQL_DATABASE ?= laravel
MYSQL_USER     ?= laravel
MYSQL_PASSWORD ?= secret

WS   = $(COMPOSE) -p podman-workspace -f compose.workspace.yaml
DB   = $(COMPOSE) -p podman-mysql     -f compose.mysql.yaml
TEST = $(COMPOSE) -p podman-test      -f compose.test.yaml

# -it solo cuando hay terminal interactiva (así también funciona en scripts)
TTY := $(shell [ -t 0 ] && echo -it || echo -i)

.DEFAULT_GOAL := help

.env:
	cp .env.example .env

##@ General
# Solo usa bash (sin awk/sed/grep): Fedora WSL mínima no trae awk.
help: ## Muestra esta ayuda
	@while IFS= read -r line; do \
		if [[ $$line =~ ^\#\#@\ (.*)$$ ]]; then \
			printf '\n\033[1m%s\033[0m\n' "$${BASH_REMATCH[1]}"; \
		elif [[ $$line =~ ^([a-zA-Z_-]+):.*\#\#\ (.*)$$ ]]; then \
			printf '  \033[36m%-14s\033[0m %s\n' "$${BASH_REMATCH[1]}" "$${BASH_REMATCH[2]}"; \
		fi; \
	done < $(firstword $(MAKEFILE_LIST))

init: .env ## Crea .env, la red compartida devnet y la carpeta del código
	@podman network exists devnet || podman network create devnet
	@mkdir -p $(CODE_PATH)

build: init ## Construye las imágenes propias (php workspace/test, sync-code)
	$(WS) build
	$(TEST) build

up: init ## Crea y levanta los tres pods: podman-mysql, podman-workspace y podman-test
	$(DB) up -d
	$(WS) up -d
	$(TEST) up -d

down: ## Borra los tres pods y sus contenedores (volúmenes y datos se conservan)
	-$(TEST) down
	-$(WS) down
	-$(DB) down

restart: down up ## Reinicia todo (recrea los contenedores)

stop: ## Para los tres pods sin borrar contenedores (arranque rápido con make start)
	-podman pod stop podman-test podman-workspace podman-mysql

start: ## Arranca los tres pods ya creados
	podman pod start podman-mysql podman-workspace podman-test

ps: ## Lista los contenedores agrupados por pod
	@podman ps -a --pod --filter label=com.docker.compose.project --sort names \
		--format 'table {{.PodName}}\t{{.Names}}\t{{.Status}}\t{{.Ports}}'

pods: ## Lista los pods (podman pod ps)
	@podman pod ps --format 'table {{.Name}}\t{{.Status}}\t{{.NumberOfContainers}}\t{{.Created}}'

logs: ## Logs de un contenedor: make logs C=ws-node
	podman logs -f --tail 100 $(C)

clean: ## Para todo y BORRA los volúmenes (BD de desarrollo incluida)
	-$(TEST) down -v
	-$(WS) down -v
	-$(DB) down -v

##@ Pods por separado  (up/down crean/borran contenedores; start/stop solo los paran)
ws-up: init ## Crea y levanta el pod podman-workspace
	$(WS) up -d
ws-down: ## Borra el pod podman-workspace y sus contenedores
	$(WS) down
ws-start: ## Arranca el pod podman-workspace
	podman pod start podman-workspace
ws-stop: ## Para el pod podman-workspace
	podman pod stop podman-workspace
db-up: init ## Crea y levanta el pod podman-mysql
	$(DB) up -d
db-down: ## Borra el pod podman-mysql (los datos del volumen se conservan)
	$(DB) down
db-start: ## Arranca el pod podman-mysql
	podman pod start podman-mysql
db-stop: ## Para el pod podman-mysql
	podman pod stop podman-mysql
test-up: init ## Crea y levanta el pod podman-test
	$(TEST) up -d
test-down: ## Borra el pod podman-test y sus contenedores
	$(TEST) down
test-start: ## Arranca el pod podman-test
	podman pod start podman-test
test-stop: ## Para el pod podman-test (libera RAM cuando no testeas)
	podman pod stop podman-test

##@ Proyecto Laravel
laravel-new: up ## Crea un proyecto Laravel nuevo en CODE_PATH (debe estar vacío)
	@if [ -n "$$(ls -A $(CODE_PATH) 2>/dev/null)" ]; then echo "ERROR: $(CODE_PATH) no está vacío"; exit 1; fi
	podman exec $(TTY) ws-php composer create-project laravel/laravel . --no-interaction
	$(MAKE) laravel-env
	podman exec ws-php wait-for-db mysql 3306 '$(MYSQL_USER)' '$(MYSQL_PASSWORD)'
	podman exec ws-php php artisan migrate --force
	@echo -e "\n✔ Laravel listo en http://localhost:$(APP_PORT)  (siguiente paso: make stack)"

laravel-env: ## (Re)configura el .env de Laravel para MySQL + Redis de los contenedores
	podman exec -i \
		-e APP_PORT='$(APP_PORT)' \
		-e MYSQL_DATABASE='$(MYSQL_DATABASE)' \
		-e MYSQL_USER='$(MYSQL_USER)' \
		-e MYSQL_PASSWORD='$(MYSQL_PASSWORD)' \
		ws-php bash -s < scripts/configure-laravel-env.sh

stack: ## Instala Lighthouse (GraphQL), Vue, Vuetify, Apollo y Vitest
	podman exec $(TTY) ws-php composer require nuwave/lighthouse
	podman exec $(TTY) ws-php composer require --dev mll-lab/laravel-graphiql
	podman exec ws-php php artisan vendor:publish --tag=lighthouse-schema
	podman exec $(TTY) ws-node npm install vue vuetify @mdi/font \
		graphql@^16 graphql-tag @apollo/client@^3 @vue/apollo-composable@^4
	podman exec $(TTY) ws-node npm install -D @vitejs/plugin-vue vite-plugin-vuetify \
		vitest @vue/test-utils jsdom
	@echo -e "\n✔ Paquetes instalados. Ajusta vite.config.js (ver README) y reinicia Vite: podman restart ws-node"

##@ Workspace (día a día)
sh-php: ## Shell en ws-php
	podman exec -it ws-php bash
sh-node: ## Shell en ws-node
	podman exec -it ws-node sh
artisan: ## php artisan: make artisan ARGS="make:model Post -m"
	podman exec $(TTY) ws-php php artisan $(ARGS)
composer: ## composer: make composer ARGS="require foo/bar"
	podman exec $(TTY) ws-php composer $(ARGS)
npm: ## npm: make npm ARGS="install lodash"
	podman exec $(TTY) ws-node npm $(ARGS)
mysql: ## Cliente MySQL de la BD de desarrollo
	podman exec -it mysql mysql -u'$(MYSQL_USER)' -p'$(MYSQL_PASSWORD)' '$(MYSQL_DATABASE)'
redis-cli: ## redis-cli del workspace
	podman exec -it ws-redis redis-cli

##@ Testing (podman-test)
test-sync: ## Fuerza una sincronización workspace -> test
	podman exec sync-code-test /usr/local/bin/sync.sh once

test-deps: test-sync ## Instala vendor/ en test si composer.lock cambió
	podman exec test-php ensure-composer-deps

test: test-deps ## Tests PHP: make test ARGS="--filter=UserTest" | ARGS="--coverage"
	podman exec test-php wait-for-db
	podman exec $(TTY) test-php php artisan test $(ARGS)

test-js: test-sync ## Tests frontend con Vitest: make test-js ARGS="components/"
	podman exec test-node sh /opt/lpe/ensure-npm-deps.sh
	podman exec $(TTY) test-node npx vitest run $(ARGS)

test-build: test-sync ## Compila el frontend en test (E2E en :8081 o vistas con @vite)
	podman exec test-node sh /opt/lpe/ensure-npm-deps.sh
	podman exec test-node npm run build

test-all: test test-js ## Tests PHP + frontend

sh-test: ## Shell en test-php
	podman exec -it test-php bash

test-reset: ## Borra el código copiado en test y vuelve a sincronizar desde cero
	-$(TEST) down
	-podman volume rm -f podman-test_test-code
	$(TEST) up -d

.PHONY: help init build up down restart stop start ps pods logs clean \
	ws-up ws-down ws-start ws-stop db-up db-down db-start db-stop \
	test-up test-down test-start test-stop laravel-new laravel-env stack sh-php sh-node artisan composer \
	npm mysql redis-cli test-sync test-deps test test-js test-build test-all sh-test test-reset
