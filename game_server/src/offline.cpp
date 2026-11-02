// Copyright 2023 The Forgotten Server Authors. All rights reserved.
// Use of this source code is governed by the GPL-2.0 License that can be found in the LICENSE file.

#include "otpch.h"

#include "offline.h"

#include "configmanager.h"
#include "database.h"
#include "databasemanager.h"
#include "game.h"
#include "item.h"
#include "scheduler.h"
#include "tasks.h"
#include "tools.h"
#include "town.h"

#include <boost/json/serialize.hpp>
#include <boost/json/value.hpp>
#include <filesystem>
#include <fstream>

#ifdef _WIN32
#include <process.h>
#include <windows.h>
#else
#include <cerrno>
#include <csignal>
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
		        "`creation`) VALUES (1, '1', {:s}, NULL, 6, 0, '1', 0)",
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

namespace {

// Schema of the ready file; see launch/README.md.
constexpr auto READY_SCHEMA = "otlocal.ready/1";

int32_t currentPid()
{
#ifdef _WIN32
	return static_cast<int32_t>(_getpid());
#else
	return static_cast<int32_t>(getpid());
#endif
}

/* Write the ready file atomically: a launcher polls this path, and must never
 * read a half-written file. */
void writeStatus(std::string_view status, std::string_view message)
{
	if (readyFile.empty()) {
		return;
	}

	const auto path = std::filesystem::path(readyFile);
	if (const auto parent = path.parent_path(); !parent.empty()) {
		std::error_code ec;
		std::filesystem::create_directories(parent, ec);
	}

	boost::json::object out;
	out["schema"] = READY_SCHEMA;
	out["status"] = status;
	out["pid"] = currentPid();

	// Echoed back so a launcher can tell this run's file from a stale one.
	if (const std::string& token = getString(ConfigManager::READY_TOKEN); !token.empty()) {
		out["token"] = token;
	}

	if (!message.empty()) {
		out["message"] = message;
	}

	out["gamePort"] = getNumber(ConfigManager::GAME_PORT);
	out["statusPort"] = getNumber(ConfigManager::STATUS_PORT);
	out["httpPort"] = getNumber(ConfigManager::HTTP_PORT);

	boost::json::object protocol;
	protocol["min"] = CLIENT_VERSION_MIN;
	protocol["max"] = CLIENT_VERSION_MAX;
	protocol["version"] = CLIENT_VERSION_STR;
	out["protocol"] = std::move(protocol);

	out["map"] = ConfigManager::mapPath();
	out["mapName"] = getString(ConfigManager::MAP_NAME);

	boost::json::object otb;
	otb["path"] = ConfigManager::itemsOtbPath();
	otb["major"] = Item::items.majorVersion;
	otb["minor"] = Item::items.minorVersion;
	otb["build"] = Item::items.buildNumber;
	out["itemsOtb"] = std::move(otb);

	if (const std::string& session = getString(ConfigManager::SESSION_FILE); !session.empty()) {
		out["session"] = session;
	}
	if (const std::string& name = getString(ConfigManager::SESSION_NAME); !name.empty()) {
		out["sessionName"] = name;
	}

	const auto temporary = std::filesystem::path{readyFile + ".tmp"};
	{
		std::ofstream file{temporary, std::ios::binary | std::ios::trunc};
		if (!file.is_open()) {
			std::cout << "[Warning - Offline] Unable to write the ready file: " << readyFile << std::endl;
			return;
		}
		file << boost::json::serialize(out) << std::endl;
	}

	std::error_code ec;
	std::filesystem::rename(temporary, path, ec);
	if (ec) {
		// Same-directory rename should not fail; fall back to a direct write.
		std::ofstream file{path, std::ios::binary | std::ios::trunc};
		file << boost::json::serialize(out) << std::endl;
		std::filesystem::remove(temporary, ec);
	}
}

// How often the launcher process is checked, in milliseconds.
constexpr uint32_t PARENT_CHECK_INTERVAL = 2000;

void scheduleParentCheck(int32_t pid);

bool isProcessAlive(int32_t pid)
{
#ifdef _WIN32
	const HANDLE handle = OpenProcess(SYNCHRONIZE, FALSE, static_cast<DWORD>(pid));
	if (!handle) {
		return false;
	}

	const bool alive = WaitForSingleObject(handle, 0) == WAIT_TIMEOUT;
	CloseHandle(handle);
	return alive;
#else
	if (kill(static_cast<pid_t>(pid), 0) == 0) {
		return true;
	}
	// EPERM means the process exists but belongs to someone else.
	return errno != ESRCH;
#endif
}

void scheduleParentCheck(int32_t pid)
{
	g_scheduler.addEvent(createSchedulerTask(PARENT_CHECK_INTERVAL, [pid]() {
		if (isProcessAlive(pid)) {
			scheduleParentCheck(pid);
			return;
		}

		std::cout << ">> Launcher process " << pid << " exited; shutting down." << std::endl;
		g_dispatcher.addTask([]() { g_game.setGameState(GAME_STATE_SHUTDOWN); });
	}));
}

} // namespace

void writeReadyFile()
{
	// A launcher-driven run reports readiness even outside offline mode.
	const bool launcherDriven = !readyFile.empty() || !getString(ConfigManager::READY_TOKEN).empty();
	if (!ConfigManager::isOffline() && !launcherDriven) {
		return;
	}

	const int32_t gamePort = getNumber(ConfigManager::GAME_PORT);
	const int32_t statusPort = getNumber(ConfigManager::STATUS_PORT);
	const int32_t httpPort = getNumber(ConfigManager::HTTP_PORT);

	std::cout << "TFS_READY game=" << gamePort << " status=" << statusPort << " http=" << httpPort << std::endl;

	writePid();
	writeStatus("ready", {});
}

void writeStartupFailure(std::string_view message) { writeStatus("error", message); }

void startParentWatchdog()
{
	const int32_t parentPid = getNumber(ConfigManager::PARENT_PID);
	if (parentPid <= 0) {
		return;
	}

	std::cout << ">> Watching launcher process " << parentPid << "; the server stops when it exits." << std::endl;
	scheduleParentCheck(parentPid);
}

void setReadyFile(std::string path) { readyFile = std::move(path); }

void setPidFile(std::string path) { pidFile = std::move(path); }

} // namespace Offline
