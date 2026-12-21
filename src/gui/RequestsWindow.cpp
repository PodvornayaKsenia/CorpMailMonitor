#include "RequestsWindow.h"
#include "UiControls.h"
#include "DialogButtons.h"
#include "RequestStore.h"
#include <QTableWidget>

RequestsWindow::RequestsWindow(Database& database, QWidget* parent)
	: ListWindow(database, parent, "На проверке")
{
	QHBoxLayout* actions = new QHBoxLayout;
	layout->insertLayout(1, actions);
	Button(actions, "Открыть", [this]() { Guard([this]() { OpenLetter(); }); });
	Button(actions, "Одобрить", [this]() { Guard([this]() { Decide(true); }); });
	Button(actions, "Отклонить", [this]() { Guard([this]() { Decide(false); }); });
	actions->addStretch();
	connect(table, &QTableWidget::cellDoubleClicked, this, [this]() {
		Guard([this]() { OpenLetter(); });
	});
}

void RequestsWindow::Reload()
{
	Load("queue");
}

void RequestsWindow::Decide(bool approve)
{
	int row = Selected();
	QString action = approve ? "Одобрить" : "Отклонить";
	if (!Confirm(this, action + " письмо?\n" + Description(row), action))
		return;

	if (table->item(row, 0)->data(Qt::UserRole + 7).toBool())
		RequestStore::Decide(db, Key(row), approve);
	else
		db.Run("review", {{"key", Key(row)}, {"approve", approve},
			{"version", table->item(row, 0)->data(Qt::UserRole + 8)}});
	Refresh();
}
