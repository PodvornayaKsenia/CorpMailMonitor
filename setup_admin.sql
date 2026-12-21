\getenv token INSTALL_TOKEN
BEGIN;
LOCK TABLE mail.passwords IN SHARE ROW EXCLUSIVE MODE;
INSERT INTO mail.installation (id,proof,expires)
SELECT 1, public.digest(:'token','sha256'), clock_timestamp() + interval '15 minutes'
WHERE mail.first_run()
ON CONFLICT (id) DO UPDATE SET proof = excluded.proof, expires = excluded.expires;
COMMIT;
