SELECT
	id,
	author,
	to_char(start_day, 'DD.MM.YYYY'),
	to_char(end_day, 'DD.MM.YYYY'),
	to_char(created AT TIME ZONE 'UTC', 'DD.MM.YYYY HH24:MI:SS'),
	end_day - start_day + 1,
	CASE selection
		WHEN 0 THEN 'Все внешние'
		WHEN 1 THEN 'Требуют проверки'
		ELSE 'Высокий риск'
	END,
	CASE WHEN imported_summary IS NULL THEN 'База данных' ELSE 'Импорт JSON' END
FROM mail.visible_reports
ORDER BY id DESC
LIMIT 101
OFFSET :skip;