# Runner adapter: Django test runner + Playwright (Python)

Конкретика связки **Django unittest-раннер (`manage.py test`) + Playwright-for-Python (sync API) поверх
`LiveServerTestCase`/`StaticLiveServerTestCase`** для writer-скиллов. Грузится, когда
`{profile.test_runner} = django-playwright`.

Тесты — классы `TestCase`/`LiveServerTestCase` с методами `def test_...` (unittest-стиль, а не pytest-функции с
фикстурами). UI-тесты водят Chromium через `playwright.sync_api`, сервер поднимает сам Django (LiveServer)
внутри теста. **Запуск — через `pytest` (pytest-django подхватывает эти unittest-классы без переписывания)**,
чтобы отчёт Allure был содержательным (см. «Отчёт»); вариант `manage.py test` остаётся запасным. Общая
методология — в SKILL.md writer-скилла; здесь — только специфика этой связки.

## Установка зависимостей

```bash
cd {tests_root} && {profile.install_cmd}                       # напр. pip install -r requirements.txt (в .venv)
cd {tests_root} && python -m playwright install chromium        # браузер для UI (один раз)
```

## Структура теста

- Один тест-кейс = один метод `def test_...(self)` (расположение — по `{profile.layout.ui_autotests_dir}`;
  обычно модули `test_*.py`). Несколько связанных методов могут жить в одном классе `TestCase`, но каждый
  тест-кейс остаётся отдельным методом с одним сценарием.
- Базовый класс — `StaticLiveServerTestCase` (раздаёт статику) или `LiveServerTestCase`. Браузер поднимать один
  раз на класс (`setUpClass`), свежий контекст/страницу — на каждый тест.
- Подготовка данных — через ORM-фабрики/`setUp` (фикстуры из `{profile.layout.fixtures_dir}` или фабричные
  функции рядом с базовым классом), не хардкод в теле теста.
- Адрес SUT — `self.live_server_url` (Django поднимает его сам); **не** хардкодить URL.
- Отдельный модуль settings для тестов (тестовая БД того же движка, что прод — см. «Правило тестовой БД» в
  `environment.md`; mock внешних сервисов и т.п.) — задаётся через `DJANGO_SETTINGS_MODULE`, берётся из
  `{profile.env_model}`/README проекта, не выдумывать. Движок БД на SQLite не подменять.

```python
from django.contrib.staticfiles.testing import StaticLiveServerTestCase
from playwright.sync_api import sync_playwright, expect

class LoginTest(StaticLiveServerTestCase):
    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        cls._pw = sync_playwright().start()
        cls.browser = cls._pw.chromium.launch()

    @classmethod
    def tearDownClass(cls):
        cls.browser.close(); cls._pw.stop(); super().tearDownClass()

    def setUp(self):
        self.page = self.browser.new_context().new_page()

    def test_tc_ui_1_login_success(self):   # TC-ID в имени метода
        self.page.goto(f"{self.live_server_url}/<path>", wait_until="networkidle")
        # действия как пользователь; данные — из фабрик/фикстур
        expect(self.page.get_by_role("button", name="<...>")).to_be_visible()
```

## Селекторы, ожидания, скриншоты

- Приоритет селекторов: `get_by_role` / `get_by_label` / `get_by_test_id` > текст > CSS > XPath. POM-классы — в
  `{profile.layout.page_objects_dir}`.
- Только условные ожидания Playwright (`expect(...).to_be_visible()`, `wait_until="networkidle"`). **Запрещены**
  `time.sleep(...)` / `page.wait_for_timeout(...)`.
- Скриншот после загрузки (не до): `self.page.screenshot(path=...)`; если `{profile.reporter}` = allure —
  прикреплять через allure, иначе сохранять в каталог артефактов.

## API-тесты (если нужны на этом стеке)

Чисто-HTTP проверки Django-эндпоинтов обычно пишут через `django.test.Client` (без браузера) в
`{profile.layout.api_autotests_dir}`: `self.client.post("/path", data)`, затем `assertEqual(resp.status_code, …)`
и проверка полей. URL резолвить через `reverse(...)`/путь приложения, не хардкодить хост.

## Severity

`{profile.severity_model}`: если `none` — важность кодировать в имени метода/классе (напр. `test_p0_...`) или
маркером; если подключён allure-плагин — его API. Категория — из coverage-matrix (Positive→highest,
Boundary→normal, Negative→low).

## Отчёт (Allure)

Allure для этого раннера — обязателен и единственный (решение прогона «без Allure» запрещено; `none` — только
по явному отказу пользователя, см. Step 9 qa-pipeline). Отчёт должен быть **содержательным** (шаги, severity,
вложения), а НЕ голый список статусов.

**Путь — нативный Allure через pytest-django** (НЕ JUnit XML: XML несёт только имя+статус, поэтому шаги/severity/
вложения в нём невозможны — это и давало пустой отчёт). Тесты при этом **НЕ переписываются**: они остаются
классами `TestCase`/`StaticLiveServerTestCase` — `pytest-django` запускает unittest-классы без изменений, нужно
лишь сменить команду запуска с `manage.py test` на `pytest`. Пакеты (test-зависимости): `pytest`,
`pytest-django`, `allure-pytest`. Настройка — `pytest.ini`/`pyproject.toml` с `DJANGO_SETTINGS_MODULE` =
тестовый settings-модуль проекта (`{profile.env_model}`; основной/продовый settings не трогать) и
`python_files = test_*.py` (если тесты называются иначе — указать их маску).
```bash
cd {tests_root} && DJANGO_SETTINGS_MODULE=<тестовый settings> pytest <тесты слоя> --alluredir=allure-results
```
Все слои пишут в общий `allure-results/`, затем `allure generate`. В отчёте **видны**: шаги `allure.step`,
вложения `allure.attach`, severity. Проверено: в unittest-`TestCase` под pytest `with allure.step(...)` и
`allure.attach(...)` работают; severity ставится `@allure.severity(...)` на классе/методе ИЛИ надёжнее —
`allure.dynamic.severity(...)` внутри метода; произвольные метки слоя — `allure.dynamic.label("layer", ...)`.
Если проект уже настроен на запуск только через `manage.py test` и переход на `pytest` нежелателен — применить
`TEST_RUNNER = 'pytest_django.runner.TestRunner'` и запускать `manage.py test ... -- --alluredir=allure-results`
(при этом `DJANGO_SETTINGS_MODULE` задаётся окружением/`--settings`, т.к. `--ds`/`--dc` несовместимы).

**Allure CLI** (генерация и просмотр отчёта) — ставится и запускается прогоном без спроса:
- `allure` из npm (Allure 3, без Java): `npx allure generate allure-results -o allure-report` / `npx allure open allure-report`;
- системный Allure 2 (нужна Java; brew/scoop/архив): `allure generate allure-results -o allure-report --clean` / `allure open allure-report`.
Если синтаксис CLI отличается в установленной версии — свериться с `allure --help`, не выдумывать флаги.
Отчёт смотреть через `allure open` (HTTP-сервер): `index.html`, открытый как файл, может показать пустую страницу.
Перед финальным прогоном (Step 11) каталоги `allure-results/` и `allure-report/` очищаются — поэтому флаг
`--clean` не обязателен.

## Запуск одного теста

```bash
cd {tests_root} && DJANGO_SETTINGS_MODULE=<тестовый settings> pytest <module>::<ClassName>::<test_method> --alluredir=allure-results
```

Набор/группы — командами из `{profile.run_cmds}` (напр. `pytest e2e/ --alluredir=allure-results`). Если групп
нет — прогонять общий набор, слои различать модулем/классом/маркером.

## Code-quality маркеры для autotest-review (django-playwright)

- `time.sleep(...)` / `page.wait_for_timeout(...)` → Critical.
- Хардкод URL вместо `self.live_server_url` / `reverse()` → Critical.
- Прямые селекторы в теле UI-теста (не через POM) → Critical (UI).
- `assert`/`assertTrue` без конкретного сравнения → Warning.
- Для API — «сырой» `requests`/`httpx` к внешнему хосту вместо `django.test.Client` для локального SUT → Warning.
