# Entorno Laravel + Vue + Vuetify + Apollo GraphQL + Redis con podman

Réplica casera del entorno de trabajo (WSL2 + Fedora + podman), con MySQL en lugar de SQL Server.

```
                          red "devnet" (compartida)                     red "podman-test-net" (aislada)
 ┌──────────── podman-workspace ────────────┐  ┌─ podman-mysql ─┐    ┌──────────────── podman-test ────────────────┐
 │ ws-nginx  :8080  ──fastcgi──▶ ws-php     │  │                │    │ test-nginx :8081 ──▶ test-php (PCOV)        │
 │ ws-node   :5173  (Vite + HMR)            │──│ mysql   :3306  │    │ test-node  (Vitest / build)                 │
 │ ws-redis  :6379                          │  │                │    │ test-mysql (tmpfs, en RAM)   test-redis     │
 └───────────────────┬──────────────────────┘  └────────────────┘    │ sync-code-test ─rsync─▶ volumen "test-code" │
                     │ ./src (bind mount)                            └──────▲──────────────────────────────────────┘
                     └────────────────────── solo lectura ────────────────┘
```

## Pods

Hay tres **pods** con nombre, como en el trabajo. Cada uno agrupa los contenedores de un bloque:

| Pod | Contenedores |
|---|---|
| `podman-workspace` | ws-php, ws-nginx, ws-node, ws-redis |
| `podman-mysql` | mysql |
| `podman-test` | sync-code-test, test-php, test-nginx, test-node, test-mysql, test-redis |

Cada compose lo indica con `x-podman: in_pod: <nombre>`. podman-compose crea estos pods **sin compartir la red** (`--infra=false --share=`). El pod sirve para agrupar y para arrancar o parar el bloque entero. Cada contenedor conserva su propia IP, sus puertos y su nombre en la red, así que el workspace llega a `mysql` por `devnet` y el entorno de test sigue aislado en su red.

```bash
podman pod ps          # o: make pods
make ps                # contenedores con su pod
make test-stop         # para el pod de test entero (libera RAM)
make test-start        # lo vuelve a arrancar
```

He llamado al pod de base de datos `podman-mysql` en vez de `podman-mssql` porque usa MySQL. Si prefieres el nombre del trabajo, cambia `in_pod:` en `compose.mysql.yaml` y `podman-mysql` en el `Makefile`.

> Requiere podman-compose 1.1 o superior para poder dar nombre al pod (`podman-compose --version`). Fedora 45 trae una versión bastante más nueva.

## ¿Por qué un entorno de test separado con sync-code?

Seguramente en tu trabajo lo tenéis así por estas razones:

1. **La BD de desarrollo está a salvo.** `RefreshDatabase` / `migrate:fresh` borran la base de datos. Los tests usan su propio MySQL, en una red aislada desde la que ni siquiera se ve el MySQL de desarrollo.
2. **Puedes seguir trabajando mientras pasan los tests.** El workspace no se queda bloqueado ni lento.
3. **Configuración distinta.** Desarrollo usa Xdebug para depurar; test usa PCOV, que da cobertura mucho más rápido. Además, el MySQL de test vive en RAM (tmpfs) y no escribe a disco a cada transacción.
4. **Los tests no ensucian tu código.** Vistas compiladas, cachés, `bootstrap/cache`, cobertura, `public/build`... Todo eso se genera en el volumen de test. Por eso el código **se copia** con rsync y no se monta directamente.
5. **Dependencias propias.** `vendor/` y `node_modules/` de test se instalan desde los `.lock`, como haría un CI. Si te olvidas de commitear un `composer.lock` actualizado, lo verás aquí.

`sync-code-test` monta tu código **en solo lectura** y lo copia al volumen `test-code` con `rsync --delete`. Lo que pone `containers/sync-code/excludes.txt` no se copia (ni se borra en destino). Hay dos modos (`SYNC_MODE` en `.env`):

- `watch` (por defecto): vigila con inotify y sincroniza en cuanto guardas.
- `manual`: el entorno de test es una *foto* que solo se actualiza con `make test-sync` o `make test`. Así un test largo no cambia a mitad de ejecución.

En los dos modos, `make test` sincroniza antes de ejecutar.

## Requisitos (Fedora en WSL2)

```bash
sudo dnf install -y podman podman-compose make
podman info | grep -i rootless      # debe decir rootless: true (NO uses sudo con podman)
```

- **El código, en el filesystem de Linux** (`~/proyectos/...`), nunca en `/mnt/c/...`. En `/mnt/c` todo va mucho más lento y no funciona inotify (ni HMR ni sync-code).
- **Podman rootless.** Dentro de los contenedores todo corre como root, y en modo rootless ese root **es tu usuario del host**, así que los archivos que crean composer, artisan o npm te pertenecen y no hay líos de permisos. Si ejecutas podman con `sudo`, eso deja de cumplirse.
- Si ves errores de inotify con proyectos grandes:
  `echo fs.inotify.max_user_watches=524288 | sudo tee /etc/sysctl.d/90-inotify.conf && sudo sysctl --system`

## Puesta en marcha

```bash
cd ~/proyectos/laravel-podman-env
make build          # construye imágenes (la primera vez tarda unos minutos)
make laravel-new    # levanta todo, crea Laravel en ./src, configura .env y migra
make stack          # instala Lighthouse (GraphQL), Vue, Vuetify, Apollo, Vitest
```

| URL | Qué es |
|---|---|
| http://localhost:8080 | App (workspace) |
| http://localhost:8080/graphql | Endpoint GraphQL (Lighthouse) |
| http://localhost:8080/graphiql | Explorador GraphiQL |
| http://localhost:5173 | Vite dev server (lo usa la app, no se abre directamente) |
| http://localhost:8081 | App en entorno test (antes: `make test-build`) |
| localhost:3306 | MySQL para DBeaver/HeidiSQL desde Windows (`laravel` / `secret`) |

WSL2 reenvía `localhost` a Windows, así que puedes abrir estas URLs en el navegador de Windows.

## Configurar Vite para el contenedor

Tras `make stack`, sustituye `src/vite.config.js` por algo así (puedes conservar Tailwind si lo quieres):

```js
import { defineConfig } from 'vite';
import laravel from 'laravel-vite-plugin';
import vue from '@vitejs/plugin-vue';
import vuetify from 'vite-plugin-vuetify';

export default defineConfig({
    plugins: [
        laravel({ input: ['resources/js/app.js'], refresh: true }),
        vue({ template: { transformAssetUrls: { base: null, includeAbsolute: false } } }),
        vuetify({ autoImport: true }),
    ],
    server: {
        host: '0.0.0.0',                   // escuchar fuera del contenedor
        port: 5173,
        strictPort: true,
        origin: 'http://localhost:5173',   // URL que el navegador usará para los assets
        hmr: { host: 'localhost' },
    },
    test: {                                // Vitest
        environment: 'jsdom',
        globals: true,
    },
});
```

Después: `podman restart ws-node`.

> **Apollo:** `make stack` instala la combinación estable `@apollo/client@3` + `@vue/apollo-composable@4`. La versión del composable para Apollo Client 4 (v5) aún está en beta. Cuando salga estable, podrás actualizar ambos.

## Uso diario

```bash
make up / make down            # crear y arrancar / borrar contenedores y pods (los datos de los volúmenes se conservan)
make start / make stop         # arrancar / parar los tres pods sin recrearlos (lo más rápido a diario)
make ws-stop, make test-start… # lo mismo para un pod concreto
make ps                        # estado de cada contenedor y su pod
make logs C=ws-node            # logs de un contenedor
make artisan ARGS="make:model Post -m"
make composer ARGS="require spatie/laravel-data"
make npm ARGS="install lodash"
make sh-php                    # shell dentro de ws-php
make mysql                     # cliente MySQL
```

## Tests

```bash
make test                          # sincroniza, instala deps si cambió el lock y ejecuta php artisan test
make test ARGS="--filter=PostTest"
make test ARGS="--coverage"        # cobertura con PCOV
make test ARGS="--parallel"        # requiere: make composer ARGS="require --dev brianium/paratest"
make test-js                       # Vitest
make test-build                    # compila el frontend en test (E2E contra :8081)
make test-reset                    # tira el código de test y vuelve a copiarlo desde cero
```

El entorno de test pasa `APP_ENV=testing`, `DB_HOST=test-mysql`, etc. como variables de entorno. Estas tienen prioridad sobre el `.env` copiado y sobre `phpunit.xml`.

Si tus tests renderizan vistas con `@vite` y no has hecho `make test-build`, llama a `$this->withoutVite()` en el `setUp()` de tu `TestCase`. `public/hot` no se copia a propósito: apunta al Vite del workspace.

## Xdebug

En `.env` pon `XDEBUG_MODE=debug` y recrea el workspace con `make ws-down ws-up`. El IDE (VS Code con la extensión *PHP Debug*, abierto en WSL) debe escuchar en el puerto 9003 con este path mapping:

```json
"pathMappings": { "/var/www/html": "${workspaceFolder}/src" }
```

## Estructura

```
.env.example              variables del entorno podman (puertos, versiones, credenciales)
compose.workspace.yaml    stack podman-workspace
compose.mysql.yaml        stack podman-mysql
compose.test.yaml         stack podman-test
Makefile                  todos los comandos (make help)
containers/php/           Containerfile multi-stage (workspace=Xdebug, test=PCOV) + config
containers/nginx/         plantilla compartida por ws-nginx y test-nginx
containers/node/          arranque de Vite e instalación de deps en test
containers/mysql/         my.cnf (utf8mb4)
containers/sync-code/     imagen y script de sincronización A -> B
scripts/                  configuración del .env de Laravel
src/                      tu proyecto Laravel (se crea con make laravel-new)
```

## Problemas típicos

- **`short-name resolution` / te pregunta de qué registro bajar una imagen:** todas las imágenes usan el nombre completo (`docker.io/library/...`), así que no debería pasar. Si añades imágenes nuevas, escríbelas igual.
- **ws-node se reinicia en bucle:** mira `make logs C=ws-node`. Suele ser un error en `vite.config.js`.
- **502 Bad Gateway:** ws-php no está arrancado (`make ps`, `make logs C=ws-php`).
- **Las imágenes de PHP 8.5 fallan al compilar alguna extensión:** pon `PHP_VERSION=8.4` en `.env` y ejecuta `make build`.
