# Runner adapter: pytest (Python)

Конкретика стека **pytest** для writer-скиллов. Грузится, когда `{profile.test_runner} = pytest`.
Общая методология — в SKILL.md writer-скилла; здесь — только pytest-специфика.
UI через pytest обычно = Playwright-for-Python или Selenium; API — `httpx`/`requests`.

## Установка зависимостей

```bash
cd {tests_root} && {profile.install_cmd}        # напр. poetry install / pip install -r requirements.txt
# для UI (Playwright-for-Python): playwright install <browser>
```

## Структура теста

- Один тест-кейс = одна функция `def test_...():` в отдельном файле (`test_<slug>.py`).
- Подготовка данных/состояния — через фикстуры pytest (`@pytest.fixture`) из `conftest.py` /
  `{profile.layout.fixtures_dir}`, не через глобальный мутируемый стейт.
- Логические шаги оформлять `with allure.step("..."):` (если `reporter=allure` через `allure-pytest`), иначе —
  осмысленными блоками с комментарием.

## API

```python
import allure
from <project_api_client> import api_client   # клиент из {profile.layout}, не сырой httpx в теле теста

def test_tc_api_1_login_success(api_tokens):
    with allure.step("POST /auth/login"):
        resp = api_client().post("/auth/login", json={...})
    assert resp.status_code == 200
    assert resp.json()["user"]["id"]
```

После каждого запроса — конкретный `assert` (status, поля, структура). Тело ответа прикреплять:
`allure.attach(resp.text, "Response", allure.attachment_type.JSON)`.

## UI (Playwright-for-Python)

- Селекторы приоритетом `get_by_role` / `get_by_label` / `get_by_test_id`; POM-классы в
  `{profile.layout.page_objects_dir}`.
- Запрещён `page.wait_for_timeout(...)` — встроенные ожидания / `expect(...).to_be_visible()`.
- `page` приходит фикстурой `pytest-playwright`; базовый URL — фикстурой `base_url`/из conftest по
  `{profile.env_model}`, не хардкод.

## Django + pytest (если backend = Django и используется pytest-django)

Признак: установлен `pytest-django`, в `conftest.py`/`pytest.ini` задан `DJANGO_SETTINGS_MODULE`, тесты лезут в
ORM-модели. Специфика:

- Доступ к БД — только с маркером `@pytest.mark.django_db` (иначе pytest-django блокирует ORM). Для UI-тестов,
  поднимающих сервер, использовать фикстуру `live_server` (её `live_server.url` — адрес SUT; не хардкодить).
- Отдельный тестовый `DJANGO_SETTINGS_MODULE` (тестовая БД/mock-оплата) — из conftest/`{profile.env_model}`.
- Фабрики данных — через ORM в фикстурах `conftest.py`/`{profile.layout.fixtures_dir}`, не в теле теста.
- Запуск — `pytest` (НЕ `manage.py test`). Если проект запускает тесты через `manage.py test` и тесты —
  классы `TestCase`, это другой раннер → адаптер `django-playwright`, не этот.

## Severity (если reporter=allure)

`@allure.severity(allure.severity_level.BLOCKER | CRITICAL | NORMAL | MINOR | TRIVIAL)` по категории из
coverage-matrix. Если `{profile.severity_model}` не allure — маркер pytest (`@pytest.mark.p0` и т.п.).

## Отчёт (Allure / HTML)

**Allure:** пакет `allure-pytest` (в dev/test-зависимости проекта); запуск каждого слоя с общим каталогом:
```bash
cd {tests_root} && pytest <тесты слоя> --alluredir=allure-results
```
Шаги/вложения/severity — `allure.step`, `allure.attach`, `@allure.severity` (см. выше).

**HTML раннера (если Allure отклонён):** плагин `pytest-html`:
`pytest <тесты слоя> --html=reports/<слой>.html --self-contained-html` — файл открывается напрямую, без сервера.
Самодостаточный файл: пользователю — markdown-ссылка на него. В `.gitignore` — `reports/`.

**Allure CLI** (генерация и просмотр отчёта) — один из вариантов, по согласию пользователя:
- `allure` из npm (Allure 3, без Java): `npx allure generate allure-results -o allure-report` / `npx allure open allure-report`;
- системный Allure 2 (нужна Java; brew/scoop/архив): `allure generate allure-results -o allure-report --clean` / `allure open allure-report`.
Если синтаксис CLI отличается в установленной версии — свериться с `allure --help`, не выдумывать флаги.
Отчёт смотреть через `allure open` (HTTP-сервер): `index.html`, открытый как файл, может показать пустую страницу.
Перед финальным прогоном (Step 11) каталоги `allure-results/` и `allure-report/` очищаются — поэтому флаг
`--clean` не обязателен.

## Запуск одного теста

```bash
cd {tests_root} && pytest <path>::<test_fn> [-m <marker>]
```

Группы и отчёт — командами из `{profile.run_cmds}`.

## Code-quality маркеры для autotest-review (pytest)

- `time.sleep(...)` / `page.wait_for_timeout` → Critical.
- Прямой `httpx.`/`requests.` в теле теста вместо API-клиента → Critical (API).
- Прямые селекторы в теле теста (не через POM) → Critical (UI).
- Хардкод URL вместо резолва по `{profile.env_model}` → Critical.
- `assert` без конкретного сравнения (голый `assert resp`) → Warning.
