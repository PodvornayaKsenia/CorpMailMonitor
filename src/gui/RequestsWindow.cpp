#include "RequestsWindow.h"
#include "UiControls.h"
#include "DialogButtons.h"
#include "RequestStore.h"

RequestsWindow::RequestsWindow(Database& database, QWidget* parent, const function<void(QWidget*)>& submit)
	: ListWindow(database,parent,"Заявки")
{
	QHBoxLayout* actions = new QHBoxLayout;
	layout->insertLayout(1,actions);
	if (db.security)
	{
		Button(actions,"Одобрить",[this]() { Guard([this]() { Decide(true); }); });
		Button(actions,"Отклонить",[this]() { Guard([this]() { Decide(false); }); });
	}
	else
	{
		Button(actions,"Подать заявку",[this,submit]() {
			Guard([this,submit]() {
				submit(this);
				Load("queue");
			});
		});
	}
	actions->addStretch();
}

void RequestsWindow::Reload()
{
	Load("queue");
}

void RequestsWindow::Decide(bool approve)
{
	int row = Selected();
	if (Cell(row,5)!="На рассмотрении")
		throw InputError("Эта заявка уже рассмотрена.");
	QString action = approve ? "Одобрить" : "Отклонить";
	if (!Confirm(this,action+" заявку от "+Cell(row,1)+"?\n"+Description(row),action))
		return;
	RequestStore::Decide(db,Key(row),approve);
	Refresh();
}
