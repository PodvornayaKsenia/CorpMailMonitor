WITH filter AS (
	SELECT
		CAST(:subject AS text) AS phrase,
		CAST(:address AS text) AS address,
		CAST(:first AS date) AS first_day,
		CAST(:last AS date) AS last_day,
		CAST(:domain AS int) AS domain,
		CAST(:minimum AS int) AS minimum,
		CAST(:sort AS int) AS sort,
		CAST(:reverse AS boolean) AS rev
)
SELECT
	id,
	scores.sender,
	recipient,
	subject,
	to_char(sent AT TIME ZONE 'UTC', 'DD.MM.YYYY HH24:MI:SS.US'),
	risk,
	coalesce(status, 'Запись журнала') AS state,
	version,
	external,
	frequency,
	keyword,
	message::text,
	reviewer
FROM mail.scores
CROSS JOIN filter f
WHERE strpos(lower(scores.subject), lower(f.phrase)) > 0
	AND CASE CAST(:folder AS text)
		WHEN 'in' THEN status IN ('Входящие','Входящие с предупреждением')
		WHEN 'spam' THEN status = 'Спам'
		WHEN 'out' THEN message IS NULL OR message ->> 'direction' = 'out'
		WHEN 'risk' THEN risk > 0
		ELSE true
	END
	AND risk >= f.minimum
	AND (
		f.address = ''
		OR lower(
			CASE
				WHEN message ->> 'direction' = 'in' OR mail.access_level() IN ('security', 'admin')
					THEN scores.sender
				ELSE scores.recipient
			END
		) = lower(f.address)
	)
	AND (
		domain = 0
		OR (domain = 1 AND external)
		OR (domain = 2 AND NOT external)
	)
	AND sent >= first_day::timestamp AT TIME ZONE 'UTC'
	AND sent < (last_day + 1)::timestamp AT TIME ZONE 'UTC'
ORDER BY
	CASE WHEN sort = 0 AND NOT rev THEN id END ASC,
	CASE WHEN sort = 0 AND rev THEN id END DESC,
	CASE WHEN sort = 1 AND NOT rev THEN sent END ASC,
	CASE WHEN sort = 1 AND rev THEN sent END DESC,
	CASE WHEN sort = 2 AND NOT rev THEN risk END ASC,
	CASE WHEN sort = 2 AND rev THEN risk END DESC,
	id
LIMIT 101
OFFSET :skip;
