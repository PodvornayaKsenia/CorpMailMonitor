SELECT mail.submit(
	:recipient,
	:subject,
	CAST(:sent AS timestamptz)
);