-- ============================================================
-- 1. Создание схемы
-- ============================================================

CREATE SCHEMA bank;

SET search_path TO bank;


-- ============================================================
-- 2. Создание таблиц
-- ============================================================

-- 2.1 clients \ клиенты

CREATE TABLE clients (
    client_id INT GENERATED ALWAYS AS IDENTITY,
    full_name TEXT NOT NULL,

    CONSTRAINT pk_clients PRIMARY KEY (client_id),

    CONSTRAINT chk_clients_full_name CHECK (
        full_name ~ '^[А-ЯЁ][а-яё]+(-[А-ЯЁ][а-яё]+)?( [А-ЯЁ][а-яё]+(-[А-ЯЁ][а-яё]+)?){1,2}$'
    )
);


-- 2.2 bank_branches \ отделения банка

CREATE TABLE bank_branches (
    branch_id INT GENERATED ALWAYS AS IDENTITY,
    name TEXT NOT NULL,
    address TEXT NOT NULL,

    CONSTRAINT pk_bank_branches PRIMARY KEY (branch_id),

    CONSTRAINT chk_bank_branches_name CHECK (
        LENGTH(TRIM(name)) >= 2
    ),

    CONSTRAINT chk_bank_branches_address CHECK (
        LENGTH(TRIM(address)) >= 2
    )
);


-- 2.3 account_types \ типы счетов

CREATE TABLE account_types (
    type_id SMALLINT GENERATED ALWAYS AS IDENTITY,
    name TEXT NOT NULL,
    description TEXT NOT NULL,

    CONSTRAINT pk_account_types PRIMARY KEY (type_id),

    CONSTRAINT chk_account_types_name CHECK (
        LENGTH(TRIM(name)) >= 2
    ),

    CONSTRAINT chk_account_types_description CHECK (
        LENGTH(TRIM(description)) >= 2
    ),

    CONSTRAINT uq_account_types_name UNIQUE (name)
);


-- 2.4 channels \ каналы отправки

CREATE TABLE channels (
    channel_id SMALLINT GENERATED ALWAYS AS IDENTITY,
    name TEXT NOT NULL,

    CONSTRAINT pk_channels PRIMARY KEY (channel_id),

    CONSTRAINT chk_channels_name CHECK (
        LENGTH(TRIM(name)) >= 2
        AND name = TRIM(name)
        ),

    CONSTRAINT uq_channels_name UNIQUE (name)
);


-- 2.5 statuses \ статусы переводов

CREATE TABLE statuses (
    status_id SMALLINT GENERATED ALWAYS AS IDENTITY,
    name TEXT NOT NULL,
    description TEXT NOT NULL,

    CONSTRAINT pk_statuses PRIMARY KEY (status_id),

    CONSTRAINT chk_statuses_name CHECK (
        LENGTH(TRIM(name)) >= 2
        AND name = TRIM(name)
        ),
    CONSTRAINT chk_statuses_description CHECK (
        LENGTH(TRIM(description)) >= 2
        ),
    
     CONSTRAINT uq_statuses_name UNIQUE (name)
);


-- 2.6 accounts \ счета

CREATE TABLE accounts (
    account_no VARCHAR(20),
    client_id INT NOT NULL,
    branch_id INT NOT NULL,
    type_id SMALLINT NOT NULL,
    balance NUMERIC(18, 2) NOT NULL DEFAULT 0,
    opened_on DATE NOT NULL DEFAULT CURRENT_DATE,
    closed_on DATE,

    CONSTRAINT pk_accounts PRIMARY KEY (account_no),

    CONSTRAINT chk_accounts_account_no CHECK (
        account_no ~ '^[0-9]{20}$'
    ),

    CONSTRAINT fk_accounts_client_id
        FOREIGN KEY (client_id)
        REFERENCES clients(client_id)
        ON DELETE RESTRICT
        ON UPDATE CASCADE,

    CONSTRAINT fk_accounts_branch_id
        FOREIGN KEY (branch_id)
        REFERENCES bank_branches(branch_id)
        ON DELETE RESTRICT
        ON UPDATE CASCADE,
    
    CONSTRAINT fk_accounts_type_id
        FOREIGN KEY (type_id)
        REFERENCES account_types(type_id)
        ON DELETE RESTRICT
        ON UPDATE CASCADE,
    
    CONSTRAINT chk_accounts_balance CHECK (
        balance >= 0
        AND balance <> 'NaN'::NUMERIC
    ),

    CONSTRAINT chk_accounts_closed_on_date CHECK (
        closed_on >= opened_on
    ),

-- закрытие счета допускается только при нулевом остатке
    CONSTRAINT chk_accounts_closed_on_balance CHECK(
        closed_on IS NULL OR balance = 0
    )
);


-- 2.7 transfers \ заявки на переводы
-- введенный номер получателя сохраняется даже при отсутствии счета

CREATE TABLE transfers (
    transfer_id BIGINT GENERATED ALWAYS AS IDENTITY,
    sender_account_no VARCHAR(20) NOT NULL,
    entered_recipient_no TEXT NOT NULL,
    recipient_account_no VARCHAR(20),
    amount NUMERIC(18, 2) NOT NULL,
    channel_id SMALLINT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT pk_transfers PRIMARY KEY (transfer_id),

    CONSTRAINT fk_transfers_sender_account_no
        FOREIGN KEY (sender_account_no)
        REFERENCES accounts(account_no)
        ON DELETE RESTRICT
        ON UPDATE RESTRICT,
    
    CONSTRAINT fk_transfers_recipient_account_no
        FOREIGN KEY (recipient_account_no)
        REFERENCES accounts(account_no)
        ON DELETE RESTRICT
        ON UPDATE RESTRICT,
    
    CONSTRAINT fk_transfers_channel_id
        FOREIGN KEY (channel_id)
        REFERENCES channels(channel_id)
        ON DELETE RESTRICT
        ON UPDATE CASCADE,
    
    CONSTRAINT chk_transfers_entered_recipient_no CHECK(
        LENGTH(TRIM(entered_recipient_no)) > 0
    ),

    CONSTRAINT chk_transfers_recipient_account_no CHECK(
        recipient_account_no IS NULL
        OR recipient_account_no = entered_recipient_no
    ),

    CONSTRAINT chk_transfers_amount CHECK(
        amount > 0
        AND amount <> 'NaN'::NUMERIC
    )
);


-- 2.8 status_history \ история статусов переводов

CREATE TABLE status_history (
    transfer_id BIGINT,
    step_no SMALLINT NOT NULL,
    status_id SMALLINT NOT NULL,
    changed_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    rejection_reason TEXT,

-- составной ключ обеспечивает уникальность этапа внутри перевода
    CONSTRAINT pk_status_history 
        PRIMARY KEY (transfer_id, step_no),
    
    CONSTRAINT fk_status_history_transfer_id
        FOREIGN KEY (transfer_id)
        REFERENCES transfers(transfer_id)
        ON DELETE RESTRICT
        ON UPDATE RESTRICT,

    CONSTRAINT fk_status_history_status_id
        FOREIGN KEY (status_id)
        REFERENCES statuses(status_id)
        ON DELETE RESTRICT
        ON UPDATE RESTRICT,

    CONSTRAINT uq_status_history_status_id
        UNIQUE (transfer_id, status_id),

    CONSTRAINT chk_status_history_step_no CHECK (
        step_no IN (1, 2)
    ),

    CONSTRAINT chk_status_history_rejection_reason CHECK (
        LENGTH(TRIM(rejection_reason)) > 0
    )
);




-- ============================================================
-- 3. Создание последовательностей
-- ============================================================

-- 3.1 Генерация номеров банковских счетов

CREATE SEQUENCE account_no_seq
    AS BIGINT
    START WITH 1
    INCREMENT BY 1
    CACHE 1
    NO CYCLE;



-- ============================================================
-- 4. Хранимые функции
-- ============================================================

-- 4.1. open_account \ открытие банковского счета

CREATE OR REPLACE FUNCTION open_account(
    -- Входные параметры
    p_client_id accounts.client_id%TYPE,
    p_branch_id accounts.branch_id%TYPE,
    p_type_id accounts.type_id%TYPE
)
RETURNS VARCHAR(20)
LANGUAGE plpgsql
AS $$
DECLARE
    -- Локальные переменные
    v_account_no accounts.account_no%TYPE;

BEGIN
    -- Создание банковского счета

    INSERT INTO accounts (
        account_no,
        client_id,
        branch_id,
        type_id
    )
    VALUES (
        LPAD(nextval('account_no_seq')::TEXT, 20, '0'),
        p_client_id,
        p_branch_id,
        p_type_id
    )
    RETURNING account_no INTO v_account_no;

    -- Возвращение номера счета

    RETURN v_account_no;
END;
$$;


-- 4.2. process_transfer \ обработка банковского перевода

CREATE OR REPLACE FUNCTION process_transfer(
    -- Входные параметры
    p_transfer_id transfers.transfer_id%TYPE
)

RETURNS VOID
LANGUAGE plpgsql
AS $$
DECLARE
    -- Локальные переменные
    v_transfer transfers%ROWTYPE;
    -- для причин отклонения
    v_rejection_reason status_history.rejection_reason%TYPE;
    -- информация о счетах 
    v_sender accounts%ROWTYPE;
    v_recipient accounts%ROWTYPE;



BEGIN
    SELECT *
    INTO v_transfer
    FROM transfers
    WHERE transfer_id = p_transfer_id
    FOR UPDATE;

    -- проверка существования перевода
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Перевод с таким идентификатором: % - не найден',
        p_transfer_id;
    END IF;

    -- проверка что перевод уже получил конечный статус
    IF EXISTS (
        SELECT 1
        FROM status_history
        WHERE 
            transfer_id = p_transfer_id
            AND step_no = 2
    ) THEN
        RAISE EXCEPTION 'Перевод с таким идентификатором: % - уже обработан',
        p_transfer_id;
    END IF;


    -- проверка наличия начального статуса
    IF NOT EXISTS (
        SELECT 1
        FROM status_history AS sh
        JOIN statuses AS s
            ON sh.status_id = s.status_id
        WHERE sh.transfer_id = p_transfer_id
            AND sh.step_no = 1
            AND s.name = 'Создан'
    ) THEN
        RAISE EXCEPTION 'Перевод с идентификатором % не имеет статуса «Создан»',
            p_transfer_id;
    END IF;

    -- проверка формата введенного номера
    IF v_transfer.entered_recipient_no !~ '^[0-9]{20}$' THEN
        v_rejection_reason := 'Некорректный формат номера счета получателя';

    -- проверка совпадения счетов
    ELSIF v_transfer.entered_recipient_no = v_transfer.sender_account_no THEN
        v_rejection_reason := 'Счет отправителя совпадает со счетом получателя';
        v_recipient.account_no := v_transfer.sender_account_no;
    END IF;


    IF v_rejection_reason IS NULL THEN

        -- Блокировка счетов
        PERFORM 1
        FROM accounts
        WHERE account_no IN (
          v_transfer.sender_account_no, 
          v_transfer.entered_recipient_no
          )
        ORDER BY account_no
        FOR NO KEY UPDATE;

        -- Получение информации об отправителе
        SELECT * INTO v_sender
        FROM accounts
        WHERE account_no = v_transfer.sender_account_no;

        -- Получение информации о получателе
        SELECT * INTO v_recipient
        FROM accounts
        WHERE account_no = v_transfer.entered_recipient_no
        FOR NO KEY UPDATE;

        -- Проверка счетов
        IF NOT FOUND THEN
            v_rejection_reason := 'Счет получателя не найден';
        
        ELSIF v_sender.closed_on IS NOT NULL THEN
            v_rejection_reason := 'Счет отправителя закрыт';
        
        ELSIF v_recipient.closed_on IS NOT NULL THEN
            v_rejection_reason := 'Счет получателя закрыт';

        ELSIF v_sender.balance < v_transfer.amount THEN
            v_rejection_reason := 'Недостаточно средств';

        END IF;

    END IF;


    IF v_recipient.account_no IS NOT NULL THEN

        -- Сохранение найденного получателя
        UPDATE transfers
        SET recipient_account_no = v_recipient.account_no
        WHERE transfer_id = p_transfer_id;

    END IF;


    -- Регистрация отклоненного перевода

    IF v_rejection_reason IS NOT NULL THEN

        INSERT INTO status_history (
            transfer_id,
            step_no,
            status_id,
            rejection_reason
        )
        VALUES (
            p_transfer_id,
            2,
            (SELECT status_id FROM statuses WHERE name = 'Отклонен'),
            v_rejection_reason
        );

        RETURN;

    END IF;

    -- Наконец-то сам перевод...

    -- Списание
    UPDATE accounts
    SET balance = balance - v_transfer.amount
    WHERE account_no = v_sender.account_no;

    -- Зачисление
    UPDATE accounts
    SET balance = balance + v_transfer.amount
    WHERE account_no = v_recipient.account_no;

    -- Регистрация успешного перевода
    INSERT INTO status_history (
        transfer_id,
        step_no,
        status_id
    )
    VALUES (
        p_transfer_id,
        2,
        (SELECT status_id FROM statuses WHERE name = 'Исполнен')
    );


    RETURN;
END;
$$;





-- ============================================================
-- 5. Триггерные функции
-- ============================================================

-- 5.1. validate_status_history() \ проверка истории статусов

CREATE OR REPLACE FUNCTION validate_status_history()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    -- Локальные переменные
    v_status_name statuses.name%TYPE;
    v_first_changed_at status_history.changed_at%TYPE;

BEGIN
    -- Получение названия статуса
    SELECT name INTO v_status_name
    FROM statuses
    WHERE status_id = NEW.status_id;

    -- Проверка существования статуса
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Статус с идентификатором % не найден',
            NEW.status_id;
    END IF;

    -- Проверка первого этапа
    IF NEW.step_no = 1 AND v_status_name <> 'Создан' THEN
        RAISE EXCEPTION 
            'На первом этапе допустим только статус «Создан». Получен статус «%»',
            v_status_name;
    END IF;

    -- Проверка второго этапа
    IF NEW.step_no = 2 AND v_status_name NOT IN ('Исполнен', 'Отклонен') THEN
        RAISE EXCEPTION 
            'На втором этапе допустимы только статусы «Исполнен» и «Отклонен». Получен статус «%»',
            v_status_name;
    END IF;

    IF NEW.step_no = 2 THEN

        -- Получение времени первого этапа
        SELECT changed_at
        INTO v_first_changed_at
        FROM status_history
        WHERE
            transfer_id = NEW.transfer_id
            AND step_no = 1;

        -- Проверка существования первого этапа
        IF NOT FOUND THEN
            RAISE EXCEPTION
                'Для перевода с идентификатором % отсутствует первый этап',
                NEW.transfer_id;
        END IF;

        -- Проверка хронологии 
        IF NEW.changed_at < v_first_changed_at THEN
            RAISE EXCEPTION
                'Время второго этапа (%) не может предшествовать времени первого этапа (%)',
                NEW.changed_at,
                v_first_changed_at;
        END IF;

    END IF;

    -- Проверка причины отказа
    IF v_status_name = 'Отклонен'
        AND NULLIF(BTRIM(NEW.rejection_reason), '') IS NULL THEN
        RAISE EXCEPTION
            'Для отклоненного перевода необходимо указать причину отказа';

    ELSIF v_status_name <> 'Отклонен'
        AND NEW.rejection_reason IS NOT NULL THEN
        RAISE EXCEPTION
            'Для статуса «%» причина отказа должна отсутствовать',
            v_status_name;

    END IF;

    RETURN NEW;
END;
$$;


-- 5.2. handle_new_transfer() \ автоматическая обработка перевода

CREATE OR REPLACE FUNCTION handle_new_transfer()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN

    -- Регистрация начального статуса

    INSERT INTO status_history (
        transfer_id,
        step_no,
        status_id
    )
    VALUES (
        NEW.transfer_id,
        1,
        (SELECT status_id FROM statuses WHERE name = 'Создан')
    );

    -- Обработка перевода / Process transfer

    PERFORM process_transfer(NEW.transfer_id);

    RETURN NEW;
END;
$$;



-- ============================================================
-- 6. Создание триггеров 
-- ============================================================

-- 6.1. Проверка истории статусов 

CREATE TRIGGER trg_validate_status_history
BEFORE INSERT ON status_history
FOR EACH ROW
EXECUTE FUNCTION validate_status_history();

-- 6.2 Автоматическая обработка перевода
CREATE TRIGGER trg_handle_new_transfer
AFTER INSERT ON transfers
FOR EACH ROW
EXECUTE FUNCTION handle_new_transfer();
