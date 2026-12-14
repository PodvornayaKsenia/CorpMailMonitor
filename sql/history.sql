SELECT
	id,
	to_char(logged AT TIME ZONE 'UTC', 'DD.MM.YYYY HH24:MI:SS'),
	actor,
	field,
	old_value,
	new_value
FROM mail.visible_history
WHERE event_id = :key
ORDER BY id DESC
LIMIT 101 OFFSET :skip;
