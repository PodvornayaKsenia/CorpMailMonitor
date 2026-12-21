BEGIN;
SET search_path = mail, pg_catalog;
SELECT pg_advisory_xact_lock(761420);
SELECT to_regclass('mail.installation') IS NULL AS needed \gset
\if :needed
CREATE TABLE installation (
	id integer PRIMARY KEY CHECK (id = 1),
	proof bytea NOT NULL,
	expires timestamptz NOT NULL
);

ALTER TABLE passwords ADD failures integer NOT NULL DEFAULT 0,
	ADD retry_at timestamptz;

ALTER FUNCTION create_user(text,text,text,bytea,bytea) RENAME TO register_account;
REVOKE EXECUTE ON FUNCTION register_account(text,text,text,bytea,bytea) FROM mail_client, PUBLIC;

CREATE FUNCTION create_user(n text, email text, job text, salt_value bytea, key_value bytea, token text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
BEGIN
	IF job = 'admin' THEN
		DELETE FROM installation WHERE id = 1 AND expires > clock_timestamp()
			AND proof = public.digest(token, 'sha256');
		IF NOT FOUND THEN
			RAISE EXCEPTION 'Настройка недоступна' USING ERRCODE = 'P0008';
		END IF;
	ELSE
		PERFORM require_access('admin');
	END IF;
	PERFORM register_account(n,email,job,salt_value,key_value);
END;
$$;

ALTER FUNCTION sign_in(bytea) RENAME TO verify_answer;
REVOKE EXECUTE ON FUNCTION verify_answer(bytea) FROM mail_client, PUBLIC;

CREATE FUNCTION sign_in(answer bytea)
RETURNS TABLE (username name, job text, must_change boolean, wait_seconds integer)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, mail, pg_temp
AS $$
DECLARE
	person name;
	errors integer;
	retry timestamptz;
	delay integer;
BEGIN
	SELECT login INTO person FROM sessions WHERE pid = pg_backend_pid()
		AND challenge IS NOT NULL AND expires > clock_timestamp()
		AND started = (SELECT backend_start FROM pg_stat_activity WHERE pid = pg_backend_pid());
	IF NOT FOUND THEN RETURN; END IF;

	SELECT failures, retry_at INTO errors, retry FROM passwords
	WHERE login = person AND active FOR UPDATE;
	IF NOT FOUND THEN
		DELETE FROM sessions WHERE pid = pg_backend_pid();
		RETURN;
	END IF;
	IF retry > clock_timestamp() THEN
		DELETE FROM sessions WHERE pid = pg_backend_pid();
		wait_seconds := greatest(1, ceil(extract(epoch FROM retry - clock_timestamp()))::integer);
		RETURN NEXT;
		RETURN;
	END IF;

	SELECT v.username, v.job, v.must_change INTO username, job, must_change
	FROM verify_answer(answer) v;
	IF FOUND THEN
		UPDATE passwords SET failures = 0, retry_at = NULL WHERE login = person;
		wait_seconds := 0;
		RETURN NEXT;
		RETURN;
	END IF;

	errors := least(errors + 1, 8);
	delay := CASE errors WHEN 5 THEN 30 WHEN 6 THEN 60 WHEN 7 THEN 300 WHEN 8 THEN 900 ELSE 0 END;
	UPDATE passwords SET failures = errors,
		retry_at = CASE WHEN delay > 0 THEN clock_timestamp() + make_interval(secs => delay) END
	WHERE login = person;
	IF delay > 0 THEN
		wait_seconds := delay;
		RETURN NEXT;
	END IF;
END;
$$;

GRANT EXECUTE ON FUNCTION create_user(text,text,text,bytea,bytea,text), sign_in(bytea) TO mail_client;
\endif
COMMIT;
