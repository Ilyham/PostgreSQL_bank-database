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
    ),

    CONSTRAINT chk_accounts_closed_on_date CHECK (
        closed_on >= opened_on
    ),

    CONSTRAINT chk_accounts_closed_on_balance CHECK(
        closed_on IS NULL OR balance = 0
    )
);


-- 2.7 transfers \ заявки на переводы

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
    )
);


-- 2.8 status_history \ история статусов перерводов

CREATE TABLE status_history (
    transfer_id BIGINT,
    step_no SMALLINT NOT NULL,
    status_id SMALLINT NOT NULL,
    changed_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    rejection_reason TEXT,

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
