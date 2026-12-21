#pragma once
#include "TablePage.h"

class ReviewPage : public TablePage
{
	public:
		ReviewPage(Database& database, QWidget* parent);

		void Reload();

	private:
		void Decide(bool approve);
};
