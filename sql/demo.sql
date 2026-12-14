-- Учебные данные для двух недель. Запускается владельцем базы.
BEGIN;

SET LOCAL lock_timeout = '3s';
LOCK TABLE mail.requests, mail.events IN SHARE ROW EXCLUSIVE MODE;

DO $$
BEGIN
	IF mail.first_run() THEN
		RAISE EXCEPTION 'Сначала создайте администратора через make run';
	END IF;

	IF EXISTS (SELECT 1 FROM mail.events)
		OR EXISTS (SELECT 1 FROM mail.requests)
	THEN
		RAISE EXCEPTION
			'Демо можно загрузить только в пустой журнал без заявок';
	END IF;
END;
$$;

-- Записываем учебную правку от имени администратора установки.
INSERT INTO mail.sessions (pid, started, login, expires)
SELECT pid, backend_start, login, now() + interval '1 minute'
FROM pg_stat_activity CROSS JOIN mail.passwords
WHERE pid = pg_backend_pid() AND kind = 'admin';

-- Учебные отправители существуют только в адресной книге.
INSERT INTO mail.accounts (login, sender)
VALUES
	('demo_anna', 'demo_anna@example.com'),
	('demo_ivan', 'demo_ivan@example.com');

INSERT INTO mail.requests (author, recipient, subject, sent)
VALUES
	('demo_anna', 'archive@example.com', 'Передача документов в архив', '2026-12-03 09:00+00'),
	('demo_ivan', 'partner@example.org', 'Согласование даты встречи', '2026-12-04 09:00+00');

DO $$
DECLARE
	event_id bigint;
	request_key bigint;
BEGIN
	INSERT INTO mail.requests (author, recipient, subject, sent)
	VALUES ('demo_anna', 'it@example.com', 'Подключение сотрудника', '2026-11-24 09:00+00')
	RETURNING id INTO request_key;
	PERFORM mail.decide(request_key, true);

	INSERT INTO mail.requests (author, recipient, subject, sent)
	VALUES ('demo_ivan', 'support@example.org', 'Доступ к системе', '2026-12-01 09:00+00')
	RETURNING id INTO request_key;
	PERFORM mail.decide(request_key, false);

	INSERT INTO mail.events (author, recipient, subject, sent)
	VALUES (
		'demo_ivan', 'hr@example.com', 'График отпусков', '2026-11-24 08:45:00+00'
	);
	INSERT INTO mail.events (author, recipient, subject, sent)
	VALUES (
		'demo_anna', 'it@example.com', 'Установка рабочего ПО', '2026-11-24 09:20:00+00'
	);
	INSERT INTO mail.events (author, recipient, subject, sent)
	VALUES (
		'demo_anna', 'partner@example.org', 'Согласование договора', '2026-11-24 10:00:00+00'
	);
	INSERT INTO mail.events (author, recipient, subject, sent)
	VALUES (
		'demo_anna', 'client@example.org', 'Уточнение условий поставки', '2026-11-24 10:02:00+00'
	);
	INSERT INTO mail.events (author, recipient, subject, sent)
	VALUES (
		'demo_anna', 'support@example.org', 'Логин для проверки доступа', '2026-11-24 10:04:00+00'
	);
	INSERT INTO mail.events (author, recipient, subject, sent)
	VALUES (
		'demo_ivan', 'office@example.net', 'Подтверждение встречи', '2026-11-24 11:30:00+00'
	);

	INSERT INTO mail.events (author, recipient, subject, sent)
	VALUES (
		'demo_ivan', 'hr@example.com', 'График работы на декабрь', '2026-12-03 08:45:00+00'
	);
	INSERT INTO mail.events (author, recipient, subject, sent)
	VALUES (
		'demo_anna', 'it@example.com', 'Обновление рабочего ПО', '2026-12-03 09:20:00+00'
	);
	INSERT INTO mail.events (author, recipient, subject, sent)
	VALUES (
		'demo_anna', 'partner@example.org', 'Обновлённый договор', '2026-12-03 10:00:00+00'
	) RETURNING id INTO event_id;
	UPDATE mail.events
	SET subject = 'Согласование обновлённого договора', version = 2
	WHERE id = event_id;
	INSERT INTO mail.events (author, recipient, subject, sent)
	VALUES (
		'demo_anna', 'client@example.org', 'Уточнение сроков поставки', '2026-12-03 10:02:00+00'
	);
	INSERT INTO mail.events (author, recipient, subject, sent)
	VALUES (
		'demo_anna', 'support@example.org', 'Токен для проверки доступа', '2026-12-03 10:04:00+00'
	);
	INSERT INTO mail.events (author, recipient, subject, sent)
	VALUES (
		'demo_anna', 'support@example.org', 'Пароль для проверки доступа', '2026-12-03 10:06:00+00'
	);
	INSERT INTO mail.events (author, recipient, subject, sent)
	VALUES (
		'demo_ivan', 'office@example.net', 'Дополнение к протоколу встречи', '2026-12-03 11:30:00+00'
	);
	INSERT INTO mail.events (author, recipient, subject, sent)
	VALUES (
		'demo_ivan', 'archive@example.com', 'Документы для архива', '2026-12-03 13:00:00+00'
	);
END;
$$;

DELETE FROM mail.sessions WHERE pid = pg_backend_pid();
COMMIT;
