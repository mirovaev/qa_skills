# Runner adapter: bun test (Bun)

Конкретика раннера **`bun test`** (встроенный тест-раннер Bun, API совместим с Jest/`bun:test`) для
writer-скиллов. Грузится, когда `{profile.test_runner} = bun-test`. Общая методология — в SKILL.md writer-скилла;
здесь — только специфика bun. UI через bun обычно = Playwright-биндинги или happy-dom; API — `fetch`/обработчик
запроса напрямую (`bun:test` хорошо подходит для integration-тестов HTTP-хендлеров без поднятия сервера).

## Установка зависимостей

```bash
cd {tests_root} && {profile.install_cmd}        # напр. pnpm install  (bun доступен как CLI отдельно)
# bun — отдельный рантайм; проверить `bun --version`. Браузеры (если UI через Playwright-for-bun) — install по адаптеру playwright.
```

## Структура теста

- Один тест-кейс = одна функция `test("TC-...: ...", () => {...})` в отдельном файле (расположение — по
  `{profile.layout.*_autotests_dir}`; типовое имя `*.test.ts`).
- Импорт из `bun:test`: `import { test, expect, describe, beforeAll, afterAll } from "bun:test"`.
- Логические шаги. **Если репортер — Allure** (основной путь, см. «Отчёт»): каждый шаг — через `step(...)`
  из `allure-js-commons` (не комментарий); у теста — `description(...)` и `severity(...)`. Это даёт в отчёте
  непустое описание, видимые шаги и severity-поле — наравне с UI-слоем (единый подход). Только если Allure
  недоступен/отклонён — шаги комментариями, важность в имени.
- Подготовка состояния — через `beforeAll`/фикстуры из `{profile.layout.fixtures_dir}`, не глобальный мутируемый стейт.

## API (integration HTTP без поднятия сервера)

bun-тесты часто вызывают HTTP-обработчик приложения напрямую, передавая `Request` и получая `Response` — это
валидный integration-тест через HTTP-контракт (не unit), т.к. проверяется реальный роутинг/валидация/статусы.

```ts
import { test, expect, describe } from "bun:test";
// обработчик запроса и зависимости — из проектного модуля в {profile.layout.routes_src}, имя берётся из кода проекта
import { <requestHandler> } from "<api handler module from {profile.layout.routes_src}>";

describe("POST <endpoint>", () => {
  test("TC-API-1: success", async () => {
    const res = await <requestHandler>(new Request("http://local/<endpoint>", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ /* поля запроса — из схемы/фикстур проекта */ }),
    }), <deps>);                                                  // deps/фикстуры — из {profile.layout.fixtures_dir}
    expect(res.status).toBe(200);
    const json = await res.json();
    expect(json.<field>).toBeDefined();                          // конкретное поле — из контракта эндпоинта
  });
});
```

После каждого запроса — конкретный `expect` (status, поля, структура). Если нужен живой backend по
`{profile.env_model}` — обращаться к нему через `fetch`, адрес резолвить, не хардкодить.

## UI (если применимо)

bun сам браузер не водит — UI-тесты на bun используют Playwright-биндинги. В этом случае селекторы/POM/шаги —
по правилам адаптера `playwright-ts.md` (приоритет `getByRole`/`getByTestId`, POM в
`{profile.layout.page_objects_dir}`, без фиксированных пауз).

## Severity

`{profile.severity_model}`: **при Allure (основной путь) — `severity(...)` из `allure-js-commons`** (поле severity),
а не только префикс в имени. Префикс `[P0]`/тег — лишь когда Allure недоступен (`none`). Категория — из
coverage-matrix (Positive→highest, Boundary→normal, Negative→low). Префикс в имени `describe`/`test` можно
оставлять дополнительно для читабельности, но он не заменяет поле severity.

## Отчёт (Allure)

Allure обязателен и единственный (решение прогона «без Allure» запрещено; `none` — только по явному отказу
пользователя, см. Step 9 qa-pipeline).


**Основной путь — Allure-рантайм для bun** (единый подход с UI-слоем: описание + шаги + severity как поля
в отчёте, не пустые карточки). devDependency: `allure-bun` + `allure-js-commons` (одна мажорная линейка с
`allure-playwright`, если UI идёт через Playwright). Подключается preload-модулем при запуске; результаты —
в общий `allure-results/` (путь переопределяется `ALLURE_RESULTS_DIR`):
```bash
cd {tests_root} && ALLURE_RESULTS_DIR=allure-results bun test <тесты слоя> --preload allure-bun/setup
```
В тесте — функциональный API `allure-js-commons`:
```ts
import { description, severity, step, label, attachment, Severity } from "allure-js-commons";

test("TC-API-1: ...", async () => {
  await description("Назначение теста и что проверяется (непустое).");
  await severity(Severity.CRITICAL);                 // поле severity, НЕ только префикс в имени
  const res = await step("Отправить POST <endpoint>", async () => call(...));
  await step("Проверить статус и тело", async () => { expect(res.status).toBe(201); });
  // при желании — attachment('Response', JSON.stringify(res.json), 'application/json')
});
```
Проверено: `allure-bun/setup` и `allure-js-commons` резолвятся и работают в bun; `description`/`step`/`severity`
попадают в `*-result.json` и видны в отчёте. Если UI-слой идёт через Playwright — его репортер из адаптера
`playwright-ts` пишет в тот же `allure-results/`, отчёт единый.

**Fallback — JUnit XML → Allure** (ТОЛЬКО если `allure-bun` недоступен в среде; об ограничении предупредить):
```bash
cd {tests_root} && bun test <тесты слоя> --reporter=junit --reporter-outfile=allure-results/<слой>-junit.xml
```
Из JUnit в Allure **не попадают** описание, шаги и severity-поле — отчёт выходит «бедным» (пустые описания у
API-тестов). Это именно то, чего избегает основной путь; выбирать JUnit только вынужденно, с пометкой в итоге.

**HTML-отчёта у раннера нет; Allure — единственный путь** (рантайм, при недоступности — JUnit-fallback выше).

**Allure CLI** (генерация и просмотр отчёта) — ставится и запускается прогоном без спроса:
- `allure` из npm (Allure 3, без Java): `npx allure generate allure-results -o allure-report` / `npx allure open allure-report`;
- системный Allure 2 (нужна Java; brew/scoop/архив): `allure generate allure-results -o allure-report --clean` / `allure open allure-report`.
Если синтаксис CLI отличается в установленной версии — свериться с `allure --help`, не выдумывать флаги.
Отчёт смотреть через `allure open` (HTTP-сервер): `index.html`, открытый как файл, может показать пустую страницу.
Перед финальным прогоном (Step 11) каталоги `allure-results/` и `allure-report/` очищаются — поэтому флаг
`--clean` не обязателен.

## Запуск одного теста

```bash
cd {tests_root} && bun test <путь к файлу>            # один файл
cd {tests_root} && bun test <файл> -t "<имя теста>"   # по имени (grep)
```

Группы и прогон набора — командами из `{profile.run_cmds}` (напр. `bun test <dir>`). Если групп smoke/critical/…
в проекте нет — прогонять общий набор, слои различать тегом/папкой.

## Code-quality маркеры для autotest-review (bun)

- Фиксированная пауза: `Bun.sleep(...)` / `await new Promise(r => setTimeout(...))` / `setTimeout`-сон → Critical.
- Прямой `fetch(`/HTTP в теле теста вместо проектного клиента/хелпера (когда клиент есть) → Critical (API). Если
  проект намеренно тестирует обработчик напрямую через `Request`/`Response` — это нормальный паттерн, не нарушение.
- Прямые селекторы в теле UI-теста (не через POM) → Critical (UI).
- Хардкод URL (`https?://` для реального SUT) вместо резолва по `{profile.env_model}` → Critical.
- `expect(x)` без matcher'а / `assert` без сравнения → Warning.
