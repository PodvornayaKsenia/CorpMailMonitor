cmake_minimum_required(VERSION 3.16)
project(CorpMailMonitor LANGUAGES CXX)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
find_package(Qt6 REQUIRED COMPONENTS Widgets Sql)
find_package(OpenSSL REQUIRED COMPONENTS Crypto)

add_library(mailcore STATIC
	src/storage/Auth.cpp
	src/storage/MailCheck.cpp
	src/backup/BackupCrypto.cpp
	src/backup/BackupService.cpp
	src/backup/Preview.cpp
	src/storage/MailEventStore.cpp
	src/storage/RequestStore.cpp
	src/storage/ReportStore.cpp
	src/storage/Database.cpp
	src/common/Validation.cpp
)
target_include_directories(mailcore PUBLIC src/backup src/common src/storage src/gui)
target_link_libraries(mailcore PUBLIC Qt6::Sql OpenSSL::Crypto)

set(gui
	src/gui/Window.cpp
	src/gui/LetterDialog.cpp
	src/gui/MailSettings.cpp
	src/gui/ListWindow.cpp
	src/gui/JournalPage.cpp
	src/gui/ReportsWindow.cpp
	src/gui/RequestsWindow.cpp
	src/gui/FilterDialog.cpp
	src/gui/BackupDialog.cpp
	src/gui/LoginDialog.cpp
)
add_executable(CorpMailMonitor src/gui/main.cpp ${gui})
target_link_libraries(CorpMailMonitor PRIVATE mailcore Qt6::Widgets)

set(requests
	settings
	saveSettings
	importMail
	manual
	review
	firstRun
	challenge
	createUser
	changePassword
	disableUser
	history
	summary
	importReport
	choices
	exportCopy
	checkCopy
	lockCopy
	restoreCopy
	session
	journal
	queue
	staff
	audit
	reports
	reportRows
	submit
	decide
	add
	edit
	remove
	saveReport
	compare
)
file(MAKE_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/sql")
foreach(request IN LISTS requests)
    configure_file("sql/${request}.sql" "${CMAKE_CURRENT_BINARY_DIR}/sql/${request}.sql" COPYONLY)
endforeach()

configure_file(demo_mail.json demo_mail.json COPYONLY)
