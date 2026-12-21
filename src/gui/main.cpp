#include "MainWindow.h"
#include "LoginDialog.h"
#include <QApplication>
#include <QTranslator>
#include <QLibraryInfo>
#include <QLocale>

int main(int argc, char* argv[])
{
	QApplication app(argc,argv);
	QLocale::setDefault(QLocale(QLocale::Russian));
	QTranslator translation;
	if (translation.load("qtbase_ru",QLibraryInfo::path(QLibraryInfo::TranslationsPath)))
		app.installTranslator(&translation);
	app.setApplicationName("CorpMail Monitor");
	app.setStyleSheet(R"(
		QWidget#workspace { background:#fff; }
		QWidget#sidebar { background:#f0e9fa; }
		QDialog { background:#faf7ff; color:#27223a; }
		QLabel, QCheckBox { color:#30273f; }
		QLabel#brand { font-size:17px; font-weight:700; color:#53298f; }
		QLabel#pageTitle { font-size:24px; font-weight:700; color:#282032; }
		QLabel#role { padding:8px; color:#57466c; }
		QWidget#filters, QWidget#details { background:#faf7ff; border:1px solid #e6dcf2; border-radius:6px; }
		QPushButton { background:white; color:#30273f; border:1px solid #cfc4dc; padding:7px 10px; border-radius:5px; }
		QPushButton:hover, QPushButton:checked { background:#f1e8fb; }
		QPushButton#section { text-align:left; background:transparent; border:1px solid transparent; }
		QPushButton#section:hover { background:#e8dbf7; }
		QPushButton#section:checked, QPushButton#primary { background:#6940ae; color:white; }
		QPushButton#primary:hover { background:#563197; }
		QPushButton:disabled { background:#f6f3f8; color:#756b80; border-color:#e1d9e8; }
		QLineEdit,QComboBox,QAbstractSpinBox { background:white; color:#252035; border:1px solid #cac0db; border-radius:5px; padding:5px; }
		QTableWidget { background:white; color:#252035; border:1px solid #ddd4e7; alternate-background-color:#fbf9fd; selection-background-color:#ece1fa; selection-color:#282032; }
		QTableView::item { padding:0 5px; }
		QHeaderView::section { background:#e9dff8; color:#35234e; padding:7px; border:0; border-bottom:1px solid #d5c4eb; font-weight:600; }
	)");
	Database db;
	while (Login(db))
	{
		MainWindow window(db);
		window.show();
		int exitCode = app.exec();
		if (!window.SwitchUserRequested())
			return exitCode;

		db.connection.close();
	}
	return 0;
}
