#include "Window.h"
#include "UiControls.h"
#include "JournalPage.h"
#include "RequestsWindow.h"
#include "ReportsWindow.h"
#include "BackupDialog.h"
#include <QButtonGroup>
#include <QLabel>
#include <QStackedWidget>

Window::Window(Database& database)
{
	setWindowTitle("CorpMail Monitor — "+database.login);
	resize(1220,690);
	setMinimumSize(820,520);
	setObjectName("workspace");
	QHBoxLayout* layout = new QHBoxLayout(this);
	layout->setContentsMargins(0,0,0,0);
	layout->setSpacing(0);

	QWidget* sidebar = new QWidget;
	sidebar->setObjectName("sidebar");
	sidebar->setFixedWidth(210);
	menu = new QVBoxLayout(sidebar);
	menu->setContentsMargins(12,18,12,16);
	menu->setSpacing(6);
	QLabel* brand = new QLabel("CorpMail Monitor");
	brand->setObjectName("brand");
	menu->addWidget(brand);
	menu->addSpacing(14);
	layout->addWidget(sidebar);

	sections = new QButtonGroup(this);
	pages = new QStackedWidget;
	layout->addWidget(pages,1);

	JournalPage* journal = new JournalPage(database,pages);
	AddPage("Почтовые события",journal,[journal]() { journal->Reload(); });

	RequestsWindow* requests = new RequestsWindow(database,pages,[journal](QWidget* parent) {
		journal->Submit(parent);
	});
	AddPage("Заявки",requests,[requests]() { requests->Reload(); });

	if (database.security)
	{
		ReportsWindow* reports = new ReportsWindow(database,pages);
		AddPage("Отчёты",reports,[reports]() { reports->Reload(); });

		ListWindow* audit = new ListWindow(database,pages,"Журнал действий");
		AddPage("Журнал действий",audit,[audit]() { audit->Load("audit"); });

		ListWindow* staff = new ListWindow(database,pages,"Сотрудники");
		if (database.admin)
			staff->AddStaffActions();
		AddPage("Сотрудники",staff,[staff]() { staff->Load("staff"); });

		if (database.admin)
			AddPage("Резервные копии",new BackupDialog(database,pages));
	}

	menu->addStretch();
	QLabel* role = new QLabel(database.admin ? "Администратор ИБ" : database.security ? "Специалист ИБ" : "Сотрудник");
	role->setObjectName("role");
	menu->addWidget(role);
	Button(menu,"Сменить пользователя",[this]() {
		switchUser = true;
		close();
	});
	Button(menu,"Выход",[this]() { close(); });
	sections->button(0)->click();
}

void Window::AddPage(const QString& title, QWidget* page, const function<void()>& reload)
{
	int index = pages->addWidget(page);
	QPushButton* button = Button(menu,title,[this,index,reload]() {
		pages->setCurrentIndex(index);
		if (reload)
			reload();
	});
	button->setObjectName("section");
	button->setCheckable(true);
	sections->addButton(button,index);
}

bool Window::SwitchUserRequested() const
{
	return switchUser;
}
