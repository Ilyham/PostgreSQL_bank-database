-- ============================================================
-- 1. История переводов по выбранному счету за период

-- Вывести дату оформления, направление перевода, сумму, 
-- номер второго счета и текущий статус. 
-- Для отклоненной исходящей заявки показать введенный номер получателя.
-- ============================================================

SET search_path TO bank;

-- Параметры запроса
\set account_no '00000000000000000010'
\set date_from '2026-12-01'
\set date_to '2026-12-31'

-- Определение актуального статуса каждого перевода

WITH ranked_statuses AS (
    SELECT
        sh.transfer_id,
        s.name AS status_name,

        ROW_NUMBER() OVER (
            PARTITION BY sh.transfer_id
            ORDER BY sh.step_no DESC
        ) AS rn

    FROM status_history AS sh
    JOIN statuses AS s
        ON sh.status_id = s.status_id
)

SELECT
    t.transfer_id,
    t.created_at,

    -- Определение направления перевода
    CASE
        WHEN t.sender_account_no = :'account_no'
            THEN 'Исходящий'
        WHEN t.recipient_account_no = :'account_no'
            THEN 'Входящий'
    END AS direction,

    t.amount,

    -- Определение номера второго счета
    CASE
        WHEN t.sender_account_no = :'account_no'
            THEN t.entered_recipient_no
        WHEN t.recipient_account_no = :'account_no'
            THEN t.sender_account_no
    END AS second_account_no,

    rs.status_name

FROM transfers AS t
JOIN ranked_statuses AS rs
    ON t.transfer_id = rs.transfer_id

WHERE rs.rn = 1

    -- Фильтрация по выбранному счету
    AND (
        t.sender_account_no = :'account_no'
        OR t.recipient_account_no = :'account_no'
    )

    -- Фильтрация по периоду
    AND t.created_at >= :'date_from'::DATE
    AND t.created_at < :'date_to'::DATE + INTERVAL '1 day'

ORDER BY
    t.created_at DESC,
    t.transfer_id DESC;
