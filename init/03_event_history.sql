BEGIN;

CREATE TABLE IF NOT EXISTS mail.history (
	id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
	event_id bigint NOT NULL,
	actor name NOT NULL,
	logged timestamptz NOT NULL,
	field text NOT NULL,
	old_value text NOT NULL,
	new_value text NOT NULL
);

CREATE INDEX IF NOT EXISTS history_event ON mail.history (event_id, id);


CREATE OR REPLACE FUNCTION mail.record_changes()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog, mail, pg_temp
AS $$
DECLARE
	changed timestamptz := clock_timestamp();
BEGIN
	IF OLD.recipient <> NEW.recipient THEN
		INSERT INTO history (event_id, actor, logged, field, old_value, new_value)
		VALUES (NEW.id, mail.actor(), changed, 'Получатель', OLD.recipient, NEW.recipient);
	END IF;

	IF OLD.subject <> NEW.subject THEN
		INSERT INTO history (event_id, actor, logged, field, old_value, new_value)
		VALUES (NEW.id, mail.actor(), changed, 'Тема', OLD.subject, NEW.subject);
	END IF;

	IF OLD.sent <> NEW.sent THEN
		INSERT INTO history (event_id, actor, logged, field, old_value, new_value)
		VALUES (
			NEW.id, mail.actor(), changed, 'Время (UTC)',
			to_char(OLD.sent AT TIME ZONE 'UTC', 'DD.MM.YYYY HH24:MI:SS.US'),
			to_char(NEW.sent AT TIME ZONE 'UTC', 'DD.MM.YYYY HH24:MI:SS.US')
		);
	END IF;

	RETURN NEW;
END;
$$;

CREATE OR REPLACE TRIGGER event_changes
AFTER UPDATE ON mail.events
FOR EACH ROW EXECUTE FUNCTION mail.record_changes();

COMMIT;
