-- ============================================================
-- 5. Счета без исполненных исходящих переводов
-- 
-- Вывести номер счета, его тип и ФИО владельца. 
-- В результат должны попасть в том числе счета, по которым 
-- клиенты подавали заявки, но все они были отклонены.
-- ============================================================

SET search_path TO bank;

-- Параметры запроса
\set branch_id 5
\set date_from '2026-12-01'
\set date_to '2026-12-31'

SELECT
    b.name AS branch_name,
    a.account_no,
    atp.name AS account_type,
    c.full_name,
    a.balance

FROM accounts AS a
JOIN clients AS c
    ON a.client_id = c.client_id

JOIN account_types AS atp
    ON a.type_id = atp.type_id

JOIN bank_branches AS b
    ON a.branch_id = b.branch_id

WHERE a.branch_id = :branch_id
    -- Только открытые счета
    AND a.closed_on IS NULL
    -- Отсутствие исполненных исходящих переводов
    AND NOT EXISTS (
        SELECT 1
        FROM transfers AS t

        JOIN status_history AS sh
            ON t.transfer_id = sh.transfer_id

        JOIN statuses AS s
            ON sh.status_id = s.status_id

        WHERE t.sender_account_no = a.account_no
            AND s.name = 'Исполнен'
            AND sh.changed_at >= :'date_from'::DATE
            AND sh.changed_at < :'date_to'::DATE + INTERVAL '1 day'
    )
ORDER BY
    c.full_name,
    a.account_no;