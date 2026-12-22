-- ============================================================
-- 4. Статистика переводов по каналам отправки
--
-- Для приложения и отделений показать количество заявок, 
-- зарегистрированных за выбранный период, и долю заявок, 
-- получивших статус «Отклонен» к моменту формирования отчета
-- ============================================================

SET search_path TO bank;

-- Параметры запроса
\set date_from '2026-12-01'
\set date_to '2026-12-31'

-- Получение конечных статусов переводов
WITH final_statuses AS (
    SELECT
        sh.transfer_id,
        s.name AS status_name
    FROM status_history AS sh
    JOIN statuses AS s
        ON sh.status_id = s.status_id
    WHERE sh.step_no = 2
)

SELECT
    c.name AS channel,

    -- Общее количество заявок
    COUNT(t.transfer_id) AS total_transfers,

    -- Количество исполненных переводов
    COUNT(t.transfer_id) FILTER (
        WHERE fs.status_name = 'Исполнен'
    ) AS completed_transfers,

    -- Количество отклоненных переводов
    COUNT(t.transfer_id) FILTER (
        WHERE fs.status_name = 'Отклонен'
    ) AS rejected_transfers,

    -- Доля отклоненных заявок
    ROUND(
        100.0 * COUNT(t.transfer_id) FILTER (
            WHERE fs.status_name = 'Отклонен'
        ) / NULLIF(COUNT(t.transfer_id), 0),
        2
    ) AS rejection_rate_pct

FROM channels AS c

LEFT JOIN transfers AS t
    ON c.channel_id = t.channel_id
    AND t.created_at >= :'date_from'::DATE
    AND t.created_at < :'date_to'::DATE + INTERVAL '1 day'
LEFT JOIN final_statuses AS fs
    ON t.transfer_id = fs.transfer_id
GROUP BY
    c.channel_id,
    c.name
ORDER BY rejection_rate_pct DESC NULLS LAST;

