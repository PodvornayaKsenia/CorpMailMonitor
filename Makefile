.PHONY: run demo stop

run:
	sh run.sh

demo:
	sh setup.sh
	docker compose up -d --wait db
	docker compose exec -T db psql -X -U postgres -d corp -v ON_ERROR_STOP=1 < sql/demo.sql

stop:
	docker compose down
