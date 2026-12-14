SELECT mail.change_password(decode(:salt, 'hex'), decode(:secret, 'hex'));
