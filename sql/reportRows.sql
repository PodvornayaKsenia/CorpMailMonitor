SELECT
	event_id,
	sender,
	recipient,
	subject,
	to_char(sent AT TIME ZONE 'UTC', 'DD.MM.YYYY HH24:MI'),
	risk,
	coalesce(state, 'Не зафиксирован'),
	to_char(sent AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
FROM mail.visible_report_rows
JOIN mail.visible_reports reports ON reports.id = report_id
WHERE report_id = :key
ORDER BY
	CASE WHEN sorted THEN risk END DESC,
	CASE WHEN rule_version >= 2 THEN sent END,
	event_id
LIMIT 101
OFFSET :skip;