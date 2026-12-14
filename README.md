# BigDataTrino
Анализ больших данных - лабораторная работа №4 - ETL реализованный с помощью Trino

## Решение

ETL целиком написан на Trino SQL. Trino подключён к PostgreSQL и ClickHouse как к двум
каталогам и одним запросом читает обе БД:

```
MOCK_DATA.csv, (1)…(4) ──init──▶ ClickHouse  petshop.mock_data ─┐
                                                                ├─ Trino ─▶ ClickHouse staging ─▶ star ─▶ reports
MOCK_DATA (5)…(9)      ──init──▶ PostgreSQL  public.mock_data ──┘           01_staging   02_star  03_reports
```

### Структура репозитория

| Путь | Назначение |
|---|---|
| `исходные данные/MOCK_DATA*.csv` | 10 исходных файлов по 1000 строк |
| `docker-compose.yml` | PostgreSQL 16, ClickHouse 24.8, Trino 476 в общей сети `bdt_lab` |
| `clickhouse/init/01_mock_data.sh` | создание `petshop.mock_data` в ClickHouse и загрузка первых 5 файлов |
| `postgres/init/01_mock_data.sql` | создание `mock_data` в PostgreSQL и загрузка следующих 5 файлов |
| `trino/catalog/*.properties` | каталоги Trino `clickhouse` и `postgresql` |
| `trino/lab/sql/01_staging.sql` | **Trino**: объединение двух источников, очистка, приведение типов |
| `trino/lab/sql/02_star.sql` | **Trino**: staging → звезда в ClickHouse |
| `trino/lab/sql/03_reports.sql` | **Trino**: звезда → 6 витрин в ClickHouse |
| `trino/lab/sql/04_check.sql` | **Trino**: сверка источников, звезды и витрин |
| `trino/lab/run_all.sh` | последовательный запуск всех скриптов |
| `checks/` | проверочные запросы на SQL самих БД (ClickHouse, PostgreSQL) |

### Модель «звезда» (ClickHouse, база `star`)

```
                     dim_date
                        │
  dim_customer ─── fact_sales ─── dim_product
                   ╱    │    ╲
         dim_seller     │     dim_supplier
                    dim_store
```

* Факт: `fact_sales` — одна строка на продажу (`quantity`, `unit_price`, `total_price`,
  ключи 6 измерений). По `source_system`, `source_file`, `source_id` продажу можно проследить до
  исходной строки.
* Измерения: `dim_customer`, `dim_seller`, `dim_store`, `dim_supplier`, `dim_product`, `dim_date`.

Что показал анализ исходных данных и как это учтено:

* `id` и `sale_*_id` повторяются в каждом файле (1..1000) и указывают на разных людей и товары,
  поэтому ключами не служат. Ключ продажи `sale_key` строится по паре (файл, `id`);
* покупатель, продавец, магазин и поставщик однозначно определяются по email
  (по 10 000 уникальных значений);
* у товара идентификатора нет, поэтому его естественный ключ — SHA-256 от всех атрибутов
  (`product_hash`);
* суррогатные ключи — `row_number()` по естественному ключу, поэтому они одинаковы
  от запуска к запуску;
* источники ведут себя по-разному: пустое поле CSV в PostgreSQL становится `NULL`, в ClickHouse —
  пустой строкой. В staging оба варианта приводятся к `NULL`, пробелы по краям обрезаются;
* даты записаны как `M/D/YYYY`. В источниках они хранятся строками, в `DATE` их переводит Trino;
* `sale_total_price` не равен `product_price * sale_quantity` ни в одной строке, поэтому выручка
  считается по `sale_total_price`.

### Витрины (ClickHouse, база `reports`)

Каждая витрина — отдельная таблица `MergeTree`. Топы читаются по колонкам `*_rank`, распределения —
по агрегатам группы (`category_*`, `country_*`, `city_*`), тренды — по колонкам сравнения периодов.

| Витрина | Ключ | Что внутри |
|---|---|---|
| `report_product_sales` | `product_key` | продажи и выручка; `quantity_rank` (топ-10); `category_revenue`, `category_share_pct`; `avg_rating`, `reviews_count` |
| `report_customer_sales` | `customer_key` | `total_spent`, `spent_rank` (топ-10); `avg_check`; `country_customers`, `country_customers_pct` |
| `report_time_sales` | `year, month` | `revenue`, `avg_order_value`; `mom_change_pct`, `qoq_change_pct`, `yoy_change_pct`; `quarter_revenue`, `year_revenue`, `ytd_revenue` |
| `report_store_sales` | `store_key` | `revenue`, `revenue_rank` (топ-5); `avg_check`; `city_*`, `country_*` |
| `report_supplier_sales` | `supplier_key` | `revenue`, `revenue_rank` (топ-5); `avg_product_price`; `country_*` |
| `report_product_quality` | `product_key` | `rating_rank_desc` / `rating_rank_asc`, `reviews_rank`; `corr_rating_quantity`, `corr_rating_revenue`, `corr_reviews_quantity` |

> Особенность данных: каждая из 10 000 строк описывает уникальных покупателя, магазин,
> поставщика и товар, поэтому на каждого приходится ровно одна продажа, и топы фактически
> ранжируют отдельные продажи. Содержательные срезы — категории, страны и месяцы.
> Данные только за 2021 год, поэтому `prev_year_revenue` и `yoy_change_pct` пустые (`NULL`).
> Корреляция рейтинга и объёма продаж ≈ 0.001, то есть связи нет.

## Как запустить и проверить

Нужен Docker Desktop. Свободными должны быть порты 5432, 8123, 9000, 8080.

**1. Поднять окружение.** БД при первом старте сами загружают CSV. `--wait` ждёт, пока в каждой
`mock_data` окажется ровно 5000 строк и запустится Trino.

```bash
docker compose up -d --wait
```

Если порты заняты, внешние порты можно поменять переменными `POSTGRES_PORT`,
`CLICKHOUSE_HTTP_PORT`, `CLICKHOUSE_TCP_PORT`, `TRINO_PORT`. Например, в PowerShell:

```powershell
$env:POSTGRES_PORT=5435; $env:CLICKHOUSE_HTTP_PORT=8124; $env:CLICKHOUSE_TCP_PORT=9001; $env:TRINO_PORT=8090; docker compose up -d --wait
```

**2. Запустить Trino-скрипты.** Все сразу, около 20 секунд:

```bash
docker compose exec trino bash run_all.sh
```

или по отдельности, в этом порядке:

```bash
docker compose exec trino trino --file sql/01_staging.sql
docker compose exec trino trino --file sql/02_star.sql
docker compose exec trino trino --file sql/03_reports.sql
docker compose exec trino trino --file sql/04_check.sql
```

Скрипты пересоздают таблицы, их можно запускать повторно. Запросы видны в Trino UI:
http://localhost:8080 (логин любой, без пароля).

**3. Проверить результат.** `04_check.sql` (последний шаг `run_all.sh`) показывает, что на всех слоях
одинаковые суммы: 10 000 продаж, 54 623 штуки, выручка 2 529 852.12, а фактов без измерений нет.
Отчёты — средствами самих БД:

```bash
docker compose exec clickhouse clickhouse-client -u trino --password trino --queries-file clickhouse.sql
docker compose exec postgres psql -U postgres -d petshop -f postgres.sql
```

Подключение из DBeaver:

| БД | Адрес | Логин / пароль | База |
|---|---|---|---|
| ClickHouse | `localhost:8123` | `trino` / `trino` | `petshop`, `staging`, `star`, `reports` |
| PostgreSQL | `localhost:5432` | `postgres` / `postgres` | `petshop` |
| Trino | `localhost:8080` | любой логин, без пароля | каталоги `clickhouse`, `postgresql` |

**4. Остановить окружение:** `docker compose down`. Чтобы удалить и данные: `docker compose down -v`.

---

## Условие

Одним из самых популярных фреймворков для анализа данных Big Data является Trino. Trino позволяет с помощью SQL анализировать большие объёмы данных.

Что необходимо сделать?

Необходимо реализовать ETL с помощью Trino, который трансформирует данные из источников ClickHouse (первые 5 файлов mock_data.csv) и PostgreSQL (следующие 5 файлов mock_data.csv) в модель данных снежинка/звезда в ClickHouse, а затем на основе модели данных снежинка/звезда создать ряд отчетов по данным в ClickHouse. Каждый отчет представляет собой отдельную таблицу в ClickHouse

Какие отчеты надо создать?
1. Витрина продаж по продуктам
Цель: Анализ выручки, количества продаж и популярности продуктов.
 - Топ-10 самых продаваемых продуктов.
 - Общая выручка по категориям продуктов.
 - Средний рейтинг и количество отзывов для каждого продукта.
2. Витрина продаж по клиентам
Цель: Анализ покупательского поведения и сегментация клиентов.
 - Топ-10 клиентов с наибольшей общей суммой покупок.
 - Распределение клиентов по странам.
 - Средний чек для каждого клиента.
3. Витрина продаж по времени
Цель: Анализ сезонности и трендов продаж.
 - Месячные и годовые тренды продаж.
 - Сравнение выручки за разные периоды.
 - Средний размер заказа по месяцам.
4. Витрина продаж по магазинам
Цель: Анализ эффективности магазинов.
 - Топ-5 магазинов с наибольшей выручкой.
 - Распределение продаж по городам и странам.
 - Средний чек для каждого магазина.
5. Витрина продаж по поставщикам
Цель: Анализ эффективности поставщиков.
 - Топ-5 поставщиков с наибольшей выручкой.
 - Средняя цена товаров от каждого поставщика.
 - Распределение продаж по странам поставщиков.
6. Витрина качества продукции
Цель: Анализ отзывов и рейтингов товаров.
 - Продукты с наивысшим и наименьшим рейтингом.
 - Корреляция между рейтингом и объемом продаж.
 - Продукты с наибольшим количеством отзывов.

![Лабораторная работа №4](https://github.com/user-attachments/assets/8cde5065-780b-46c3-867f-5d4332b42e28)


Алгоритм:
1. Клонируете к себе этот репозиторий.
2. Устанавливаете себе инструмент для работы с запросами SQL (рекомендую DBeaver).
3. Устанавливаете базу данных PostgreSQL (рекомендую установку через docker).
4. Устанавливаете базу данных ClickHouse (рекомендую установку через docker).
5. Устанавливаете Trino (рекомендую установку через Docker).
6. Скачиваете файлы с исходными данными mock_data( * ).csv, где ( * ) номера файлов. Всего 10 файлов, каждый по 1000 строк.
7. Импортируете данные в БД PostgreSQL (например, через механизм импорта csv в DBeaver). Всего в таблице mock_data должно находиться 5000 строк из 5 файлов.
8. Импортируете данные в БД ClickHouse (например, через механизм импорта csv в ClickHouse). Всего в таблице mock_data должно находиться 5000 строк из других 5 файлов.
9. Анализируете исходные данные с помощью запросов.
10. Выявляете сущности фактов и измерений.
11. Реализуете скрипты Trino, которые по аналогии с первой лабораторной работой перекладывают исходные данные из PostgreSQL и ClickHouse в модель снежинку/звезда в ClickHouse. (Убедитесь в коннективности Trino, PostgreSQL, ClickHouse настройте сеть между Trino, PostgreSQL, ClickHouse если используете Docker).
12. Устанавливаете ClickHouse (рекомендую установку через Docker. Убедитесь в коннективности Spark и Clickhouse, настройте сеть между Spark и ClickHouse).
13. Реализуете расчеты на Trino, которые создают все 6 перечисленных выше отчетов в виде 6 отдельных таблиц в ClickHouse.
14. Проверяете отчеты в каждой базе данных средствами языка самой БД (ClickHouse - SQL (DBeaver)).
15. Отправляете работу на проверку лаборантам.

Что должно быть результатом работы?

1. Репозиторий, в котором есть исходные данные mock_data().csv, где () номера файлов. Всего 10 файлов, каждый по 1000 строк.
2. Файл docker-compose.yml с установкой PostgreSQL, Trino, ClickHouse с заполненными данными в PostgreSQL, ClickHouse из файлов mock_data(*).csv.
3. Инструкция, как запускать Trino-скрипты для проверки лабораторной работы.
4. Код Trino трансформации данных из исходной модели в снежинку/звезду в ClickHouse.
5. Код Trino трансформации данных из снежинки/звезды в отчеты в ClickHouse.
