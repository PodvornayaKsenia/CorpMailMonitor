cmake_minimum_required(VERSION 3.16)
project(CorpMailMonitor LANGUAGES CXX)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
find_package(Qt6 REQUIRED COMPONENTS Widgets Sql)
find_package(OpenSSL REQUIRED COMPONENTS Crypto)

add_library(mailcore STATIC
	src/storage/Auth.cpp
	src/analysis/MailAnalyzer.cpp
	src/backup/BackupCrypto.cpp
	src/backup/BackupService.cpp
	src/backup/BackupPreview.cpp
	src/storage/MailEventStore.cpp
	src/storage/ReportStore.cpp
	src/storage/Database.cpp
	src/common/Validation.cpp
)
target_include_directories(mailcore PUBLIC src/backup src/common src/storage src/gui src/analysis)
target_link_libraries(mailcore PUBLIC Qt6::Sql OpenSSL::Crypto)

set(gui
	src/gui/MainWindow.cpp
	src/gui/LetterDialog.cpp
	src/gui/MailSettings.cpp
	src/gui/TablePage.cpp
	src/gui/JournalPage.cpp
	src/gui/ReportsPage.cpp
	src/gui/ReviewPage.cpp
	src/gui/JournalFilters.cpp
	src/gui/BackupPage.cpp
	src/gui/LoginDialog.cpp
)
add_executable(CorpMailMonitor src/gui/main.cpp ${gui})
target_link_libraries(CorpMailMonitor PRIVATE mailcore Qt6::Widgets)

set(requests
	mailSettings
	saveSettings
	importMail
	saveManualEvent
	reviewMail
	firstRun
	challenge
	createUser
	changePassword
	disableUser
	eventHistory
	reportSummary
	importReport
	compatibleReports
	exportCopy
	checkCopy
	lockCopy
	restoreCopy
	signIn
	journal
	reviewQueue
	staff
	audit
	reports
	reportRows
	decideRequest
	removeEvent
	saveReport
	compareReports
)
file(MAKE_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/sql")
foreach(request IN LISTS requests)
    configure_file("sql/${request}.sql" "${CMAKE_CURRENT_BINARY_DIR}/sql/${request}.sql" COPYONLY)
endforeach()

configure_file(demo_mail.json demo_mail.json COPYONLY)
