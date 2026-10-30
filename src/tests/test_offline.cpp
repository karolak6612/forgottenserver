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

BOOST_FIXTURE_TEST_CASE(offline_writes_ready_file, OfflineFixture)
{
	ConfigManager::setNumber(ConfigManager::GAME_PORT, 17172);
	ConfigManager::setNumber(ConfigManager::STATUS_PORT, 17171);
	ConfigManager::setNumber(ConfigManager::HTTP_PORT, 18080);

	const auto path = std::filesystem::temp_directory_path() / "tfs-ready-test.json";
	Offline::setReadyFile(path.string());
	Offline::writeReadyFile();

	BOOST_TEST(std::filesystem::exists(path));
	std::ifstream in{path};
	std::string contents((std::istreambuf_iterator<char>(in)), std::istreambuf_iterator<char>());
	BOOST_TEST(contents.find("\"gamePort\": 17172") != std::string::npos);
	BOOST_TEST(contents.find("\"httpPort\": 18080") != std::string::npos);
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
