#define BOOST_TEST_MODULE database_sqlite

#include "../otpch.h"

#include "../databasemanager.h"
#include "../databasetasks.h"
#include "../offline.h"
#include "../tests/test_helper.h"
#include "../tools.h"

#include <boost/test/unit_test.hpp>

struct SQLiteDatabaseFixture
{
	SQLiteDatabaseFixture()
	{
		if (!tfs::test::connectDatabase()) {
			throw std::runtime_error("Failed to initialize SQLite test database");
		}
	}

	Database& db = Database::getInstance();
};

BOOST_FIXTURE_TEST_CASE(sqlite_schema_and_version, SQLiteDatabaseFixture)
{
	BOOST_TEST(db.isSQLite());
	BOOST_TEST(DatabaseManager::isDatabaseSetup());
	BOOST_TEST(DatabaseManager::getDatabaseVersion() == Offline::SCHEMA_VERSION);
}

BOOST_FIXTURE_TEST_CASE(sqlite_basic_queries_and_escaping, SQLiteDatabaseFixture)
{
	BOOST_TEST(db.executeQuery(
	    "INSERT INTO `accounts` (`name`, `email`, `password`) VALUES ('sqlite-test', 'sqlite@example.com', "
	    "SHA1('secret'))"));

	DBResult_ptr result = db.storeQuery(
	    "SELECT `id`, UNHEX(`password`) AS `password` FROM `accounts` WHERE `email` = 'sqlite@example.com'");
	BOOST_REQUIRE(result);
	BOOST_TEST(result->getString("password") == transformToSHA1("secret"));
	BOOST_TEST(result->getNumber<uint64_t>("id") > 0);

	BOOST_TEST(db.escapeString("O'Reilly") == "'O''Reilly'");
	BOOST_TEST(db.escapeBlob(std::string_view{"\0\1", 2}) == "X'0001'");

	DBInsert insert("INSERT INTO `server_config` (`config`, `value`) VALUES ");
	insert.addRow("'test-key-1', 'one'");
	insert.addRow("'test-key-2', 'two'");
	BOOST_TEST(insert.execute());

	result = db.storeQuery("SELECT `value` FROM `server_config` WHERE `config` = 'test-key-2'");
	BOOST_REQUIRE(result);
	BOOST_TEST(result->getString("value") == "two");
}

BOOST_FIXTURE_TEST_CASE(sqlite_transactions, SQLiteDatabaseFixture)
{
	{
		DBTransaction transaction;
		BOOST_REQUIRE(transaction.begin());
		BOOST_TEST(db.executeQuery("INSERT INTO `server_config` (`config`, `value`) VALUES ('committed-key', 'yes')"));
		BOOST_TEST(transaction.commit());
	}

	{
		DBTransaction transaction;
		BOOST_REQUIRE(transaction.begin());
		BOOST_TEST(db.executeQuery("INSERT INTO `server_config` (`config`, `value`) VALUES ('rolled-back-key', 'no')"));
		// Destructor rolls this transaction back.
	}

	BOOST_TEST(static_cast<bool>(db.storeQuery("SELECT 1 FROM `server_config` WHERE `config` = 'committed-key'")));
	BOOST_TEST(!db.storeQuery("SELECT 1 FROM `server_config` WHERE `config` = 'rolled-back-key'"));
}

BOOST_FIXTURE_TEST_CASE(sqlite_blob_roundtrip, SQLiteDatabaseFixture)
{
	BOOST_REQUIRE(db.executeQuery(
	    "INSERT INTO `accounts` (`name`, `email`, `password`) VALUES ('blob-test', 'blob@example.com', SHA1('secret'))"));
	const auto accountId = db.getLastInsertId();

	BOOST_REQUIRE(db.executeQuery(
	    fmt::format("INSERT INTO `players` (`name`, `account_id`) VALUES ('Blob Test', {:d})", accountId)));
	const auto playerId = db.getLastInsertId();

	const std::string blob{"\0\1\2\3", 4};
	BOOST_TEST(db.executeQuery(
	    fmt::format("INSERT INTO `player_items` (`player_id`, `pid`, `sid`, `itemtype`, `count`, `attributes`) VALUES "
	                "({:d}, 0, 1, 1, 1, {})",
	                playerId, db.escapeBlob(blob))));

	DBResult_ptr result =
	    db.storeQuery(fmt::format("SELECT `attributes` FROM `player_items` WHERE `player_id` = {:d}", playerId));
	BOOST_REQUIRE(result);
	BOOST_TEST(result->getString("attributes") == std::string_view{blob});
}

BOOST_FIXTURE_TEST_CASE(sqlite_async_database_task, SQLiteDatabaseFixture)
{
	DatabaseTasks tasks;
	tasks.start();
	tasks.addTask("INSERT INTO `server_config` (`config`, `value`) VALUES ('async-key', 'yes')");

	bool found = false;
	for (int attempt = 0; attempt < 200 && !found; ++attempt) {
		found = static_cast<bool>(db.storeQuery("SELECT 1 FROM `server_config` WHERE `config` = 'async-key'"));
		if (!found) {
			std::this_thread::sleep_for(std::chrono::milliseconds(10));
		}
	}

	tasks.shutdown();
	tasks.join();
	BOOST_TEST(found);
}
