# Runner adapter: Django test runner + Playwright (Python)

Конкретика связки **Django unittest-раннер (`manage.py test`) + Playwright-for-Python (sync API) поверх
`LiveServerTestCase`/`StaticLiveServerTestCase`** для writer-скиллов. Грузится, когда
`{profile.test_runner} = django-playwright`.

Это НЕ pytest: тесты — классы `TestCase`/`LiveServerTestCase` с методами `def test_...`, а не функции с
pytest-фикстурами; запуск — через `manage.py test`, а не `pytest`. UI-тесты водят Chromium через
`playwright.sync_api`, сервер поднимает сам Django (LiveServer) внутри теста. Общая методология — в SKILL.md
writer-скилла; здесь — только специфика этой связки.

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
- Отдельный модуль settings для тестов (SQLite/mock-оплата и т.п.) — задаётся через `DJANGO_SETTINGS_MODULE`,
  берётся из `{profile.env_model}`/README проекта, не выдумывать.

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

## Отчёт (Allure / HTML)

Django unittest-раннер не пишет Allure напрямую. Универсальный путь — **JUnit XML → Allure**: пакет
`unittest-xml-reporting` и XML-раннер Django, подключённый только на время прогона флагом `--testrunner`.
Каталог вывода XML-раннер берёт из настройки `TEST_OUTPUT_DIR` — задать её в **тестовом** settings-модуле
(который проект уже использует для тестов, `{profile.env_model}`) равной `allure-results`; основной/продовый
settings не трогать. Если тестового settings-модуля нет — спросить пользователя, куда добавить настройку.
```bash
cd {tests_root} && python manage.py test <тесты слоя> \
  --testrunner=xmlrunner.extra.djangotestrunner.XMLTestRunner
```
XML-файлы всех слоёв — в общем `allure-results/`, затем `allure generate`. Шаги внутри теста в таком отчёте не
видны — **допустимое исключение** из требования «шаги в отчёте» writer-скиллов для этого раннера: вместо шагов —
понятные имена тестов (с TC ID) и сообщения assert'ов. Если проект использует pytest-django —
брать адаптер `pytest` (`allure-pytest`).

**HTML-отчёта раннера нет.** В вопросе Step 9 qa-pipeline для этого раннера предлагать только Allure (через
JUnit XML). Если пользователь отказался — `report: none-by-user`, без подмены отчёта сводкой.

**Allure CLI** (генерация и просмотр отчёта) — один из вариантов, по согласию пользователя:
- `allure` из npm (Allure 3, без Java): `npx allure generate allure-results -o allure-report` / `npx allure open allure-report`;
- системный Allure 2 (нужна Java; brew/scoop/архив): `allure generate allure-results -o allure-report --clean` / `allure open allure-report`.
Если синтаксис CLI отличается в установленной версии — свериться с `allure --help`, не выдумывать флаги.
Отчёт смотреть через `allure open` (HTTP-сервер): `index.html`, открытый как файл, может показать пустую страницу.
Перед финальным прогоном (Step 11) каталоги `allure-results/` и `allure-report/` очищаются — поэтому флаг
`--clean` не обязателен.

## Запуск одного теста

```bash
cd {tests_root} && <env из профиля> python manage.py test <module>.<ClassName>.<test_method> --no-input
```

Набор/группы — командами из `{profile.run_cmds}` (напр. `python manage.py test e2e`). Если групп нет — прогонять
общий набор, слои различать модулем/классом.

## Code-quality маркеры для autotest-review (django-playwright)

- `time.sleep(...)` / `page.wait_for_timeout(...)` → Critical.
- Хардкод URL вместо `self.live_server_url` / `reverse()` → Critical.
- Прямые селекторы в теле UI-теста (не через POM) → Critical (UI).
- `assert`/`assertTrue` без конкретного сравнения → Warning.
- Для API — «сырой» `requests`/`httpx` к внешнему хосту вместо `django.test.Client` для локального SUT → Warning.
