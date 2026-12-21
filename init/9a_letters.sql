BEGIN;
SET search_path = mail, pg_catalog;
SELECT pg_advisory_xact_lock(761420);
CREATE OR REPLACE VIEW settings_view WITH (security_barrier = true) AS
SELECT revision, settings FROM mail_settings WHERE access_level() IN ('security','admin');

-- Сохраняем набор правил, по которому проверялось письмо.
CREATE OR REPLACE FUNCTION checked_letter(letter jsonb, owner_email text, manual boolean)
RETURNS jsonb LANGUAGE plpgsql
SET search_path = pg_catalog, mail, pg_temp
AS $$
DECLARE
	rules mail_settings%ROWTYPE;
	points integer := (letter ->> 'risk')::integer;
	incoming boolean := letter ->> 'direction' = 'in';
	state text;
BEGIN
	SELECT * INTO rules FROM mail_settings WHERE id = 1 FOR SHARE;
	IF (letter ->> 'revision')::integer IS DISTINCT FROM rules.revision THEN
		RAISE EXCEPTION 'Обновите правила' USING ERRCODE = 'P0002';
	END IF;
	IF points IS NULL OR points NOT BETWEEN 0 AND 1000 OR incoming IS NULL
		OR letter ->> 'direction' NOT IN ('in','out')
		OR nullif(letter ->> 'id','') IS NULL
		OR (CASE WHEN incoming THEN letter ->> 'recipient' ELSE letter ->> 'sender' END)
			IS DISTINCT FROM owner_email
		OR (letter ->> 'sender')::mail.address IS NULL
	THEN
		RAISE EXCEPTION 'Неверное письмо' USING ERRCODE = '22023';
	END IF;
	state := CASE
		WHEN NOT incoming AND points >= 40 THEN 'На проверке'
		WHEN NOT incoming THEN 'Отправка разрешена'
		WHEN points >= 80 THEN 'Карантин'
		WHEN (rules.settings -> 'blocked') ? (letter ->> 'sender') THEN 'Спам'
		WHEN points >= 40 THEN 'Входящие с предупреждением'
		ELSE 'Входящие'
	END;
	RETURN letter || jsonb_build_object('status',state,'manual',manual,
		'policy', encode(public.digest(rules.settings::text,'sha256'),'hex'));
END;
$$;

CREATE OR REPLACE FUNCTION save_manual(person name, data jsonb, k bigint, v integer)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
DECLARE
	email text;
	letter jsonb;
	previous_body text;
BEGIN
	PERFORM require_access('security','admin');
	SELECT sender INTO STRICT email FROM accounts WHERE login = person;
	letter := checked_letter(data,email,true);
	IF k = 0 THEN
		INSERT INTO events(author,recipient,subject,sent,message,status)
		VALUES(person,letter->>'recipient',letter->>'subject',(letter->>'sent')::timestamptz,letter,letter->>'status')
		RETURNING id INTO k;
		INSERT INTO audit(actor,action,object_id) VALUES(actor(),'Добавлено событие вручную',k);
	ELSE
		SELECT message->>'body' INTO previous_body FROM events WHERE id = k AND version = v
			AND author = person AND (message IS NULL OR message->>'manual' = 'true') FOR UPDATE;
		IF NOT FOUND THEN
			RAISE EXCEPTION 'Запись изменилась' USING ERRCODE = 'P0002';
		END IF;
		UPDATE events SET recipient = letter->>'recipient', subject = letter->>'subject',
			sent = (letter->>'sent')::timestamptz, message = letter, status = letter->>'status',
			reviewer = NULL, decided = NULL, version = version + 1 WHERE id = k;
		IF coalesce(previous_body,'') <> letter->>'body' THEN
			INSERT INTO history(event_id,actor,logged,field,old_value,new_value)
			VALUES(k,actor(),clock_timestamp(),'Текст письма',previous_body,letter->>'body');
		END IF;
		INSERT INTO audit(actor,action,object_id) VALUES(actor(),'Событие изменено и проверено повторно',k);
	END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION add_event(name,text,text,timestamptz),
	edit_event(bigint,integer,text,text,timestamptz) FROM mail_client;
GRANT EXECUTE ON FUNCTION save_manual(name,jsonb,bigint,integer) TO mail_client;
CREATE OR REPLACE FUNCTION import_mail(person name, previous integer, letters jsonb)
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

		letter := checked_letter(letter,address_owner,false);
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

CREATE OR REPLACE FUNCTION protect_letter()
RETURNS trigger LANGUAGE plpgsql
AS $$
BEGIN
	IF OLD.message IS NOT NULL AND OLD.message->> 'manual' IS DISTINCT FROM 'true' AND
		(OLD.recipient, OLD.subject, OLD.sent) IS DISTINCT FROM
		(NEW.recipient, NEW.subject, NEW.sent)
	THEN
		RAISE EXCEPTION 'Импортированное письмо' USING ERRCODE = '42501';
	END IF;
	RETURN NEW;
END;
$$;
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
		AND (message IS NULL OR message->>'manual' = 'true');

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
		OR e.status IN ('Входящие', 'Спам', 'Входящие с предупреждением')
	));

CREATE OR REPLACE FUNCTION review_mail(event_key bigint, approve boolean, expected integer)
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
	WHERE id = event_key AND version = expected AND status IN ('Карантин', 'На проверке')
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

REVOKE EXECUTE ON FUNCTION review_mail(bigint,boolean) FROM mail_client;
GRANT EXECUTE ON FUNCTION review_mail(bigint,boolean,integer) TO mail_client;
COMMIT;
