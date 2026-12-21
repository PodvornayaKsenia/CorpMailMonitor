SELECT
	to_char(r.start_day, 'YYYY-MM-DD'),
	to_char(r.end_day, 'YYYY-MM-DD'),
	CASE r.selection
		WHEN 0 THEN CASE WHEN coalesce(r.direction, 'Внешние исходящие') = 'Внешние исходящие' THEN 'Все внешние' ELSE 'Все письма' END
		WHEN 1 THEN 'Средний риск'
		WHEN 2 THEN 'Высокий риск'
		WHEN 3 THEN 'Спам'
		WHEN 4 THEN 'Карантин'
		WHEN 5 THEN 'На проверке'
		WHEN 6 THEN 'Отклонённые'
	END,
	coalesce((r.imported_summary ->> 'total')::bigint, count(s.event_id)),
	coalesce((r.imported_summary ->> 'low')::bigint, count(*) FILTER (WHERE s.risk < 40)),
	coalesce((r.imported_summary ->> 'review')::bigint, count(*) FILTER (WHERE s.risk BETWEEN 40 AND 79)),
	coalesce((r.imported_summary ->> 'high')::bigint, count(*) FILTER (WHERE s.risk >= 80)),
	r.imported_summary IS NOT NULL,
	coalesce(r.direction, 'Внешние исходящие'),
	coalesce((r.imported_summary ->> 'detailed')::boolean, false)
FROM mail.visible_reports r
LEFT JOIN mail.visible_report_rows s ON r.id = s.report_id
WHERE r.id = :key
GROUP BY r.id, r.start_day, r.end_day, r.selection, r.created, r.imported_summary, r.direction;
