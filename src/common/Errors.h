#pragma once

#include <QString>
#include <stdexcept>

class AppError : public std::runtime_error
{
	public:
		explicit AppError(const QString& message) : std::runtime_error(message.toStdString()) {}
};

class InputError : public AppError
{
	public:
		using AppError::AppError;
};

class DatabaseError : public AppError
{
	public:
		using AppError::AppError;
};

class TimeoutError : public DatabaseError
{
	public:
		using DatabaseError::DatabaseError;
};
