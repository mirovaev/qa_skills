# Runner adapter: Playwright + TypeScript

Конкретика стека **Playwright + TypeScript** для writer-скиллов (`web-testing` UI, `api-testing` API).
Грузится, когда `{profile.test_runner} = playwright`. Для других раннеров — свой адаптер в этой же папке
(`pytest.md`, `cypress.md`, `jest-supertest.md`, …). Общая методология — в SKILL.md writer-скилла; здесь —
только то, что специфично для Playwright.

## Установка зависимостей

```bash
cd {tests_root} && {profile.install_cmd}        # напр. pnpm install --frozen-lockfile
cd {tests_root} && pnpm exec playwright install --with-deps <browser>   # только для UI
```

## UI: шаг теста + скриншот в Allure (reporter=allure)

**ОБЯЗАТЕЛЬНО (MUST), когда репортер — Allure.** Это не опция и не «приятное дополнение»: без
скриншотов внутри шагов отчёт выходит «бедным» и правка считается невыполненной.

- Каждый логический шаг — в `test.step(...)`.
- **В КАЖДОМ шаге**, включая **успешные** (не только на падении), — `allure.attachment('screenshot', …)`
  **внутри** шага и ПОСЛЕ ожидания загрузки. Опора только на `screenshot: 'only-on-failure'` из конфига
  НЕ засчитывается: при зелёном прогоне отчёт останется без единого скриншота.

```typescript
import { test, expect } from '@playwright/test';
import { allure } from 'allure-playwright';

test('TC-UI-1: open login page', async ({ page }) => {
  await test.step('Открытие страницы авторизации', async () => {
    await page.goto(BASE_URL, { waitUntil: 'networkidle' });
    await allure.attachment('screenshot', await page.screenshot({ fullPage: true }), 'image/png');
  });
});
```

Ожидание перед скриншотом: `waitUntil: 'networkidle'` в `goto`, `page.waitForLoadState('networkidle')` после
действий, либо `expect(locator).toBeVisible()` для динамики. Белый экран недопустим.

Параллельно сохранять скриншот в файл (`page.screenshot({ path, fullPage: true })`) в
`{profile.layout.ui_autotests_dir}/../screenshots/` для быстрой отладки.

## UI: селекторы и Page Object

- Приоритет селекторов: `getByRole()` / `getByLabel()` / `getByTestId()` > `getByText()` > CSS > XPath.
- **Page Object Model обязателен** — селекторы в `{profile.layout.page_objects_dir}`, не в теле теста.
- Запрещён `page.waitForTimeout(N)` — только встроенные ожидания Playwright.

## API: клиент, шаги, assert'ы

- Использовать Playwright `request` или проектный API-клиент из `{profile.layout}` (напр. axios-обёртку).
- Логические действия — в `test.step(...)`. Если клиент — axios (не встроенная `request`-фикстура), тело/статус
  в Allure-шаг не попадают автоматически — прикреплять явно: `allure.attachment('Response', JSON.stringify(resp.data), 'application/json')`.
- После каждого запроса — конкретный `expect` (status, поля, структура).

## Severity (если reporter=allure)

Через Allure label API: `allure.severity('blocker'|'critical'|'normal'|'minor'|'trivial')` по категории из
coverage-matrix (Positive→blocker/critical, Boundary→normal, Negative→minor/trivial). Если
`{profile.severity_model}` не allure — помечать тегом/приоритетом вместо метки.

## Отчёт (Allure / HTML)

**Allure:** devDependency `allure-playwright`; в конфиге раннера добавить репортер, результаты — в общий каталог.
При Allure в `use` ОБЯЗАТЕЛЬНО `screenshot: 'on'` и `trace: 'on'` — значение `'only-on-failure'`/`'retain-on-failure'`
при Allure ЗАПРЕЩЕНО (при зелёном прогоне отчёт останется без скриншотов и трейсов):
```ts
reporter: [['list'], ['allure-playwright', { resultsDir: 'allure-results' }]],
use: {
  baseURL: BASE_URL,
  screenshot: 'on',   // при Allure — только 'on', НЕ 'only-on-failure'
  trace: 'on',        // при Allure — только 'on', НЕ 'retain-on-failure'
},
```
Настройки конфига НЕ заменяют `allure.attachment('screenshot', …)` в каждом шаге (см. раздел «UI: шаг теста +
скриншот в Allure») — нужны оба: явные вложения в шагах дают скриншот на каждом шаге, конфиг — трейс и скриншот
на уровне теста. Шаги/вложения/severity — как в разделах выше (`allure.step`, `allure.attachment`, `allure.severity`).

**HTML раннера (если Allure отклонён):**
```ts
reporter: [['list'], ['html', { outputFolder: 'playwright-report', open: 'never' }]],
```
Просмотр: `npx playwright show-report playwright-report`. В `.gitignore` — `playwright-report/`, `test-results/`.
Если Playwright запускается несколькими командами (по группам/слоям) — каждая перезаписывает `playwright-report/`:
задать каталог на команду, напр. `playwright-report/<группа>`, переменной окружения HTML-репортера
(`PLAYWRIGHT_HTML_OUTPUT_DIR` в новых версиях, `PLAYWRIGHT_HTML_REPORT` в старых — проверить по `--help`/документации
установленной версии), и выдать пользователю `show-report` на каждый каталог. Проще — выбрать Allure, который
копит результаты всех команд в общем `allure-results/`.

**Allure CLI** (генерация и просмотр отчёта) — один из вариантов, по согласию пользователя:
- `allure` из npm (Allure 3, без Java): `npx allure generate allure-results -o allure-report` / `npx allure open allure-report`;
- системный Allure 2 (нужна Java; brew/scoop/архив): `allure generate allure-results -o allure-report --clean` / `allure open allure-report`.
Если синтаксис CLI отличается в установленной версии — свериться с `allure --help`, не выдумывать флаги.
Отчёт смотреть через `allure open` (HTTP-сервер): `index.html`, открытый как файл, может показать пустую страницу.
Перед финальным прогоном (Step 11) каталоги `allure-results/` и `allure-report/` очищаются — поэтому флаг
`--clean` не обязателен.

## Запуск одного теста

```bash
cd {tests_root} && pnpm exec playwright test <file> [--project=<project>]
```

Группы и генерация отчёта — командами из `{profile.run_cmds}`.

## Code-quality маркеры для autotest-review (Playwright)

- `page.waitForTimeout` / `setTimeout`-сон → Critical.
- Прямые `page.locator(` / `page.getBy` в теле теста (не через POM) → Critical (UI).
- Прямой `axios.`/`fetch(`/`request.` в теле теста вместо API-клиента → Critical (API).
- Хардкод URL (`https?://`) вместо резолва адреса по `{profile.env_model}` → Critical.
- XPath / длинные CSS-цепочки → Warning.
