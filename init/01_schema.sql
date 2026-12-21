BEGIN;

REVOKE ALL ON DATABASE corp FROM PUBLIC;
REVOKE CREATE ON SCHEMA public FROM PUBLIC;

\getenv client_pass CLIENT_PASSWORD
CREATE ROLE mail_client LOGIN PASSWORD :'client_pass';
ALTER ROLE mail_client SET statement_timeout = '10s';
CREATE EXTENSION pgcrypto WITH SCHEMA public;

GRANT CONNECT ON DATABASE corp TO mail_client;

CREATE SCHEMA mail;
REVOKE ALL ON SCHEMA mail FROM PUBLIC;
GRANT USAGE ON SCHEMA mail TO mail_client;

SET search_path = mail, pg_catalog;

ALTER DEFAULT PRIVILEGES REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;

CREATE DOMAIN address AS text
	CHECK (
		length(VALUE) BETWEEN 3 AND 254
		AND length(split_part(VALUE, '@', 1)) <= 64
		AND VALUE !~ '[[:space:][:cntrl:]]'
		AND VALUE ~ '^[A-Za-z0-9_%+-]+([.][A-Za-z0-9_%+-]+)*@[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?([.][A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)+$'
	);

CREATE DOMAIN title AS text
	CHECK (
		length(trim(VALUE)) BETWEEN 1 AND 200
		AND length(VALUE) <= 200
		AND VALUE !~ '[[:cntrl:]]'
	);

CREATE DOMAIN moment AS timestamptz
	CHECK (
		VALUE BETWEEN '2000-01-01 UTC' AND '2100-12-31 23:59:59 UTC'
	);

CREATE TABLE accounts (
	login name PRIMARY KEY,
	sender address NOT NULL UNIQUE,
	CHECK (lower(split_part(sender, '@', 2)) = 'example.com')
);

CREATE TABLE passwords (
	login name PRIMARY KEY REFERENCES accounts,
	kind text NOT NULL CHECK (kind IN ('employee', 'security', 'admin')),
	salt bytea NOT NULL CHECK (length(salt) = 16),
	secret bytea NOT NULL CHECK (length(secret) = 32),
	active boolean NOT NULL DEFAULT true,
	temporary boolean NOT NULL DEFAULT true
);

CREATE UNIQUE INDEX one_admin ON passwords (kind) WHERE kind = 'admin';

CREATE TABLE sessions (
	pid integer PRIMARY KEY,
	started timestamptz NOT NULL,
	login name NOT NULL,
	challenge bytea,
	expires timestamptz NOT NULL
);

CREATE FUNCTION actor()
RETURNS name
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
	SELECT p.login
	FROM sessions s JOIN passwords p USING (login)
	WHERE s.pid = pg_backend_pid()
		AND s.started = (SELECT backend_start FROM pg_stat_activity WHERE pid = pg_backend_pid())
		AND s.expires > statement_timestamp()
		AND s.challenge IS NULL
		AND p.active AND NOT p.temporary
$$;

CREATE FUNCTION access_level()
RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
	SELECT kind FROM passwords WHERE login = actor()
$$;

CREATE FUNCTION require_access(VARIADIC allowed text[])
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
BEGIN
	IF NOT coalesce(access_level() = ANY(allowed), false) THEN
		RAISE EXCEPTION 'Нет доступа' USING ERRCODE = '42501';
	END IF;
END;
$$;

GRANT EXECUTE ON FUNCTION actor(), access_level() TO mail_client;

CREATE TABLE requests (
	id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
	author name NOT NULL REFERENCES accounts,
	recipient address NOT NULL,
	subject title NOT NULL,
	sent moment NOT NULL,
	status text NOT NULL DEFAULT 'На рассмотрении',
	reviewer name REFERENCES accounts,
	decided timestamptz,
	CHECK (status IN ('На рассмотрении', 'Одобрена', 'Отклонена')),
	CHECK (
		(status = 'На рассмотрении') = (reviewer IS NULL)
		AND (reviewer IS NULL) = (decided IS NULL)
	)
);

CREATE TABLE events (
	id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
	request_id bigint UNIQUE REFERENCES requests,
	author name NOT NULL REFERENCES accounts,
	recipient address NOT NULL,
	subject title NOT NULL,
	sent moment NOT NULL,
	version integer NOT NULL DEFAULT 1
);

CREATE INDEX events_sender_time ON events (author, sent, id);

CREATE TABLE audit (
	id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
	actor name NOT NULL REFERENCES accounts,
	action text NOT NULL,
	object_id bigint NOT NULL,
	logged timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE VIEW journal WITH (security_barrier = true) AS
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
			AND p.sent >= e.sent - interval '10 minutes'
			AND (p.sent, p.id) <= (e.sent, e.id)
	) AS frequency
FROM events e
JOIN accounts a ON a.login = e.author
WHERE e.author = mail.actor()
	OR mail.access_level() IN ('security', 'admin');

CREATE VIEW scores WITH (security_barrier = true) AS
SELECT
	*,
	(
		CASE
			WHEN external THEN 60
			ELSE 0
		END
		+
		CASE
			WHEN frequency >= 3 THEN 45
			ELSE 0
		END
	) AS risk
FROM journal;

CREATE VIEW queue WITH (security_barrier = true) AS
SELECT
	id,
	author,
	recipient,
	subject,
	sent,
	status,
	reviewer,
	decided
FROM requests
WHERE author = mail.actor()
	OR mail.access_level() IN ('security', 'admin');

GRANT SELECT ON scores, queue TO mail_client;

CREATE FUNCTION submit(r text, s text, t timestamptz)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
DECLARE
	result bigint;
BEGIN
	PERFORM mail.require_access('employee');
	INSERT INTO requests (author, recipient, subject, sent)
	VALUES (mail.actor(), r, s, t)
	RETURNING id INTO result;

	RETURN result;
END;
$$;

CREATE FUNCTION decide(k bigint, approve boolean)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
DECLARE
	item requests%ROWTYPE;
BEGIN
	PERFORM mail.require_access('security', 'admin');
	IF approve IS NULL THEN
		RAISE EXCEPTION 'Требуется решение'
			USING ERRCODE = '22004';
	END IF;

	UPDATE requests
	SET
		status = CASE
			WHEN approve THEN 'Одобрена'
			ELSE 'Отклонена'
		END,
		reviewer = mail.actor(),
		decided = clock_timestamp()
	WHERE id = k
		AND status = 'На рассмотрении'
	RETURNING * INTO item;

	IF NOT FOUND THEN
		RAISE EXCEPTION 'Заявка отсутствует или уже рассмотрена'
			USING ERRCODE = 'P0002';
	END IF;

	IF approve THEN
		INSERT INTO events (request_id, author, recipient, subject, sent)
		VALUES (k, item.author, item.recipient, item.subject, item.sent);
	END IF;

	INSERT INTO audit (actor, action, object_id)
	VALUES (mail.actor(), item.status || ' заявка', k);
END;
$$;

CREATE FUNCTION add_event(
	owner_login name,
	r text,
	s text,
	t timestamptz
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
	INSERT INTO events (author, recipient, subject, sent)
	VALUES (owner_login, r, s, t)
	RETURNING id INTO result;

	INSERT INTO audit (actor, action, object_id)
	VALUES (mail.actor(), 'Добавлено событие', result);

	RETURN result;
END;
$$;

CREATE FUNCTION edit_event(
	k bigint,
	v integer,
	r text,
	s text,
	t timestamptz
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
BEGIN
	PERFORM mail.require_access('security', 'admin');
	UPDATE events
	SET
		recipient = r,
		subject = s,
		sent = t,
		version = version + 1
	WHERE id = k
		AND version = v;

	IF NOT FOUND THEN
		RAISE EXCEPTION 'Запись изменилась'
			USING ERRCODE = 'P0002';
	END IF;

	INSERT INTO audit (actor, action, object_id)
	VALUES (mail.actor(), 'Изменено событие', k);
END;
$$;

CREATE FUNCTION remove_event(k bigint, v integer)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
BEGIN
	PERFORM mail.require_access('security', 'admin');
	DELETE FROM events
	WHERE id = k
		AND version = v;

	IF NOT FOUND THEN
		RAISE EXCEPTION 'Запись изменилась'
			USING ERRCODE = 'P0002';
	END IF;

	INSERT INTO audit (actor, action, object_id)
	VALUES (mail.actor(), 'Удалено событие', k);
END;
$$;

GRANT EXECUTE ON FUNCTION submit(text, text, timestamptz)
TO mail_client;

GRANT EXECUTE ON FUNCTION
	decide(bigint, boolean),
	add_event(name, text, text, timestamptz),
	edit_event(bigint, integer, text, text, timestamptz),
	remove_event(bigint, integer)
TO mail_client;

CREATE TABLE reports (
	id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
	author name NOT NULL REFERENCES accounts,
	start_day date NOT NULL,
	end_day date NOT NULL,
	created timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE report_rows (
	report_id bigint REFERENCES reports,
	event_id bigint,
	sender text NOT NULL,
	recipient text NOT NULL,
	subject text NOT NULL,
	sent timestamptz NOT NULL,
	risk integer NOT NULL,
	PRIMARY KEY (report_id, event_id)
);

CREATE FUNCTION save_report(first_day date, last_day date)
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

	INSERT INTO reports (author, start_day, end_day)
	VALUES (mail.actor(), first_day, last_day)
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
		AND sent >= first_day::timestamp AT TIME ZONE 'UTC'
		AND sent < (last_day + 1)::timestamp AT TIME ZONE 'UTC';

	INSERT INTO audit (actor, action, object_id)
	VALUES (mail.actor(), 'Сохранён отчёт', result);

	RETURN result;
END;
$$;



GRANT EXECUTE ON FUNCTION save_report(date, date)
TO mail_client;

COMMIT;