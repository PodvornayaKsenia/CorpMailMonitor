SELECT mail.create_user(
	:login, :email, :job,
	decode(:salt, 'hex'), decode(:secret, 'hex'), :token
);
