SELECT
	to_char(r.start_day, 'YYYY-MM-DD'),
	to_char(r.end_day, 'YYYY-MM-DD'),
	CASE r.selection
		WHEN 0 THEN 'Все внешние'
		WHEN 1 THEN 'Требуют проверки'
		ELSE 'Высокий риск'
	END,
	count(s.event_id),
	count(*) FILTER (WHERE s.risk < 40),
	count(*) FILTER (WHERE s.risk BETWEEN 40 AND 79),
	count(*) FILTER (WHERE s.risk >= 80)
FROM mail.visible_reports r
LEFT JOIN mail.visible_report_rows s ON r.id = s.report_id
WHERE r.id = :key
GROUP BY r.id, r.start_day, r.end_day, r.selection, r.created;
