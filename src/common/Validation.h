#pragma once

#include <QString>
#include <cstdint>

uint64_t ParseId(const QString& text);
void CheckFields(const QString& recipient, const QString& subject);
