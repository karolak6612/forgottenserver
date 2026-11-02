// Copyright 2023 The Forgotten Server Authors. All rights reserved.
// Use of this source code is governed by the GPL-2.0 License that can be found in the LICENSE file.

#include "otpch.h"

#include "offline.h"

#include "configmanager.h"
#include "database.h"
#include "databasemanager.h"
#include "game.h"
#include "tools.h"
#include "town.h"

#include <filesystem>
#include <fstream>

#ifdef _WIN32
#include <process.h>
#else
#include <unistd.h>
#endif

extern Game g_game;

namespace {

std::string readyFile;
std::string pidFile;

struct SeedPlayer
{
	const char* name;
	uint16_t vocation;
	uint16_t groupId;
};

constexpr std::array<SeedPlayer, 5> seedPlayers{{
    {"Sorcerer", 1, 1},
    {"Druid", 2, 1},
    {"Paladin", 3, 1},
    {"Knight", 4, 1},
    {"Gamemaster", 0, 6},
}};

void writePid()
{
	if (pidFile.empty()) {
		return;
	}

	const auto parent = std::filesystem::path(pidFile).parent_path();
	if (!parent.empty()) {
		std::error_code ec;
		std::filesystem::create_directories(parent, ec);
	}

	std::ofstream out{pidFile};
#ifdef _WIN32
	out << _getpid();
#else
	out << getpid();
#endif
	out << '\n';
}

} // namespace

namespace Offline {

bool initialize()
{
	if (!ConfigManager::isOffline()) {
		return true;
	}

	Database& db = Database::getInstance();
	if (!db.isSQLite()) {
		std::cout << "[Error - Offline] Offline mode requires the SQLite backend." << std::endl;
		return false;
	}

	if (!DatabaseManager::isDatabaseSetup()) {
		std::cout << ">> Creating offline SQLite schema" << std::endl;
		if (!DatabaseManager::createSchema("schema_sqlite.sql") || !DatabaseManager::isDatabaseSetup()) {
			std::cout << "[Error - Offline] Unable to create the offline database." << std::endl;
			return false;
		}
	}

	const int32_t version = DatabaseManager::getDatabaseVersion();
	if (version != SCHEMA_VERSION) {
		std::cout << "[Error - Offline] Database schema version " << version << " does not match expected version "
		          << SCHEMA_VERSION << ". Delete the offline database and restart." << std::endl;
		return false;
	}

	return true;
}

bool seed()
{
	if (!ConfigManager::isOffline()) {
		return true;
	}

	Database& db = Database::getInstance();

	if (!db.storeQuery("SELECT `id` FROM `accounts` WHERE `id` = 1")) {
		const std::string password = transformToSHA1Hex("1");
		if (!db.executeQuery(fmt::format(
		        "INSERT INTO `accounts` (`id`, `name`, `password`, `secret`, `type`, `premium_ends_at`, `email`, "
		        "`creation`) VALUES (1, '1', {:s}, NULL, 1, 0, '1', 0)",
		        db.escapeString(password)))) {
			std::cout << "[Error - Offline] Unable to seed the demo account." << std::endl;
			return false;
		}
	}

	const Town* town = g_game.map.towns.getTown(1);
	if (!town) {
		std::cout << "[Warning - Offline] Town 1 was not found in the loaded map; using fallback spawn position."
		          << std::endl;
	}

	const Position spawn = town ? town->templePosition : Position{100, 100, 7};
	const uint32_t townId = town ? town->id : 1;

	for (const auto& seedPlayer : seedPlayers) {
		if (db.storeQuery(
		        fmt::format("SELECT `id` FROM `players` WHERE `name` = {:s}", db.escapeString(seedPlayer.name)))) {
			continue;
		}

		const auto query = fmt::format(
		    "INSERT INTO `players` (`name`, `group_id`, `account_id`, `level`, `vocation`, `health`, `healthmax`, "
		    "`mana`, `manamax`, `town_id`, `posx`, `posy`, `posz`, `cap`, `sex`, `looktype`) VALUES "
		    "({:s}, {:d}, 1, 8, {:d}, 150, 150, 0, 0, {:d}, {:d}, {:d}, {:d}, 400, 1, 136)",
		    db.escapeString(seedPlayer.name), seedPlayer.groupId, seedPlayer.vocation, townId, spawn.getX(),
		    spawn.getY(), spawn.getZ());

		if (!db.executeQuery(query)) {
			std::cout << "[Error - Offline] Unable to seed character " << seedPlayer.name << '.' << std::endl;
			return false;
		}

		std::cout << "> Offline character seeded: " << seedPlayer.name << std::endl;
	}

	return true;
}

void writeReadyFile()
{
	if (!ConfigManager::isOffline()) {
		return;
	}

	const int32_t gamePort = getNumber(ConfigManager::GAME_PORT);
	const int32_t statusPort = getNumber(ConfigManager::STATUS_PORT);
	const int32_t httpPort = getNumber(ConfigManager::HTTP_PORT);

	std::cout << "TFS_READY game=" << gamePort << " status=" << statusPort << " http=" << httpPort << std::endl;

	writePid();

	if (readyFile.empty()) {
		return;
	}

	const auto parent = std::filesystem::path(readyFile).parent_path();
	if (!parent.empty()) {
		std::error_code ec;
		std::filesystem::create_directories(parent, ec);
	}

#ifdef _WIN32
	const auto pid = _getpid();
#else
	const auto pid = getpid();
#endif

	std::ofstream out{readyFile};
	out << "{\n"
	    << "  \"pid\": " << pid << ",\n"
	    << "  \"gamePort\": " << gamePort << ",\n"
	    << "  \"statusPort\": " << statusPort << ",\n"
	    << "  \"httpPort\": " << httpPort << "\n"
	    << "}\n";

	writePid();
}

void setReadyFile(std::string path) { readyFile = std::move(path); }

void setPidFile(std::string path) { pidFile = std::move(path); }

} // namespace Offline
