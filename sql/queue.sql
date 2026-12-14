SELECT
	id,
	author,
	recipient,
	subject,
	to_char(sent AT TIME ZONE 'UTC', 'DD.MM.YYYY HH24:MI'),
	status,
	reviewer
FROM mail.queue
ORDER BY id DESC
LIMIT 101
OFFSET :skip;