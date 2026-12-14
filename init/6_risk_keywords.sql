BEGIN;

SET search_path = mail, pg_catalog;

SELECT pg_advisory_xact_lock(761420);
SELECT to_regprocedure('mail.has_risk_keyword(text)') IS NULL AS needed \gset

\if :needed

CREATE FUNCTION mail.has_risk_keyword(subject text)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
STRICT
SET search_path = pg_catalog
AS $$
	SELECT translate(
		subject,
		'АБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯ',
		'абвгдеёжзийклмнопрстуфхцчшщъыьэюя'
	) ~ (
		'(^|[^[:alnum:]_а-яА-ЯёЁ])'
		|| '(парол(ь|я|ю|ем|е|и|ей|ям|ями|ях)|(логин|токен)(а|у|ом|е|ы|ов|ам|ами|ах)?)'
		|| '($|[^[:alnum:]_а-яА-ЯёЁ])'
	)
$$;

GRANT EXECUTE ON FUNCTION mail.has_risk_keyword(text) TO mail_client;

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
	SELECT mail.has_risk_keyword(j.subject) AS keyword
) k;

-- Ранее сохранённые отчёты остаются снимками правил, действовавших при создании.
CREATE OR REPLACE FUNCTION save_report(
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
	VALUES (mail.actor(), first_day, last_day, 3, mode, by_risk)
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

\endif

COMMIT;
