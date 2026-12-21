BEGIN;
SET search_path = mail, pg_catalog;
SELECT pg_advisory_xact_lock(761420);
SELECT to_regclass('mail.mail_settings') IS NULL AS needed \gset
\if :needed

-- Для прежних событий поле message остаётся пустым.
ALTER TABLE events
	ADD message jsonb,
	ADD status text,
	ADD reviewer name REFERENCES accounts,
	ADD decided timestamptz;

CREATE UNIQUE INDEX imported_letter ON events (author, (message ->> 'id'))
	WHERE message IS NOT NULL;

CREATE TABLE mail_settings (
	id integer PRIMARY KEY CHECK (id = 1),
	revision integer NOT NULL DEFAULT 1,
	settings jsonb NOT NULL
);

INSERT INTO mail_settings (id, settings)
VALUES (1, '{
	"incoming": [
		"введите пароль по ссылке", "подтвердите пароль", "пришлите код из СМС",
		"оплатите по новым реквизитам", "переведите деньги на новый счёт",
		"срочно оплатите счёт", "пришлите сканы паспортов",
		"отправьте список сотрудников", "пришлите базу клиентов"
	],
	"outgoing": [
		"список паролей", "логины и пароли", "токен доступа", "закрытый ключ",
		"база клиентов", "список сотрудников", "паспортные данные",
		"конфиденциальные данные", "коммерческая тайна",
		"для служебного пользования", "для внутреннего пользования"
	],
	"trusted": ["portal.example.com", "partner.example.org"],
	"blocked": ["ads@example.net"]
}');

CREATE VIEW settings_view WITH (security_barrier = true) AS
SELECT revision, settings FROM mail_settings WHERE access_level() = 'admin';

CREATE FUNCTION save_settings(previous integer, data jsonb)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
BEGIN
	PERFORM require_access('admin');
	UPDATE mail_settings SET settings = data, revision = revision + 1
	WHERE revision = previous;
	IF NOT FOUND THEN
		RAISE EXCEPTION 'Настройки изменились' USING ERRCODE = 'P0002';
	END IF;
	INSERT INTO audit (actor, action, object_id)
	VALUES (actor(), 'Изменены правила проверки писем', 0);
END;
$$;

CREATE FUNCTION import_mail(person name, previous integer, letters jsonb)
RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
DECLARE
	address_owner text;
	letter jsonb;
	added integer := 0;
	event_key bigint;
BEGIN
	PERFORM require_access('admin');
	PERFORM 1 FROM mail_settings WHERE revision = previous FOR SHARE;
	IF NOT FOUND THEN
		RAISE EXCEPTION 'Настройки изменились' USING ERRCODE = 'P0002';
	END IF;

	SELECT sender INTO address_owner
	FROM accounts JOIN passwords USING (login)
	WHERE login = person AND kind = 'employee' AND active;
	IF NOT FOUND THEN
		RAISE EXCEPTION 'Выберите сотрудника' USING ERRCODE = 'P0005';
	END IF;

	FOR letter IN SELECT value FROM jsonb_array_elements(letters)
	LOOP
		IF (CASE WHEN letter ->> 'direction' = 'in'
			THEN letter ->> 'recipient' ELSE letter ->> 'sender' END)
			IS DISTINCT FROM address_owner OR nullif(letter ->> 'id', '') IS NULL
		THEN
			RAISE EXCEPTION 'Проверьте адрес' USING ERRCODE = '22023';
		END IF;

		INSERT INTO events (author, recipient, subject, sent, message, status)
		VALUES (
			person, letter ->> 'recipient', letter ->> 'subject',
			(letter ->> 'sent')::timestamptz, letter, letter ->> 'status'
		)
		ON CONFLICT DO NOTHING
		RETURNING id INTO event_key;

		IF FOUND THEN
			added := added + 1;
			INSERT INTO audit (actor, action, object_id)
			VALUES (actor(), 'Импорт письма для ' || person, event_key);
		END IF;
	END LOOP;
	RETURN added;
END;
$$;

CREATE FUNCTION review_mail(event_key bigint, approve boolean)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
DECLARE
	decision text;
BEGIN
	PERFORM require_access('security', 'admin');
	UPDATE events
	SET status = CASE
			WHEN NOT approve THEN 'Отклонено'
			WHEN status = 'Карантин' THEN 'Входящие'
			ELSE 'Отправка разрешена'
		END,
		reviewer = actor(),
		decided = clock_timestamp(),
		version = version + 1
	WHERE id = event_key AND status IN ('Карантин', 'На проверке')
		AND approve IS NOT NULL
	RETURNING status INTO decision;

	IF NOT FOUND THEN
		RAISE EXCEPTION 'Решение уже принято' USING ERRCODE = 'P0002';
	END IF;
	INSERT INTO audit (actor, action, object_id)
	VALUES (actor(), 'Проверка письма — ' || decision, event_key);
	INSERT INTO history (event_id, actor, logged, field, old_value, new_value)
	SELECT id, reviewer, decided, 'Статус', message ->> 'status', status
	FROM events WHERE id = event_key;
END;
$$;

-- Решение принимается по той версии письма, которую проверили при импорте.
CREATE FUNCTION protect_letter()
RETURNS trigger LANGUAGE plpgsql
AS $$
BEGIN
	IF OLD.message IS NOT NULL AND
		(OLD.recipient, OLD.subject, OLD.sent) IS DISTINCT FROM
		(NEW.recipient, NEW.subject, NEW.sent)
	THEN
		RAISE EXCEPTION 'Импортированное письмо' USING ERRCODE = '42501';
	END IF;
	RETURN NEW;
END;
$$;
CREATE TRIGGER keep_letter BEFORE UPDATE ON events
FOR EACH ROW EXECUTE FUNCTION protect_letter();

CREATE OR REPLACE FUNCTION remove_event(k bigint, v integer)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
BEGIN
	PERFORM mail.require_access('security', 'admin');
	DELETE FROM events
	WHERE id = k
		AND version = v
		AND message IS NULL;

	IF NOT FOUND THEN
		RAISE EXCEPTION 'Запись изменилась'
			USING ERRCODE = 'P0002';
	END IF;

	INSERT INTO audit (actor, action, object_id)
	VALUES (mail.actor(), 'Удалено событие', k);
END;
$$;

CREATE OR REPLACE VIEW journal WITH (security_barrier = true) AS
SELECT
	e.id,
	coalesce(e.message ->> 'sender', a.sender)::mail.address AS sender,
	e.recipient, e.subject, e.sent, e.version, e.author,
	lower(split_part(e.recipient, '@', 2)) <> 'example.com' AS external,
	(
		SELECT count(*) FROM events p
		WHERE p.author = e.author AND p.message IS NULL
			AND lower(split_part(p.recipient, '@', 2)) <> 'example.com'
			AND p.sent >= e.sent - interval '10 minutes'
			AND (p.sent, p.id) < (e.sent, e.id)
	) AS frequency,
	e.message, e.status, e.reviewer
FROM events e JOIN accounts a ON a.login = e.author
WHERE access_level() IN ('security', 'admin')
	OR (e.author = actor() AND (
		e.message IS NULL OR e.message ->> 'direction' = 'out'
		OR e.status IN ('Входящие', 'Спам')
	));

CREATE OR REPLACE VIEW scores WITH (security_barrier = true) AS
SELECT
	id, sender, recipient, subject, sent, version, author, external, frequency,
	coalesce(
		(message ->> 'risk')::integer,
		CASE WHEN external THEN 40 + 10 * least(frequency, 5)::integer ELSE 0 END
		+ CASE WHEN external AND keyword THEN 30 ELSE 0 END
		+ CASE WHEN trim(subject) = '' THEN 20 ELSE 0 END
	) AS risk,
	keyword, message, status, reviewer
FROM journal
CROSS JOIN LATERAL (SELECT has_risk_keyword(subject) AS keyword) k;

REVOKE EXECUTE ON FUNCTION submit(text, text, timestamptz) FROM mail_client;
GRANT SELECT ON settings_view TO mail_client;
GRANT EXECUTE ON FUNCTION save_settings(integer, jsonb),
	import_mail(name, integer, jsonb), review_mail(bigint, boolean) TO mail_client;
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
	VALUES (mail.actor(), first_day, last_day, 4, mode, by_risk)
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
