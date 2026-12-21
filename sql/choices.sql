SELECT
	b.id,
	to_char(b.start_day, 'DD.MM.YYYY'),
	to_char(b.end_day, 'DD.MM.YYYY'),
	to_char(b.created AT TIME ZONE 'UTC', 'DD.MM.YYYY HH24:MI:SS'),
	b.author
FROM mail.visible_reports a
JOIN mail.visible_reports b ON b.id <> a.id
	AND b.selection = a.selection
	AND a.direction = b.direction AND a.policy = b.policy
	AND b.rule_version = a.rule_version
	AND b.end_day - b.start_day = a.end_day - a.start_day
WHERE a.id = :key AND a.imported_summary IS NULL AND b.imported_summary IS NULL
ORDER BY b.created DESC, b.id DESC;
