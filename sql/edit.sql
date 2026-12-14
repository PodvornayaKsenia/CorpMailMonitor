SELECT mail.edit_event(
	:key,
	:version,
	:recipient,
	:subject,
	CAST(:sent AS timestamptz)
);
