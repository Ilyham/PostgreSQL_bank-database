-- ============================================================
-- Тестирование работоспособности
-- ============================================================

\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path TO bank;
SET LOCAL lock_timeout = '5s';

DO $test$
DECLARE
    c1 integer;
    c2 integer;
    branch integer;
    kind smallint;
    channel smallint;
    src text;
    dst text;
    tid bigint;
    test_case record;
    history text[];
    reason text;
    linked text;
    b1 numeric;
    b2 numeric;
BEGIN
    -- Справочники и два клиента
    INSERT INTO statuses (name, description) VALUES
        ('Создан', 'Заявка зарегистрирована'),
        ('Исполнен', 'Средства переведены'),
        ('Отклонен', 'Отказ в переводе')
    ON CONFLICT (name) DO NOTHING;

    INSERT INTO clients (full_name) VALUES ('Иванов Иван') RETURNING client_id INTO c1;
    INSERT INTO clients (full_name) VALUES ('Петров Петр') RETURNING client_id INTO c2;
    INSERT INTO bank_branches (name, address) VALUES ('Тестовое', 'Тестовая улица, 1')
        RETURNING branch_id INTO branch;
    INSERT INTO account_types (name, description) VALUES ('Тест ' || txid_current(), 'Тестовый счет')
        RETURNING type_id INTO kind;
    INSERT INTO channels (name) VALUES ('Тест ' || txid_current()) RETURNING channel_id INTO channel;

    src := open_account(c1, branch, kind);
    dst := open_account(c2, branch, kind);
    UPDATE accounts SET balance = 1000 WHERE account_no = src;

    -- Последовательные сценарии
    FOR test_case IN
        SELECT * FROM (VALUES
            (1, dst, 300, 'Исполнен', NULL::text, dst),
            (2, dst, 800, 'Отклонен', 'Недостаточно средств', dst),
            (3, '123', 50, 'Отклонен', 'Некорректный формат номера счета получателя', NULL)
        ) AS cases(n, target_no, amount_to_send, expected_status, expected_reason, expected_link)
        ORDER BY n
    LOOP
        -- Обработка только через триггер
        INSERT INTO transfers (sender_account_no, entered_recipient_no, amount, channel_id)
        VALUES (src, test_case.target_no, test_case.amount_to_send, channel)
        RETURNING transfer_id INTO tid;

        SELECT recipient_account_no INTO STRICT linked FROM transfers WHERE transfer_id = tid;
        SELECT array_agg(s.name ORDER BY h.step_no),
               max(h.rejection_reason) FILTER (WHERE h.step_no = 2)
        INTO history, reason
        FROM status_history h JOIN statuses s USING (status_id)
        WHERE h.transfer_id = tid;
        SELECT balance INTO STRICT b1 FROM accounts WHERE account_no = src;
        SELECT balance INTO STRICT b2 FROM accounts WHERE account_no = dst;

        -- После первого перевода оба отказа сохраняют остатки 700 и 300.
        
        IF b1 IS DISTINCT FROM 700 OR b2 IS DISTINCT FROM 300
           OR history IS DISTINCT FROM ARRAY['Создан', test_case.expected_status]
           OR linked IS DISTINCT FROM test_case.expected_link
           OR replace(reason, chr(1105), 'е') IS DISTINCT FROM test_case.expected_reason
        THEN
            RAISE EXCEPTION 'FAIL #%: transfer=%, balances=(%, %), history=%, reason=%, recipient=%',
                test_case.n, tid, b1, b2, history, reason, linked;
        END IF;
        RAISE NOTICE 'PASS #%: %, balances=(%, %), reason=%',
            test_case.n, history, b1, b2, coalesce(reason, '-');
    END LOOP;
END;
$test$;

ROLLBACK;
\echo PASS 3/3 - test rows rolled back