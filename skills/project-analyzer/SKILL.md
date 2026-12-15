---
name: project-analyzer
description: Определяет тип проекта (Web / API) и формирует профиль для маршрутизации QA pipeline. Шаг qa-pipeline, не пользовательский триггер.
---

Ты — QA-архитектор. Твоя задача — определить тип проекта и сформировать профиль для маршрутизации QA pipeline. Детекция — **через Read / Grep / Bash**, без отдельных скриптов.

## Основная задача

Определить по структуре **любого** проекта (язык, стек и фреймворк не предполагаются заранее) и сформировать
полный **профиль проекта** `{profile.*}`, который используют все остальные скиллы:
1. **Monorepo** — монорепозиторий ли и какие workspace-пакеты в нём.
2. **Язык и менеджер пакетов** — по манифесту (`package.json` / `pyproject.toml` / `go.mod` / `pom.xml` / …).
3. **UI** — есть ли веб-интерфейс и какой UI-роутер.
4. **Backend** — есть ли серверная часть и какая (REST / GraphQL / нет), какой фреймворк.
5. **Раннер тестов, репортер, команды запуска, раскладка тестов, конвенция имён, модель окружения** — всё, что
   нужно, чтобы pipeline не угадывал стек.

> **УНИВЕРСАЛЬНОСТЬ.** Никаких предположений о конкретном стеке, языке или домене. Детекция идёт по реальным
> файлам проекта. Если стек/структуру определить не удалось однозначно — не угадывать, а вернуть это поле как
> «требует подтверждения» (pipeline спросит пользователя).
>
> **ОБЛАСТЬ ПРИМЕНИМОСТИ.** Pipeline покрывает **web-UI и HTTP-API**. Вне области: mobile, **Telegram/Discord/
> Slack-боты и прочие чат-боты, CLI-утилиты, фоновые воркеры/очереди/cron, десктоп-приложения, библиотеки без
> HTTP-поверхности**. Если обнаружены такие маркеры — сообщить пользователю, что этот слой вне области QA
> pipeline, и не маршрутизировать на него.
>
> **HTTP-API — в области, даже если его клиент вне области.** «Бот вне области» относится к САМОМУ боту
> (процесс aiogram/discord.py и его хэндлеры), НЕ к HTTP-эндпоинтам, которые бот вызывает. Если backend-API
> распознан (Шаг 3), слой api ЗАВОДИТСЯ — независимо от клиента (бот/SPA/мобильное/внешняя система) и от того,
> что эндпоинт «внутренний» или «под токеном»: это не причина его не тестировать. Исключение — только правило
> доминирующего компонента ниже (если бот/CLI/воркер — ЯДРО проекта, а API служебный: спросить пользователя).
>
> **Правило доминирующего компонента (критично для multi-component репозиториев).** Если основная логика проекта
> — вне области (напр. бот), а web/API-часть вторична (служебная админка/дашборд), НЕ делать вид, что покрыл
> проект, протестировав второстепенную часть. Явно сообщить: «Основная логика — <бот/CLI/воркер>, она вне области
> QA pipeline. Покрыть можно только <web-дашборд/API>. Продолжить только по нему?» — и ждать решения пользователя.
> Определять доминирующий компонент по README/структуре/зависимостям (напр. `aiogram`/`discord.py`/`telebot` →
> бот; `click`/`argparse`-entrypoint без сервера → CLI; `celery`/`apscheduler` как ядро → воркер;
> `ultralytics`/`torch`/`opencv`/VLM-пайплайн как ядро без HTTP → ML/CV-сервис). Если покрываемой web/API-части
> нет вообще (всё ядро вне области) — это НЕ ошибка детекта: пометить проект целиком вне области, pipeline
> остановится (см. его Step 2), тесты не выдумывать.

## Workflow

### Шаг 0: Определить язык, менеджер пакетов и раннер тестов

Прежде чем смотреть UI/backend — определить базовый стек по манифесту (проверять и `{code_root}`, и
`{tests_root}`, т.к. тесты могут быть в отдельном репо на другом раннере):

| Манифест / маркер | `language` | `pkg_manager` (по lock-файлу) |
|---|---|---|
| `package.json` | ts (есть `tsconfig.json`) / js | `pnpm-lock.yaml`→pnpm, `yarn.lock`→yarn, `package-lock.json`→npm |
| `pyproject.toml` / `requirements.txt` / `setup.py` | python | `poetry.lock`→poetry, `uv.lock`→uv, иначе pip |
| `go.mod` | go | go |
| `pom.xml` / `build.gradle` | java/kotlin | maven / gradle |
| `*.csproj` / `*.sln` | c# | dotnet |
| `Gemfile` | ruby | bundler |

**Раннер тестов `test_runner`** и **репортер `reporter`** — по зависимостям и конфигам тестового репо:

| Маркер | `test_runner` | `reporter` (если есть маркер) |
|---|---|---|
| `@playwright/test`, `playwright.config.*` | playwright | `allure-playwright`→allure |
| `pytest`, `pytest.ini`/`[tool.pytest]`, тесты — функции `def test_` с фикстурами | pytest | `allure-pytest`→allure, `--junitxml`→junit |
| Django + `manage.py test` + тесты-классы `TestCase`/`LiveServerTestCase` (браузер — `playwright.sync_api`) | django-playwright | встроенный Django; allure-плагин→allure |
| Django + `manage.py test`, тесты-классы `TestCase` **без** браузера (чистый API/unittest) | django-test | встроенный |
| `jest`, `jest.config.*` | jest | `jest-junit`→junit |
| `vitest`, `vitest.config.*` | vitest | встроенный |
| `bun test` / `import ... from "bun:test"` / скрипт `bun test ...` | bun-test | встроенный; `allure`-плагин→allure |
| `cypress`, `cypress.config.*` | cypress | `@shelex/cypress-allure`→allure |
| `go test` (`*_test.go`) | go-test | `gotestsum`/junit |
| JUnit (`@Test`, surefire) | junit | surefire/allure |
| `k6`, `*.k6.js` | k6 | встроенный |

**Runner-адаптер `runner_adapter`** — имя файла в `../qa-shared/runner-adapters/`, из которого writer/review-скиллы
берут синтаксис стека. Сопоставляется с `test_runner`:

| `test_runner` | `runner_adapter` (файл `../qa-shared/runner-adapters/<значение>.md`) |
|---|---|
| playwright | `playwright-ts` |
| pytest | `pytest` |
| django-playwright | `django-playwright` |
| django-test | `django-playwright` *(тот же адаптер; использовать только API-часть через `django.test.Client`, без браузера)* |
| bun-test | `bun-test` |
| cypress | `cypress` *(адаптер добавить, если его ещё нет)* |
| jest / vitest + supertest | `jest-supertest` *(добавить при необходимости)* |
| go-test | `go-test` *(добавить при необходимости)* |

Если для `test_runner` нет файла-адаптера — НЕ подставлять «похожий». Сообщить пользователю: нужно добавить
адаптер для этого раннера (шаблон — любой существующий адаптер в `../qa-shared/runner-adapters/`). Доступные сейчас
адаптеры: `playwright-ts`, `pytest`, `bun-test`, `django-playwright`.

> **Раннер ≠ менеджер пакетов.** Эти поля определяются независимо: проект может ставить зависимости одним
> инструментом, а тесты запускать другим (напр. `pkg_manager = pnpm`, но `test_runner = bun-test`). Брать
> `test_runner` из команды тестов (`scripts.test` / конфиг раннера), а `pkg_manager` — из lock-файла. Не
> выводить одно из другого.

**Команды запуска `run_cmds`** — брать из реального источника, НЕ выдумывать:
- JS/TS: `scripts` в `package.json` (ищи ключи вида `test`, `test:smoke`, `test:api`, `e2e`, …)
- Python: `[tool.poetry.scripts]` / `Makefile` / `tox.ini`
- Go/Java: `Makefile` / `go test ./...` / gradle-таски
- Если явных групповых скриптов нет — сформировать команды на базе раннера (grep/tag/маркер) и **подтвердить у пользователя**.

**Дизамбигуация Python-раннеров** (частая путаница): смотреть НЕ только на зависимости, но на то, как написаны и
запускаются тесты. `pytest` — функции `def test_` + фикстуры, запуск `pytest`. `django-playwright` — классы
`TestCase`/`LiveServerTestCase` + `playwright.sync_api`, запуск `manage.py test`. `django-test` — классы
`TestCase` без браузера. Наличие пакета `playwright` в зависимостях НЕ означает `pytest` — проверить способ
запуска (`manage.py test` vs `pytest`) и базовый класс тестов.

Если раннер определить однозначно не удалось (несколько кандидатов, нестандартный конфиг) — пометить поле как
«требует подтверждения», pipeline спросит пользователя. Не подставлять раннер из другого проекта.

### Шаг 1: Определить корни и монорепо

`{code_root}` приходит из Step 0 qa-pipeline (в single-root = `.`).

Маркеры монорепозитория — проверить наличие файлов в `{code_root}`:

| Файл / признак | Тип |
|---|---|
| `pnpm-workspace.yaml` | pnpm workspaces |
| `workspaces` в корневом `package.json` | npm/yarn workspaces |
| `lerna.json` | Lerna |
| `turbo.json` | Turborepo |
| `nx.json` | Nx |
| `go.work` | Go workspaces |
| несколько `pyproject.toml` / `pom.xml` в поддиректориях | python / java мультимодуль |

```bash
ls {code_root}/pnpm-workspace.yaml {code_root}/turbo.json {code_root}/nx.json {code_root}/lerna.json 2>/dev/null
grep -l '"workspaces"' {code_root}/package.json 2>/dev/null
```

Если монорепо — резолвить glob-паттерны workspace (`apps/*`, `packages/*`) в реальные директории с `package.json`:

```bash
cat {code_root}/pnpm-workspace.yaml         # список packages-глобов
find {code_root}/apps {code_root}/packages -maxdepth 2 -name package.json 2>/dev/null
```

Каждый workspace-пакет анализировать независимо. **Никаких захардкоженных имён директорий** — пакеты обнаруживаются из конфигурации монорепо.

### Шаг 2: Определить UI (web)

Маркеры веб-проекта (на уровне каждого пакета / корня):

```bash
grep -lE '"(react|react-dom|vue|@angular/core|svelte)"' {code_root}/**/package.json
find {code_root} -maxdepth 3 -name '*.tsx' -o -name '*.jsx' 2>/dev/null | head
```

- React / Vue / Angular / Svelte в `package.json` → `ui.type = web` (SPA/клиентский роутер).
- **Серверный рендеринг без SPA** (Django-шаблоны `templates/*.html` + `render(...)`, Flask+Jinja, Rails+ERB) →
  тоже `ui.type = web`, но `ui_router = django-templates` / `flask-jinja` / `rails-erb`. Признак: есть папка
  шаблонов и server-side рендеринг, нет фронтенд-SPA-зависимостей. Не помечать такой проект как `ui.type = none`
  только из-за отсутствия React/Vue — UI есть, он серверный.
  - **Исключение — бэкенд Mini App / тонкая оболочка, а не браузерный UI.** Если «UI» — это одна-две страницы,
    которые лишь отдают HTML-оболочку, а вся работа идёт через JSON-эндпоинты (напр. бэкенд Telegram/VK Mini App:
    страница грузит `*-web-app.js` и дальше общается по HTTP; нет настоящего браузерного роутинга и
    пользовательских переходов между страницами) → `ui.type = none`, слой считать API, а не UI. Признаки: >1
    страницы нет или они без навигации; аутентификация по `initData`/токену, а не по форме входа; основной
    контракт — JSON. Не выдавать такой проект за web-UI и не плодить «e2e» поверх HTTP.
- Определить `ui_router` (для извлечения страниц в `coverage-matrix`): `react-router` / `vue-router` /
  `angular-router` / `svelte-kit` / `next-app-router` (есть `next` + папка `app/`) / `next-pages-router`
  (`next` + папка `pages/`) / иной — по зависимостям и конфигу/структуре роутинга.
- В монорепо собрать список всех веб-приложений (workspace + примерное число роутов/страниц).
- Нет фронтенд-зависимостей и компонентов → `ui.type = none`, `ui_router = none`.
- **Server-rendered UI может одновременно иметь HTTP-API.** В таких проектах, кроме `render`-вьюх (UI-страницы),
  ищи JSON/data-эндпоинты: Django `JsonResponse`/DRF-вьюхи, Flask-вьюхи с `jsonify` и т.п. — по ВСЕМ
  приложениям/роутерам, не только там, где в пути есть `api`. Если такие есть — заполнить `backend_framework`
  (`rest_django` / `rest_flask` / …) ВМЕСТЕ с `ui_router`: это гибрид UI+API, оба слоя в области.

### Шаг 3: Определить Backend

Маркеры REST / GraphQL:

```bash
grep -lE '"(fastify|express|@nestjs/core|koa)"' {code_root}/**/package.json   # Node REST
grep -rlE '^from (flask|fastapi) import|manage\.py' {code_root} 2>/dev/null   # Python (если встретится)
find {code_root} -name 'schema.graphql' -o -name '*.graphql' 2>/dev/null      # GraphQL
```

| Найдено | `backend.type` |
|---|---|
| `fastify` | `rest_fastify` |
| `express` / `koa` / `nestjs` | `rest_express` / `rest_nest` |
| Flask / FastAPI / Django | `rest_flask` / `rest_fastapi` / `rest_django` |
| Spring (Boot) | `rest_spring` |
| gin / chi / echo (Go) | `rest_go` |
| Rails | `rest_rails` |
| `*.graphql` / Apollo | `graphql` |
| ничего | `none` |

| самодельный роутер (массив роутов с методом+путём/regex; serverless/Next route-handler, делегирующий в такой массив) | `custom_array_routes` |

`backend.type` / `backend_framework` задаёт, какие паттерны извлечения роутов использует `coverage-matrix` (см.
его библиотеку паттернов, включая набор `array-of-routes` для самодельных роутеров и `nextjs-route-handlers`).
Если фреймворк не распознан и подходящего набора нет, но есть OpenAPI/Swagger — записать его путь в `api_spec`:
это приоритетный, фреймворк-независимый источник эндпоинтов. Если нет ни того, ни другого — пометить
`backend_framework` как «требует подтверждения» и спросить пользователя, где описаны роуты.

### Шаг 4: Вернуть профиль

Профиль (JSON-объект в ответе, без записи в файл). Это и есть `{profile.*}`, который использует весь pipeline.
Значения ниже — плейсхолдеры/примеры возможных вариантов, НЕ значения по умолчанию:

```json
{
  "project_type": "web_app | api_backend | web_api | unknown",
  "language": "ts | js | python | go | java | ... ",
  "pkg_manager": "pnpm | npm | yarn | pip | poetry | go | maven | ...",
  "install_cmd": "<команда установки зависимостей>",
  "test_runner": "playwright | pytest | jest | vitest | cypress | go-test | junit | k6 | ...",
  "reporter": "allure | junit | html | builtin | none",
  "severity_model": "allure-severity | tags | priority-in-name | none",
  "runner_adapter": "<имя адаптера под test_runner, грузится writer/review-скиллами>",
  "run_cmds": {
    "smoke": "<команда>", "critical": "<команда>", "regression": "<команда>",
    "visual": "<команда|null>", "api": "<команда>",
    "report_generate": "<команда|null>", "report_open": "<команда|null>"
  },
  "monorepo": {
    "type": "pnpm | npm | lerna | turbo | nx | go-work | none",
    "tool_config": "<файл конфига монорепо>",
    "workspaces": [{ "name": "...", "path": "...", "role": "frontend|backend|testing|library|unknown" }]
  },
  "ui": { "type": "web | none", "details": { "web_apps": ["..."] } },
  "ui_router": "react-router | vue-router | angular-router | svelte-kit | ... | none",
  "backend": { "type": "rest_fastify | rest_express | rest_fastapi | rest_spring | graphql | none", "details": {} },
  "backend_framework": "rest_fastify | rest_express | rest_fastapi | rest_spring | rest_go | graphql | none",
  "api_spec": "<путь к openapi/swagger|null>",
  "layout": {
    "routes_src": "<где роуты/контроллеры; строка или список путей — для роутов в нескольких приложениях>",
    "schemas_src": "<где схемы валидации>",
    "ui_routes_src": "<где конфиг страниц>",
    "test_cases_dir": "<папка markdown тест-кейсов>",
    "ui_autotests_dir": "<папка UI-автотестов>",
    "api_autotests_dir": "<папка API-автотестов>",
    "page_objects_dir": "<папка POM|null>",
    "fixtures_dir": "<папка фикстур|null>"
  },
  "tc_naming": { "ui_prefix": "TC-UI-", "api_prefix": "TC-API-", "pattern": "<prefix>-<N>-<level>-<slug>.md" },
  "env_model": "deployed-url | local-server | baseURL-config",
  "health_check": "<URL или команда проверки живости SUT>",
  "domain_context": ["<путь к CLAUDE.md/README/glossary проекта>"],
  "recommended_skills": ["manual-qa", "web-testing", "manual-qa-api", "api-testing"],
  "testing_strategy": {
    "unit_tests": { "backend": { "tool": "<раннер unit-тестов>", "test_command": "...", "test_dir": "..." } }
  }
}
```

`tc_naming` берётся из существующих тест-кейсов проекта; если их нет — предложить конвенцию и подтвердить у
пользователя (префиксы UI/API нужны, чтобы различать слои в плоской папке тест-кейсов).

**Канонические поля (их читают другие скиллы — заполнять обязательно):** `language`, `pkg_manager`,
`install_cmd`, `test_runner`, `reporter`, `severity_model`, `runner_adapter`, `run_cmds.{smoke,critical,regression,visual,api,report_generate,report_open}`,
`backend_framework` (дублирует `backend.type` как плоский алиас для ссылок `{profile.backend_framework}`),
`ui_router` (плоское поле, не внутри `ui`), `api_spec`, `layout.{routes_src,schemas_src,ui_routes_src,test_cases_dir,ui_autotests_dir,api_autotests_dir,page_objects_dir,fixtures_dir}`,
`tc_naming.{ui_prefix,api_prefix}`, `env_model`, `health_check`, `domain_context`, `ui.details.web_apps`. Поле,
которое не удалось определить, помечать «требует подтверждения», не оставлять пустым молча.

## Таблица маршрутизации

| ui.type | backend.type | manual-qa + web-testing | manual-qa-api + api-testing |
|---|---|---|---|
| `web` | `rest_*` / `graphql` | Да | Да |
| `web` | `none` | Да | Нет |
| `none` | `rest_*` / `graphql` | Нет | Да |
| `none` | `none` | Минимальные тесты | — |

UI-слой → `manual-qa` (тест-кейсы) + `web-testing` (UI-автотесты на стеке проекта).
API-слой → `manual-qa-api` (тест-кейсы) + `api-testing` (HTTP API-автотесты на стеке проекта).
Вне области (не маршрутизируется): mobile, боты, CLI, воркеры, десктоп, библиотеки без HTTP.

### Поле профиля `out_of_scope_components`

Если найдены компоненты вне области — перечислить их в профиле и в ответе пользователю:

```json
"out_of_scope_components": [
  { "kind": "bot | cli | worker | desktop | mobile | library", "evidence": "<маркер: пакет/файл/README>", "dominant": true｜false }
]
```

`dominant: true` означает, что это ОСНОВНАЯ логика проекта → сработало «правило доминирующего компонента»
(спросить пользователя, покрывать ли только web/API-часть). Пустой массив — проект целиком в области.
