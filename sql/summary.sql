SELECT
	to_char(r.start_day, 'YYYY-MM-DD'),
	to_char(r.end_day, 'YYYY-MM-DD'),
	CASE r.selection
		WHEN 0 THEN 'Все внешние'
		WHEN 1 THEN 'Требуют проверки'
		ELSE 'Высокий риск'
	END,
	coalesce((r.imported_summary ->> 'total')::bigint, count(s.event_id)),
	coalesce((r.imported_summary ->> 'low')::bigint, count(*) FILTER (WHERE s.risk < 40)),
	coalesce((r.imported_summary ->> 'review')::bigint, count(*) FILTER (WHERE s.risk BETWEEN 40 AND 79)),
	coalesce((r.imported_summary ->> 'high')::bigint, count(*) FILTER (WHERE s.risk >= 80)),
	r.imported_summary IS NOT NULL
FROM mail.visible_reports r
LEFT JOIN mail.visible_report_rows s ON r.id = s.report_id
WHERE r.id = :key
GROUP BY r.id, r.start_day, r.end_day, r.selection, r.created, r.imported_summary;
