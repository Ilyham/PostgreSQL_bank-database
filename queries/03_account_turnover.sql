-- ============================================================
-- 3. Денежный оборот по счетам клиента
-- Вывести информацию за указанный период
-- ============================================================

SET search_path TO bank;

-- Параметры запроса
\set client_id 10
\set date_from '2026-12-01'
\set date_to '2026-12-31'

-- Получение исполненных переводов за выбранный период

WITH completed_transfers AS (
    SELECT
        t.transfer_id,
        t.sender_account_no,
        t.recipient_account_no,
        t.amount

    FROM transfers AS t
    JOIN status_history AS sh
        ON t.transfer_id = sh.transfer_id
    JOIN statuses AS s
        ON sh.status_id = s.status_id

    WHERE s.name = 'Исполнен'
        AND sh.changed_at >= :'date_from'::DATE
        AND sh.changed_at < :'date_to'::DATE + INTERVAL '1 day'
)

SELECT
    c.client_id,
    c.full_name,
    a.account_no,
    atp.name AS account_type,

    -- Количество входящих переводов
    COUNT(ct.transfer_id) FILTER (
        WHERE ct.recipient_account_no = a.account_no
    ) AS incoming_count,

    -- Сумма входящих переводов
    COALESCE(
        SUM(ct.amount) FILTER (
            WHERE ct.recipient_account_no = a.account_no
        ), 0.00
    ) AS incoming_amount,

    -- Количество исходящих переводов
    COUNT(ct.transfer_id) FILTER (
        WHERE ct.sender_account_no = a.account_no
    ) AS outgoing_count,

    -- Сумма исходящих переводов
    COALESCE(
        SUM(ct.amount) FILTER (
            WHERE ct.sender_account_no = a.account_no
        ), 0.00
    ) AS outgoing_amount

FROM clients AS c

JOIN accounts AS a
    ON c.client_id = a.client_id

JOIN account_types AS atp
    ON a.type_id = atp.type_id

LEFT JOIN completed_transfers AS ct
    ON a.account_no = ct.sender_account_no
    OR a.account_no = ct.recipient_account_no

WHERE c.client_id = :client_id
GROUP BY
    c.client_id,
    c.full_name,
    a.account_no,
    atp.name
ORDER BY a.account_no;