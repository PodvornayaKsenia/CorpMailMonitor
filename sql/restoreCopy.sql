SELECT mail.restore_copy(
	CAST(:copy AS jsonb)
);