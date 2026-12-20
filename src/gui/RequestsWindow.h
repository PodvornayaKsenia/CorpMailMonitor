#pragma once
#include "ListWindow.h"

class RequestsWindow : public ListWindow
{
	public:
		RequestsWindow(Database& database, QWidget* parent);

		void Reload();

	private:
		void Decide(bool approve);
};
