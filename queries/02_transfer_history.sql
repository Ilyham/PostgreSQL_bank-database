-- ============================================================
-- 2. История изменения статусов перевода
--
-- Показать статусы в порядке их присвоения, время каждого 
-- изменения и причину отказа, если перевод был отклонен.
-- ============================================================

SET search_path TO bank;

-- Параметры запроса
\set transfer_id 80

SELECT
    sh.transfer_id,
    sh.step_no,
    s.name AS status_name,
    sh.changed_at,

    -- Причина отклонения 
    COALESCE(sh.rejection_reason, '-') AS rejection_reason

FROM status_history AS sh
JOIN statuses AS s
    ON sh.status_id = s.status_id
WHERE sh.transfer_id = :transfer_id
ORDER BY sh.step_no;

