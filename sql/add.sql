SELECT mail.add_event(
	:author,
	:recipient,
	:subject,
	CAST(:sent AS timestamptz)
);
