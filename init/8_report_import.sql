BEGIN;
SET search_path = mail, pg_catalog;

SELECT pg_advisory_xact_lock(761420);

ALTER TABLE reports ADD COLUMN IF NOT EXISTS imported_summary jsonb;

CREATE OR REPLACE VIEW visible_reports WITH (security_barrier = true) AS
SELECT * FROM reports WHERE access_level() IN ('security', 'admin');

CREATE OR REPLACE FUNCTION import_report(data jsonb)
RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
DECLARE
	first_day date;
	last_day date;
	mode integer;
	field text;
	amount numeric;
	result bigint;
BEGIN
	PERFORM require_access('security', 'admin');

	IF data IS NULL OR jsonb_typeof(data) <> 'object'
		OR NOT (data ?& ARRAY['from', 'to', 'selection', 'total', 'low', 'review', 'high'])
		OR jsonb_typeof(data -> 'from') <> 'string'
		OR jsonb_typeof(data -> 'to') <> 'string'
		OR jsonb_typeof(data -> 'selection') <> 'string'
		OR data ->> 'from' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
		OR data ->> 'to' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
	THEN
		RAISE EXCEPTION 'Invalid report' USING ERRCODE = 'P0007';
	END IF;

	BEGIN
		first_day := (data ->> 'from')::date;
		last_day := (data ->> 'to')::date;
	EXCEPTION WHEN datetime_field_overflow OR invalid_datetime_format THEN
		RAISE EXCEPTION 'Invalid report dates' USING ERRCODE = 'P0007';
	END;

	mode := CASE data ->> 'selection'
		WHEN 'Все внешние' THEN 0
		WHEN 'Требуют проверки' THEN 1
		WHEN 'Высокий риск' THEN 2
	END;

	IF first_day < '2000-01-01' OR last_day > '2100-12-31'
		OR first_day > last_day OR mode IS NULL
	THEN
		RAISE EXCEPTION 'Invalid report period or selection' USING ERRCODE = 'P0007';
	END IF;

	FOREACH field IN ARRAY ARRAY['total', 'low', 'review', 'high']
	LOOP
		IF jsonb_typeof(data -> field) <> 'number' THEN
			RAISE EXCEPTION 'Invalid report count' USING ERRCODE = 'P0007';
		END IF;
		amount := (data ->> field)::numeric;
		IF amount < 0 OR amount > 2147483647 OR amount <> trunc(amount) THEN
			RAISE EXCEPTION 'Invalid report count' USING ERRCODE = 'P0007';
		END IF;
	END LOOP;

	IF (data ->> 'total')::numeric <> (data ->> 'low')::numeric
		+ (data ->> 'review')::numeric + (data ->> 'high')::numeric
		OR (mode = 1 AND (data ->> 'total')::numeric <> (data ->> 'review')::numeric)
		OR (mode = 2 AND (data ->> 'total')::numeric <> (data ->> 'high')::numeric)
	THEN
		RAISE EXCEPTION 'Inconsistent report counts' USING ERRCODE = 'P0007';
	END IF;

	-- Внешняя сводка не содержит строк писем и версии правил.
	INSERT INTO reports (author, start_day, end_day, selection, rule_version, imported_summary)
	VALUES (actor(), first_day, last_day, mode, 0, jsonb_build_object(
		'total', (data ->> 'total')::integer,
		'low', (data ->> 'low')::integer,
		'review', (data ->> 'review')::integer,
		'high', (data ->> 'high')::integer
	))
	RETURNING id INTO result;

	INSERT INTO audit (actor, action, object_id)
	VALUES (actor(), 'Импортирован отчёт JSON', result);
	RETURN result;
END;
$$;

REVOKE ALL ON FUNCTION import_report(jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION import_report(jsonb) TO mail_client;

COMMIT;
