SELECT
	id, sender, recipient, subject,
	to_char(sent AT TIME ZONE 'UTC', 'DD.MM.YYYY HH24:MI'),
	risk, status, message::text, false AS legacy, version
FROM mail.scores
WHERE status IN ('Карантин', 'На проверке')
	AND mail.access_level() IN ('security', 'admin')
UNION ALL
SELECT
	id, author::text, recipient, subject,
	to_char(sent AT TIME ZONE 'UTC', 'DD.MM.YYYY HH24:MI'),
	NULL, 'Старая заявка', NULL, true, 0
FROM mail.queue
WHERE status = 'На рассмотрении'
	AND mail.access_level() IN ('security', 'admin')
ORDER BY legacy, id DESC
LIMIT 101 OFFSET :skip;
