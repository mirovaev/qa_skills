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
- Логические шаги — осмысленными блоками с комментарием или вложенными `describe`/`test.step`-эквивалентом.
  Если `{profile.reporter}` поддерживает шаги (напр. через allure-плагин) — оформлять шагами; иначе — комментарии.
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

`{profile.severity_model}`: если `none` — важность кодировать в имени теста/`describe` (напр. префикс `[P0]`) или
тегом; если allure-плагин подключён — его label API. Категория — из coverage-matrix (Positive→highest, Boundary→
normal, Negative→low).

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
