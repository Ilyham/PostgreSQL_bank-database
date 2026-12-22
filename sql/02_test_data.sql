-- ============================================================
-- Наполнение БД
-- ============================================================
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path TO bank;
SET LOCAL lock_timeout = '5s';
LOCK TABLE clients, bank_branches, account_types, channels, statuses,
    accounts, transfers, status_history IN SHARE ROW EXCLUSIVE MODE;

DO $seed$
DECLARE
    names text[] := ARRAY[
        'Иванов Иван Петрович','Смирнова Анна Игоревна','Орлов Максим Сергеевич',
        'Петрова Дарья Олеговна','Кузнецов Артем Андреевич','Морозова Мария Павловна',
        'Соколов Алексей Романович','Попова София Ильинична','Волков Дмитрий Игоревич',
        'Лебедева Алиса Максимовна','Новиков Павел Денисович','Крылова Елена Викторовна',
        'Михайлов Олег Антонович','Белова Ирина Дмитриевна','Зайцев Никита Олегович',
        'Фролова Вера Александровна','Козлов Андрей Иванович','Громова Полина Львовна',
        'Семенов Роман Алексеевич','Васильева Ольга Петровна'];
    branches integer[];
    kinds smallint[];
    ch smallint[];
    numbers text[] := ARRAY[]::text[];
    cid integer;
    src text;
    dst text;
    value_rub numeric(18,2);
    channel_no integer;
    initial_total numeric;
    expected text;
    tid bigint;
    actual text[];
BEGIN
    IF EXISTS (SELECT FROM clients) OR EXISTS (SELECT FROM bank_branches)
       OR EXISTS (SELECT FROM account_types) OR EXISTS (SELECT FROM channels)
       OR EXISTS (SELECT FROM statuses) OR EXISTS (SELECT FROM accounts)
       OR EXISTS (SELECT FROM transfers) OR EXISTS (SELECT FROM status_history) THEN
        RAISE EXCEPTION 'Загрузка отменена: в схеме bank уже есть данные. Ничего не удалено.';
    END IF;

    -- Справочники / Reference data
    INSERT INTO statuses (name, description) VALUES
        ('Создан','Заявка зарегистрирована'),
        ('Исполнен','Средства переведены'),
        ('Отклонен','Выполнение перевода невозможно');
    INSERT INTO channels (name) VALUES ('Мобильное приложение'), ('Отделение банка');
    INSERT INTO account_types (name, description) VALUES
        ('Текущий','Повседневные расходы'),
        ('Накопительный','Накопление средств'),
        ('Зарплатный','Получение заработной платы');
    INSERT INTO bank_branches (name, address) VALUES
        ('Центральное','Санкт-Петербург, Невский проспект, 25'),
        ('Приморское','Санкт-Петербург, улица Савушкина, 15'),
        ('Московское','Санкт-Петербург, Московский проспект, 100'),
        ('Петроградское','Санкт-Петербург, Каменноостровский проспект, 12'),
        ('Василеостровское','Санкт-Петербург, Средний проспект В.О., 34');
    SELECT array_agg(branch_id ORDER BY branch_id) INTO branches FROM bank_branches;
    SELECT array_agg(type_id ORDER BY type_id) INTO kinds FROM account_types;
    SELECT array_agg(channel_id ORDER BY channel_id) INTO ch FROM channels;

    -- Два счета на клиента. Индексы массива не зависят от ID в БД.
    FOR i IN 1..20 LOOP
        INSERT INTO clients (full_name) VALUES (names[i]) RETURNING client_id INTO cid;
        numbers := array_append(numbers, open_account(cid, branches[1+(i-1)%5], kinds[1+(i-1)%3]));
        numbers := array_append(numbers, open_account(cid, branches[1+(i-1)%5], kinds[1+i%3]));
        UPDATE accounts SET balance = 20000 + 1000*i WHERE account_no = numbers[2*i-1];
        UPDATE accounts SET balance = 500*i WHERE account_no = numbers[2*i];
    END LOOP;
    -- Закрытый счет с нулевым остатком
    UPDATE accounts SET balance = 0, closed_on = CURRENT_DATE WHERE account_no = numbers[40];
    SELECT sum(balance) INTO initial_total FROM accounts;

    -- Пять серий по 20 заявок. Историю создают только триггеры.
    FOR batch IN 1..5 LOOP
        FOR i IN 1..20 LOOP
            src := numbers[2*i-1];
            dst := numbers[2*(1+(i+batch-2)%19)];
            value_rub := 150 + 70*i + 55*batch + 0.25*batch;
            channel_no := CASE WHEN (i+batch)%3 = 0 THEN 2 ELSE 1 END;
            expected := 'Исполнен';
            IF i >= 17 THEN
                expected := 'Отклонен';
                CASE i
                    WHEN 17 THEN value_rub := 999999; channel_no := 1;
                    WHEN 18 THEN dst := '12345'; channel_no := 1;
                    WHEN 19 THEN dst := src; channel_no := 2;
                    WHEN 20 THEN dst := numbers[40]; channel_no := 2;
                END CASE;
            END IF;
            INSERT INTO transfers (sender_account_no, entered_recipient_no, amount, channel_id)
            VALUES (src, dst, value_rub, ch[channel_no]) RETURNING transfer_id INTO tid;
            SELECT array_agg(s.name ORDER BY h.step_no) INTO actual
            FROM status_history h JOIN statuses s USING (status_id)
            WHERE h.transfer_id = tid;
            IF actual IS DISTINCT FROM ARRAY['Создан',expected] THEN
                RAISE EXCEPTION 'Заявка %, ожидался статус %, история %', tid, expected, actual;
            END IF;
        END LOOP;
    END LOOP;

    -- Контроль перед фиксацией
    IF (SELECT count(*) FROM accounts) <> 40 OR (SELECT count(*) FROM transfers) <> 100
       OR (SELECT count(*) FROM status_history) <> 200
       OR (SELECT sum(balance) FROM accounts) IS DISTINCT FROM initial_total THEN
        RAISE EXCEPTION 'Ошибка проверки количества строк или суммы остатков';
    END IF;
END;
$seed$;

SELECT c.name AS channel, count(*) AS requests,
       count(*) FILTER (WHERE s.name = 'Исполнен') AS completed,
       count(*) FILTER (WHERE s.name = 'Отклонен') AS rejected
FROM transfers t JOIN channels c USING (channel_id)
JOIN status_history h USING (transfer_id) JOIN statuses s USING (status_id)
WHERE h.step_no = 2 GROUP BY c.name ORDER BY c.name;
SELECT count(*) AS accounts, sum(balance) AS total_balance FROM accounts;
SELECT min(created_at) AS period_start, max(created_at) AS period_end FROM transfers;
COMMIT;
\echo Seed complete: 20 clients, 40 accounts, 100 transfers, 200 history rows.
