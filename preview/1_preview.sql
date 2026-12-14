\getenv pass READER_PASSWORD

REVOKE ALL ON DATABASE preview FROM PUBLIC;

CREATE ROLE reader
	LOGIN
	PASSWORD :'pass';

GRANT CONNECT, TEMPORARY ON DATABASE preview TO reader;

ALTER ROLE reader SET idle_session_timeout = '2min';
ALTER ROLE reader SET statement_timeout = '10s';