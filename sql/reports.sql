SELECT
	id,
	author,
	to_char(start_day, 'DD.MM.YYYY'),
	to_char(end_day, 'DD.MM.YYYY'),
	to_char(created AT TIME ZONE 'UTC', 'DD.MM.YYYY HH24:MI:SS'),
	end_day - start_day + 1,
	CASE selection
		WHEN 0 THEN CASE WHEN coalesce(direction, 'Внешние исходящие') = 'Внешние исходящие' THEN 'Все внешние' ELSE 'Все письма' END
		WHEN 1 THEN 'Средний риск'
		WHEN 2 THEN 'Высокий риск'
		WHEN 3 THEN 'Спам'
		WHEN 4 THEN 'Карантин'
		WHEN 5 THEN 'На проверке'
		WHEN 6 THEN 'Отклонённые'
	END,
	CASE WHEN imported_summary IS NULL THEN 'База данных' ELSE 'Импорт JSON' END,
	coalesce(direction, 'Внешние исходящие')
FROM mail.visible_reports
ORDER BY id DESC
LIMIT 101
OFFSET :skip;