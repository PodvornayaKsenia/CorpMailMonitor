BEGIN;

SET search_path = mail, pg_catalog;

SELECT pg_advisory_xact_lock(761420);
SELECT to_regclass('mail.version_two') IS NULL AS needed \gset

\if :needed

ALTER DOMAIN title
	DROP CONSTRAINT title_check;

ALTER DOMAIN title
	ADD CHECK (
		length(VALUE) <= 200
		AND VALUE !~ '[[:cntrl:]]'
	);

ALTER TABLE events
	ADD CHECK (
		request_id IS NOT NULL
		OR trim(subject) <> ''
	);

ALTER TABLE reports
	ADD rule_version integer NOT NULL DEFAULT 1,
	ADD selection integer NOT NULL DEFAULT 0
		CHECK (selection BETWEEN 0 AND 2),
	ADD sorted boolean NOT NULL DEFAULT false;

CREATE OR REPLACE VIEW journal WITH (security_barrier = true) AS
SELECT
	e.id,
	a.sender,
	e.recipient,
	e.subject,
	e.sent,
	e.version,
	e.author,
	lower(split_part(e.recipient, '@', 2)) <> 'example.com' AS external,
	(
		SELECT count(*)
		FROM events p
		WHERE p.author = e.author
			AND lower(split_part(p.recipient, '@', 2)) <> 'example.com'
			AND p.sent >= e.sent - interval '10 minutes'
			AND (p.sent, p.id) < (e.sent, e.id)
	) AS frequency
FROM events e
JOIN accounts a ON a.login = e.author
WHERE e.author = mail.actor()
	OR mail.access_level() IN ('security', 'admin');

CREATE OR REPLACE VIEW scores WITH (security_barrier = true) AS
SELECT
	j.*,
	(
		CASE
			WHEN external THEN 40 + 10 * least(frequency, 5)::integer
			ELSE 0
		END
		+ CASE
			WHEN external AND keyword THEN 30
			ELSE 0
		END
		+ CASE
			WHEN trim(subject) = '' THEN 20
			ELSE 0
		END
	) AS risk,
	keyword
FROM journal j
CROSS JOIN LATERAL (
	SELECT lower(translate(subject, 'ПАРОЛЬГИНТКЕ', 'парольгинтке'))
		~ '(^|[^а-яА-ЯёЁa-zA-Z0-9_])(пароль|логин|токен)($|[^а-яА-ЯёЁa-zA-Z0-9_])' AS keyword
) k;

DROP FUNCTION save_report(date, date);

CREATE FUNCTION save_report(
	first_day date,
	last_day date,
	mode integer,
	by_risk boolean
)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
DECLARE
	result bigint;
BEGIN
	PERFORM mail.require_access('security', 'admin');
	IF first_day IS NULL
		OR last_day IS NULL
		OR first_day > last_day
		OR first_day < '2000-01-01'
		OR last_day > '2100-12-31'
	THEN
		RAISE EXCEPTION 'Проверьте период'
			USING ERRCODE = '22007';
	END IF;

	INSERT INTO reports (
		author,
		start_day,
		end_day,
		rule_version,
		selection,
		sorted
	)
	VALUES (mail.actor(), first_day, last_day, 2, mode, by_risk)
	RETURNING id INTO result;

	INSERT INTO report_rows
	SELECT
		result,
		id,
		sender,
		recipient,
		subject,
		sent,
		risk
	FROM scores
	WHERE external
		AND (
			mode = 0
			OR (mode = 1 AND risk BETWEEN 40 AND 79)
			OR (mode = 2 AND risk >= 80)
		)
		AND sent >= first_day::timestamp AT TIME ZONE 'UTC'
		AND sent < (last_day + 1)::timestamp AT TIME ZONE 'UTC';

	INSERT INTO audit (actor, action, object_id)
	VALUES (mail.actor(), 'Сохранён отчёт', result);

	RETURN result;
END;
$$;

GRANT EXECUTE ON FUNCTION save_report(date, date, integer, boolean)
TO mail_client;

CREATE TABLE version_two (
	id integer PRIMARY KEY
);

\endif

COMMIT;