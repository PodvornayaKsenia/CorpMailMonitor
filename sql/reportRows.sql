SELECT
	event_id,
	sender,
	recipient,
	subject,
	to_char(sent AT TIME ZONE 'UTC', 'DD.MM.YYYY HH24:MI'),
	risk
FROM mail.visible_report_rows
JOIN mail.visible_reports reports ON reports.id = report_id
WHERE report_id = :key
ORDER BY
	CASE WHEN sorted THEN risk END DESC,
	CASE WHEN rule_version IN (2, 3) THEN sent END,
	event_id
LIMIT 101
OFFSET :skip;