#define BOOST_TEST_MODULE offline

#include "../otpch.h"

#include "../configmanager.h"
#include "../game.h"
#include "../iologindata.h"
#include "../items.h"
#include "../offline.h"
#include "../player.h"
#include "../tests/test_helper.h"
#include "../town.h"
#include "../vocation.h"

#include <boost/json/parse.hpp>
#include <boost/test/unit_test.hpp>
#include <fstream>

extern Vocations g_vocations;

struct OfflineFixture
{
	OfflineFixture()
	{
		ConfigManager::setBoolean(ConfigManager::OFFLINE_MODE, true);
		if (!tfs::test::connectDatabase()) {
			throw std::runtime_error("Failed to initialize SQLite test database");
		}
	}

	Database& db = Database::getInstance();
};

BOOST_FIXTURE_TEST_CASE(offline_initializes_existing_schema, OfflineFixture)
{
	BOOST_TEST(Offline::initialize());
	BOOST_TEST(DatabaseManager::getDatabaseVersion() == Offline::SCHEMA_VERSION);
}

BOOST_FIXTURE_TEST_CASE(offline_seeds_demo_account_and_characters, OfflineFixture)
{
	BOOST_REQUIRE(Offline::initialize());
	BOOST_REQUIRE(Offline::seed());

	DBResult_ptr result = db.storeQuery("SELECT `id`, `email` FROM `accounts` WHERE `id` = 1");
	BOOST_REQUIRE(result);
	BOOST_TEST(result->getString("email") == "1");

	result = db.storeQuery("SELECT COUNT(*) AS `count` FROM `players` WHERE `account_id` = 1");
	BOOST_REQUIRE(result);
	BOOST_TEST(result->getNumber<uint32_t>("count") == 5);

	result = db.storeQuery("SELECT `group_id` FROM `players` WHERE `name` = 'Gamemaster'");
	BOOST_REQUIRE(result);
	BOOST_TEST(result->getNumber<uint16_t>("group_id") == 6);

	// Seeding must be idempotent.
	BOOST_REQUIRE(Offline::seed());
	result = db.storeQuery("SELECT COUNT(*) AS `count` FROM `players` WHERE `account_id` = 1");
	BOOST_REQUIRE(result);
	BOOST_TEST(result->getNumber<uint32_t>("count") == 5);
}

namespace {

boost::json::object readReadyFile(const std::filesystem::path& path)
{
	std::ifstream in{path};
	const std::string contents{std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>()};
	return boost::json::parse(contents).as_object();
}

} // namespace

BOOST_FIXTURE_TEST_CASE(offline_writes_ready_file, OfflineFixture)
{
	ConfigManager::setNumber(ConfigManager::GAME_PORT, 17172);
	ConfigManager::setNumber(ConfigManager::STATUS_PORT, 17171);
	ConfigManager::setNumber(ConfigManager::HTTP_PORT, 18080);
	ConfigManager::setString(ConfigManager::READY_TOKEN, "ready-token");

	const auto path = std::filesystem::temp_directory_path() / "tfs-ready-test.json";
	std::error_code ec;
	std::filesystem::remove(path, ec);

	Offline::setReadyFile(path.string());
	Offline::writeReadyFile();

	BOOST_REQUIRE(std::filesystem::exists(path));

	const auto record = readReadyFile(path);
	BOOST_TEST(record.at("status").as_string() == "ready");
	// The token lets a launcher tell this run's record from a stale one.
	BOOST_TEST(record.at("token").as_string() == "ready-token");
	BOOST_TEST(record.at("gamePort").as_int64() == 17172);
	BOOST_TEST(record.at("statusPort").as_int64() == 17171);
	BOOST_TEST(record.at("httpPort").as_int64() == 18080);
	BOOST_TEST(record.at("protocol").as_object().at("min").as_int64() == CLIENT_VERSION_MIN);
	BOOST_TEST(record.contains("map"));
	BOOST_TEST(record.contains("itemsOtb"));
}

BOOST_FIXTURE_TEST_CASE(offline_reports_startup_failure, OfflineFixture)
{
	ConfigManager::setString(ConfigManager::READY_TOKEN, "fail-token");

	const auto path = std::filesystem::temp_directory_path() / "tfs-ready-failure-test.json";
	std::error_code ec;
	std::filesystem::remove(path, ec);

	Offline::setReadyFile(path.string());
	Offline::writeStartupFailure("items.otb is missing");

	BOOST_REQUIRE(std::filesystem::exists(path));

	const auto record = readReadyFile(path);
	// A launcher must learn why startup failed instead of waiting for a timeout.
	BOOST_TEST(record.at("status").as_string() == "error");
	BOOST_TEST(record.at("message").as_string() == "items.otb is missing");
	BOOST_TEST(record.at("token").as_string() == "fail-token");
}

BOOST_FIXTURE_TEST_CASE(offline_character_load_save_roundtrip, OfflineFixture)
{
	std::filesystem::current_path(TFS_SOURCE_DIR);

	BOOST_REQUIRE(g_game.groups.load());
	std::ifstream vocationFile{"data/XML/vocations.xml"};
	BOOST_REQUIRE(g_vocations.loadFromXml(vocationFile, "data/XML/vocations.xml"));
	BOOST_REQUIRE(Item::items.loadFromOtb("data/items/items.otb"));
	BOOST_REQUIRE(Item::items.loadFromXml());

	g_game.map.towns.setTown(1, new Town{1, "Test Town", Position{100, 100, 7}});

	BOOST_REQUIRE(Offline::initialize());
	BOOST_REQUIRE(Offline::seed());

	const auto guid = IOLoginData::getGuidByName("Sorcerer");
	BOOST_REQUIRE(guid != 0);

	Player player(nullptr);
	BOOST_REQUIRE(IOLoginData::loadPlayerById(&player, guid));
	player.setBankBalance(12345);
	BOOST_REQUIRE(IOLoginData::savePlayer(&player));

	Player loaded(nullptr);
	BOOST_REQUIRE(IOLoginData::loadPlayerById(&loaded, guid));
	BOOST_TEST(loaded.getBankBalance() == 12345);
}
