SELECT mail.check_copy(
	CAST(:copy AS jsonb)
)::text;
