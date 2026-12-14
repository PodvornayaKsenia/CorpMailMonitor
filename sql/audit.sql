SELECT
	id,
	actor,
	action,
	to_char(logged AT TIME ZONE 'UTC', 'DD.MM.YYYY HH24:MI:SS')
FROM mail.visible_audit
ORDER BY id DESC
LIMIT 101
OFFSET :skip;