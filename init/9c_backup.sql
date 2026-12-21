BEGIN;
CREATE OR REPLACE FUNCTION mail.export_copy()
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
	WITH snapshot AS (
		SELECT jsonb_build_object(
			'format', 5,
				'mail_settings', (SELECT to_jsonb(m) FROM mail_settings m WHERE id = 1),
			'history', (
				SELECT coalesce(jsonb_agg(h ORDER BY id), '[]')
				FROM history h
			),
			'accounts', (
				SELECT coalesce(jsonb_agg(a ORDER BY login), '[]')
				FROM accounts a
			),
			'requests', (
				SELECT coalesce(jsonb_agg(r ORDER BY id), '[]')
				FROM requests r
			),
			'events', (
				SELECT coalesce(jsonb_agg(e ORDER BY id), '[]')
				FROM events e
			),
			'reports', (
				SELECT coalesce(jsonb_agg(r ORDER BY id), '[]')
				FROM reports r
			),
			'report_rows', (
				SELECT coalesce(jsonb_agg(s ORDER BY report_id, event_id), '[]')
				FROM report_rows s
			),
			'audit', (
				SELECT coalesce(jsonb_agg(a ORDER BY id), '[]')
				FROM audit a
			)
		) AS data
	)
	SELECT jsonb_build_object(
		'data', data,
		'signature', encode(
			public.hmac(convert_to(data::text, 'UTF8'), secret, 'sha256'),
			'hex'
		)
	)::text
	FROM snapshot
	CROSS JOIN backup_key
	WHERE access_level() = 'admin'
$$;

CREATE OR REPLACE FUNCTION mail.check_copy(copy_data jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
DECLARE
	data jsonb := copy_data -> 'data';
	signature text;
BEGIN
	PERFORM mail.require_access('admin');
	SELECT encode(
		public.hmac(convert_to(data::text, 'UTF8'), secret, 'sha256'),
		'hex'
	)
	INTO signature
	FROM backup_key;

	IF signature IS NULL
		OR signature IS DISTINCT FROM copy_data ->> 'signature'
		OR coalesce(data ->> 'format', '') NOT IN ('3', '4', '5')
	THEN
		RAISE EXCEPTION 'Invalid backup'
			USING ERRCODE = 'P0003';
	END IF;

	RETURN data;
END;
$$;

CREATE OR REPLACE FUNCTION mail.lock_copy()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
BEGIN
	PERFORM mail.require_access('admin');
	LOCK TABLE
		mail_settings,
		accounts,
		requests,
		events,
		reports,
		report_rows,
		history,
		audit
	IN EXCLUSIVE MODE;
END;
$$;

CREATE OR REPLACE FUNCTION mail.restore_copy(copy_data jsonb)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
DECLARE
	data jsonb := check_copy(copy_data);
BEGIN
	PERFORM mail.require_access('admin');
	PERFORM lock_copy();

	IF EXISTS (
		SELECT 1
		FROM jsonb_populate_recordset(NULL::accounts, data -> 'accounts') a
		JOIN accounts b USING (login)
		WHERE a.sender <> b.sender
	) THEN
		RAISE EXCEPTION 'Адрес сотрудника отличается' USING ERRCODE = 'P0006';
	END IF;

	IF data->>'format' = '5' THEN
		IF jsonb_typeof(data->'mail_settings'->'settings') IS DISTINCT FROM 'object' THEN
			RAISE EXCEPTION 'Некорректные настройки' USING ERRCODE = 'P0003';
		END IF;
		UPDATE mail_settings SET settings = data->'mail_settings'->'settings',
			revision = greatest(revision, (data->'mail_settings'->>'revision')::integer) + 1
		WHERE id = 1;
	END IF;

	DELETE FROM history;
	DELETE FROM report_rows;
	DELETE FROM reports;
	DELETE FROM events;
	DELETE FROM requests;
	DELETE FROM audit;
	

	INSERT INTO accounts
	SELECT *
	FROM jsonb_populate_recordset(NULL::accounts, data -> 'accounts')
	ON CONFLICT (login) DO NOTHING;

	INSERT INTO history OVERRIDING SYSTEM VALUE
	SELECT *
	FROM jsonb_populate_recordset(NULL::history, coalesce(data -> 'history', '[]'));

	PERFORM setval(
		'history_id_seq',
		greatest(
			(SELECT last_value FROM history_id_seq),
			(SELECT max(id) FROM history)
		)
	);

	INSERT INTO requests OVERRIDING SYSTEM VALUE
	SELECT *
	FROM jsonb_populate_recordset(NULL::requests, data -> 'requests');

	INSERT INTO events OVERRIDING SYSTEM VALUE
	SELECT *
	FROM jsonb_populate_recordset(NULL::events, data -> 'events');

	INSERT INTO reports OVERRIDING SYSTEM VALUE
	SELECT *
	FROM jsonb_populate_recordset(NULL::reports, data -> 'reports');

	INSERT INTO report_rows
	SELECT *
	FROM jsonb_populate_recordset(NULL::report_rows, data -> 'report_rows');

	INSERT INTO audit OVERRIDING SYSTEM VALUE
	SELECT *
	FROM jsonb_populate_recordset(NULL::audit, data -> 'audit');

	-- Не используем заново номера удалённых записей.
	PERFORM setval(
		'requests_id_seq',
		greatest(
			(SELECT last_value FROM requests_id_seq),
			(SELECT max(id) FROM requests)
		)
	);

	PERFORM setval(
		'events_id_seq',
		greatest(
			(SELECT last_value FROM events_id_seq),
			(SELECT max(id) FROM events),
			(SELECT max(event_id) FROM report_rows),
			(SELECT max(event_id) FROM history)
		)
	);

	PERFORM setval(
		'reports_id_seq',
		greatest(
			(SELECT last_value FROM reports_id_seq),
			(SELECT max(id) FROM reports)
		)
	);

	PERFORM setval(
		'audit_id_seq',
		greatest(
			(SELECT last_value FROM audit_id_seq),
			(SELECT max(id) FROM audit)
		)
	);

	INSERT INTO audit (actor, action, object_id)
	VALUES (mail.actor(), 'Восстановлена резервная копия', 0);
END;
$$;

REVOKE ALL ON FUNCTION
	mail.export_copy(),
	mail.check_copy(jsonb),
	mail.lock_copy(),
	mail.restore_copy(jsonb)
FROM PUBLIC;

GRANT EXECUTE ON FUNCTION
	mail.export_copy(),
	mail.check_copy(jsonb),
	mail.lock_copy(),
	mail.restore_copy(jsonb)
TO mail_client;

COMMIT;
