// Copyright 2023 The Forgotten Server Authors. All rights reserved.
// Use of this source code is governed by the GPL-2.0 License that can be found in the LICENSE file.

#ifndef FS_TESTS_TEST_HELPER_H
#define FS_TESTS_TEST_HELPER_H

#include "../configmanager.h"
#include "../database.h"
#include "../databasemanager.h"

#include <fmt/format.h>

#include <filesystem>
#include <string>

#ifdef _WIN32
#include <process.h>
#else
#include <unistd.h>
#endif

namespace tfs::test {

inline std::string testDatabasePath()
{
	static const std::string path = [] {
#ifdef _WIN32
		const auto processId = _getpid();
#else
		const auto processId = getpid();
#endif
		auto file = std::filesystem::temp_directory_path() /
		            fmt::format("tfs-test-{}.sqlite", static_cast<long long>(processId));
		std::error_code ec;
		std::filesystem::remove(file, ec);
		return file.string();
	}();
	return path;
}

inline bool connectDatabase()
{
#ifdef USE_SQLITE
	ConfigManager::setString(ConfigManager::SQLITE_DB, testDatabasePath());
#endif

	Database& db = Database::getInstance();
	if (!db.connect()) {
		return false;
	}

#ifdef USE_SQLITE
	return DatabaseManager::createSchema(std::string{TFS_SOURCE_DIR} + "/schema_sqlite.sql");
#else
	return true;
#endif
}

} // namespace tfs::test

#endif // FS_TESTS_TEST_HELPER_H
