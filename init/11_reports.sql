BEGIN;
SET search_path = mail, pg_catalog;
SELECT pg_advisory_xact_lock(761420);
ALTER TABLE reports ADD COLUMN IF NOT EXISTS direction text, ADD COLUMN IF NOT EXISTS policy text;
ALTER TABLE reports DROP CONSTRAINT IF EXISTS reports_selection_check;
ALTER TABLE reports ADD CONSTRAINT reports_selection_check CHECK (selection BETWEEN 0 AND 6);
ALTER TABLE report_rows ADD COLUMN IF NOT EXISTS state text, ADD COLUMN IF NOT EXISTS policy text;
CREATE OR REPLACE VIEW visible_reports WITH (security_barrier = true) AS
SELECT * FROM reports WHERE access_level() IN ('security', 'admin');
CREATE OR REPLACE VIEW visible_report_rows WITH (security_barrier = true) AS
SELECT * FROM report_rows WHERE access_level() IN ('security', 'admin');

REVOKE EXECUTE ON FUNCTION save_report(date,date,integer,boolean) FROM mail_client;
CREATE OR REPLACE FUNCTION save_report(first_day date, last_day date, mode integer, by_risk boolean, scope text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
DECLARE
	result bigint;
	rules text;
BEGIN
	PERFORM require_access('security','admin');
	IF first_day IS NULL OR last_day IS NULL OR first_day > last_day
		OR first_day < '2000-01-01' OR last_day > '2100-12-31'
		OR scope IS NULL OR scope NOT IN ('Все направления','Входящие','Исходящие')
		OR (scope = 'Входящие' AND mode = 5) OR (scope = 'Исходящие' AND mode IN (3,4))
	THEN
		RAISE EXCEPTION 'Проверьте параметры отчёта' USING ERRCODE = '22023';
	END IF;
	INSERT INTO reports(author,start_day,end_day,selection,sorted,rule_version,direction)
	VALUES(actor(),first_day,last_day,mode,by_risk,7,scope)
	RETURNING id INTO result;

	INSERT INTO report_rows(report_id,event_id,sender,recipient,subject,sent,risk,state,policy)
	SELECT result,id,sender,recipient,subject,sent,risk,status,message->>'policy'
	FROM scores
	WHERE sent >= first_day::timestamp AT TIME ZONE 'UTC'
		AND sent < (last_day + 1)::timestamp AT TIME ZONE 'UTC'
		AND (scope = 'Все направления'
			OR (scope = 'Входящие' AND message->>'direction' = 'in')
			OR (scope = 'Исходящие' AND coalesce(message->>'direction','out') = 'out'))
		AND (mode = 0 OR (mode = 1 AND risk BETWEEN 40 AND 79)
			OR (mode = 2 AND risk >= 80) OR (mode = 3 AND status = 'Спам')
			OR (mode = 4 AND status = 'Карантин') OR (mode = 5 AND status = 'На проверке')
			OR (mode = 6 AND status = 'Отклонено'));

	-- Для сравнения нужна одна известная редакция правил за весь период.
	SELECT CASE WHEN count(*) = 0 THEN
		(SELECT encode(public.digest(settings::text,'sha256'),'hex') FROM mail_settings WHERE id = 1)
		WHEN count(*) = count(message->>'policy') AND count(DISTINCT message->>'policy') = 1
		THEN min(message->>'policy') END INTO rules
	FROM scores WHERE sent >= first_day::timestamp AT TIME ZONE 'UTC'
		AND sent < (last_day + 1)::timestamp AT TIME ZONE 'UTC'
		AND (scope = 'Все направления'
			OR (scope = 'Входящие' AND message->>'direction' = 'in')
			OR (scope = 'Исходящие' AND coalesce(message->>'direction','out') = 'out'));
	UPDATE reports SET policy = rules WHERE id = result;
	INSERT INTO audit(actor,action,object_id) VALUES(actor(),'Сохранён отчёт',result);
	RETURN result;
END;
$$;
GRANT EXECUTE ON FUNCTION save_report(date,date,integer,boolean,text) TO mail_client;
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
	item jsonb;
	row_number integer := 0;
	low_count integer := 0;
	high_count integer := 0;
	points integer;
	status_text text;
	sent_time timestamptz;
	area text := coalesce(data->>'direction','Внешние исходящие');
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
		WHEN 'Все письма' THEN 0
		WHEN 'Средний риск' THEN 1
		WHEN 'Спам' THEN 3
		WHEN 'Карантин' THEN 4
		WHEN 'На проверке' THEN 5
		WHEN 'Отклонённые' THEN 6
		WHEN 'Требуют проверки' THEN 1
		WHEN 'Высокий риск' THEN 2
	END;

	IF first_day < '2000-01-01' OR last_day > '2100-12-31'
		OR first_day > last_day OR mode IS NULL
		OR area NOT IN ('Внешние исходящие','Все направления','Входящие','Исходящие')
		OR (area = 'Внешние исходящие' AND (mode > 2 OR data->>'selection' = 'Все письма'))
		OR (area <> 'Внешние исходящие' AND data->>'selection' = 'Все внешние')
		OR (area = 'Входящие' AND mode = 5)
		OR (area = 'Исходящие' AND mode IN (3,4))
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
		OR (mode = 5 AND (data ->> 'low')::numeric <> 0)
		OR (mode = 1 AND (data ->> 'total')::numeric <> (data ->> 'review')::numeric)
		OR (mode IN (2,4) AND (data ->> 'total')::numeric <> (data ->> 'high')::numeric)
	THEN
		RAISE EXCEPTION 'Inconsistent report counts' USING ERRCODE = 'P0007';
	END IF;

	-- Импортированные отчёты исключаем из сравнения.
	INSERT INTO reports (author, start_day, end_day, selection, rule_version, direction, imported_summary)
	VALUES (actor(), first_day, last_day, mode, 0, area, jsonb_build_object(
		'total', (data ->> 'total')::integer,
		'low', (data ->> 'low')::integer,
		'review', (data ->> 'review')::integer,
		'high', (data ->> 'high')::integer
	))
	RETURNING id INTO result;

	-- Старые файлы содержат только сводку.
	IF data ? 'rows' THEN
		IF jsonb_typeof(data -> 'rows') <> 'array' THEN
			RAISE EXCEPTION 'Неверный список писем' USING ERRCODE = 'P0007';
		END IF;
		amount := jsonb_array_length(data -> 'rows');
		IF amount <> (data ->> 'total')::integer OR amount > 10000 THEN
			RAISE EXCEPTION 'Неверное количество писем' USING ERRCODE = 'P0007';
		END IF;

		-- Номера строк действуют только внутри отчёта. В журнал ничего не добавляем.
		FOR item IN SELECT value FROM jsonb_array_elements(data -> 'rows')
		LOOP
			IF jsonb_typeof(item) <> 'object'
				OR NOT (item ?& ARRAY['sender','recipient','subject','sent','risk','state'])
				OR jsonb_typeof(item -> 'sender') <> 'string'
				OR jsonb_typeof(item -> 'recipient') <> 'string'
				OR jsonb_typeof(item -> 'subject') <> 'string'
				OR jsonb_typeof(item -> 'sent') <> 'string'
				OR jsonb_typeof(item -> 'risk') <> 'number'
				OR jsonb_typeof(item -> 'state') <> 'string'
				OR item ->> 'sent' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T([01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9]Z$'
				OR item ->> 'risk' !~ '^[0-9]{1,4}$'
			THEN
				RAISE EXCEPTION 'Неверная строка отчёта' USING ERRCODE = 'P0007';
			END IF;

			points := (item ->> 'risk')::integer;
			status_text := item ->> 'state';
			sent_time := (item ->> 'sent')::timestamptz;
			IF (sent_time AT TIME ZONE 'UTC')::date NOT BETWEEN first_day AND last_day
				OR points > 1000
				OR status_text NOT IN ('Входящие','Спам','Карантин','Входящие с предупреждением',
					'Отправка разрешена','Отклонено','На проверке','Не зафиксирован')
				OR (mode = 3 AND status_text <> 'Спам')
				OR (mode = 4 AND status_text <> 'Карантин')
				OR (mode = 5 AND status_text <> 'На проверке')
				OR (mode = 6 AND status_text <> 'Отклонено')
			THEN
				RAISE EXCEPTION 'Строка не соответствует отчёту' USING ERRCODE = 'P0007';
			END IF;

			IF points < 40 THEN
				low_count := low_count + 1;
			ELSIF points >= 80 THEN
				high_count := high_count + 1;
			END IF;

			row_number := row_number + 1;
			INSERT INTO report_rows(report_id,event_id,sender,recipient,subject,sent,risk,state)
			VALUES(result, row_number - amount - 1, (item ->> 'sender')::mail.address,
				(item ->> 'recipient')::mail.address, (item ->> 'subject')::mail.title,
				sent_time, points, status_text);
		END LOOP;

		IF low_count <> (data ->> 'low')::integer OR high_count <> (data ->> 'high')::integer THEN
			RAISE EXCEPTION 'Итоги не совпадают со строками' USING ERRCODE = 'P0007';
		END IF;
		UPDATE reports SET imported_summary = imported_summary || '{"detailed":true}'::jsonb
		WHERE id = result;
	END IF;

	INSERT INTO audit (actor, action, object_id)
	VALUES (actor(), 'Импортирован отчёт JSON', result);
	RETURN result;
EXCEPTION WHEN data_exception OR check_violation THEN
	RAISE EXCEPTION 'Неверные данные отчёта' USING ERRCODE = 'P0007';
END;
$$;

REVOKE ALL ON FUNCTION import_report(jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION import_report(jsonb) TO mail_client;

COMMIT;
