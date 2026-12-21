SELECT mail.save_report(
	CAST(:first AS date),
	CAST(:last AS date),
	:mode,
	:sorted,
	:direction
);