BEGIN;
SET search_path = mail, pg_catalog;

CREATE VIEW staff WITH (security_barrier = true) AS
SELECT a.login, a.sender,
	CASE p.kind
		WHEN 'admin' THEN 'Администратор ИБ'
		WHEN 'security' THEN 'Специалист ИБ'
		ELSE 'Сотрудник'
	END AS job,
	CASE
		WHEN p.active IS NOT TRUE THEN 'Отключён'
		WHEN p.temporary THEN 'Первый вход'
		ELSE 'Активен'
	END AS status
FROM accounts a LEFT JOIN passwords p USING (login)
WHERE access_level() IN ('security', 'admin');

CREATE FUNCTION first_run()
RETURNS boolean
LANGUAGE sql SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
	SELECT NOT EXISTS (SELECT 1 FROM passwords WHERE kind = 'admin')
$$;

CREATE FUNCTION create_user(n text, email text, job text, salt_value bytea, key_value bytea)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
BEGIN
	IF job = 'admin' THEN
		LOCK TABLE passwords IN SHARE ROW EXCLUSIVE MODE;
		IF NOT first_run() THEN
			RAISE EXCEPTION 'Администратор уже создан' USING ERRCODE = '42501';
		END IF;
	ELSE
		PERFORM require_access('admin');
	END IF;

	IF n !~ '^[a-z][a-z0-9_]{2,30}$' THEN
		RAISE EXCEPTION 'Неверный логин' USING ERRCODE = '22023';
	END IF;

	INSERT INTO accounts (login, sender) VALUES (n, lower(email));
	INSERT INTO passwords (login, kind, salt, secret, temporary)
	VALUES (n, job, salt_value, key_value, job <> 'admin');

	INSERT INTO audit (actor, action, object_id)
	VALUES (coalesce(actor(), n::name), 'Создан пользователь ' || n, 0);
END;
$$;

CREATE FUNCTION challenge_for(n text)
RETURNS bytea
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
DECLARE
	random_value bytea := public.gen_random_bytes(32);
	user_salt bytea;
BEGIN
	DELETE FROM sessions WHERE pid = pg_backend_pid() OR expires < now();
	SELECT salt INTO user_salt FROM passwords WHERE login::text = n AND active;

	INSERT INTO sessions (pid, started, login, challenge, expires)
	SELECT pid, backend_start, n, random_value, now() + interval '1 minute'
	FROM pg_stat_activity WHERE pid = pg_backend_pid();

	RETURN coalesce(user_salt, public.gen_random_bytes(16)) || random_value;
END;
$$;

CREATE FUNCTION sign_in(answer bytea)
RETURNS TABLE (username name, job text, must_change boolean)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
DECLARE
	attempt sessions%ROWTYPE;
	account passwords%ROWTYPE;
BEGIN
	DELETE FROM sessions WHERE pid = pg_backend_pid()
	RETURNING * INTO attempt;

	SELECT * INTO account FROM passwords WHERE login = attempt.login AND active;
	IF NOT FOUND OR attempt.challenge IS NULL OR attempt.expires <= now()
		OR attempt.started IS DISTINCT FROM (
			SELECT backend_start FROM pg_stat_activity WHERE pid = pg_backend_pid()
		)
		OR answer IS DISTINCT FROM public.hmac(attempt.challenge, account.secret, 'sha256')
	THEN
		RETURN;
	END IF;

	INSERT INTO sessions (pid, started, login, expires)
	VALUES (attempt.pid, attempt.started, account.login, now() + interval '8 hours');
	RETURN QUERY SELECT account.login, account.kind, account.temporary;
END;
$$;

CREATE FUNCTION change_password(new_salt bytea, new_key bytea)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
DECLARE
	person name;
BEGIN
	UPDATE passwords p SET salt = new_salt, secret = new_key, temporary = false
	FROM sessions s
	WHERE s.pid = pg_backend_pid() AND s.login = p.login
		AND s.started = (SELECT backend_start FROM pg_stat_activity WHERE pid = pg_backend_pid())
		AND s.challenge IS NULL AND s.expires > now()
		AND p.active AND p.temporary
	RETURNING p.login INTO person;

	IF NOT FOUND THEN
		RAISE EXCEPTION 'Смена пароля недоступна' USING ERRCODE = '42501';
	END IF;
	DELETE FROM sessions WHERE login = person AND pid <> pg_backend_pid();
	INSERT INTO audit (actor, action, object_id) VALUES (person, 'Сменён стартовый пароль', 0);
END;
$$;

CREATE FUNCTION disable_user(n text)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
BEGIN
	PERFORM require_access('admin');
	UPDATE passwords SET active = false WHERE login::text = n AND kind <> 'admin' AND active;
	IF NOT FOUND THEN
		RAISE EXCEPTION 'Выберите активного сотрудника' USING ERRCODE = 'P0005';
	END IF;
	DELETE FROM sessions WHERE login::text = n;
	INSERT INTO audit (actor, action, object_id) VALUES (actor(), 'Отключён вход ' || n, 0);
END;
$$;

GRANT EXECUTE ON FUNCTION first_run(), create_user(text, text, text, bytea, bytea),
	challenge_for(text), sign_in(bytea), change_password(bytea, bytea), disable_user(text)
TO mail_client;

CREATE VIEW visible_history WITH (security_barrier = true) AS
SELECT * FROM history WHERE access_level() IN ('security', 'admin');

CREATE VIEW visible_audit WITH (security_barrier = true) AS
SELECT * FROM audit WHERE access_level() IN ('security', 'admin');

CREATE VIEW visible_reports WITH (security_barrier = true) AS
SELECT * FROM reports WHERE access_level() IN ('security', 'admin');

CREATE VIEW visible_report_rows WITH (security_barrier = true) AS
SELECT * FROM report_rows WHERE access_level() IN ('security', 'admin');

GRANT SELECT ON staff, visible_history, visible_audit, visible_reports, visible_report_rows TO mail_client;
COMMIT;
