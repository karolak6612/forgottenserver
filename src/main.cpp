// Copyright 2023 The Forgotten Server Authors. All rights reserved.
// Use of this source code is governed by the GPL-2.0 License that can be found in the LICENSE file.

#include "otpch.h"

#include "configmanager.h"
#include "offline.h"
#include "otserv.h"
#include "tools.h"

namespace {

void printUsage()
{
	std::clog << "Usage:\n"
	             "\n"
	             "\t--offline\t\t\tRun as a self-contained loopback server.\n"
	             "\t--allow-any-map\t\tIgnore OTBM item-version guardrails (compatibility testing).\n"
	             "\t--config=$1\t\t\tAlternate configuration file path.\n"
	             "\t--ip=$1\t\t\tIP address of the server.\n"
	             "\t--http-port=$1\t\tPort for http to listen on.\n"
	             "\t--game-port=$1\t\tPort for game server to listen on.\n"
	             "\t--status-port=$1\t\tPort for status server to listen on.\n"
	             "\t--ready-file=$1\t\tWrite runtime ports and PID to a JSON file.\n"
	             "\t--pid-file=$1\t\tWrite the server PID to a file.\n"
	             "\t--version\t\t\tPrint server version.\n"
	             "\t--help\t\t\t\tShow this help.\n";
}

bool argumentsHandler(const std::vector<std::string_view>& args)
{
	for (const auto& arg : args) {
		if (arg == "--help") {
			printUsage();
			return false;
		}
		if (arg == "--version") {
			printServerVersion();
			return false;
		}
		if (arg == "--offline") {
			ConfigManager::setOfflineModeForced(true);
			continue;
		}
		if (arg == "--allow-any-map") {
			ConfigManager::setBoolean(ConfigManager::ALLOW_UNSUPPORTED_MAP_VERSIONS, true);
			continue;
		}

		auto tmp = explodeString(arg, "=");
		if (tmp.size() < 2) {
			continue;
		}

		if (tmp[0] == "--config") {
			ConfigManager::setString(ConfigManager::CONFIG_FILE, tmp[1]);
		} else if (tmp[0] == "--ip") {
			ConfigManager::setString(ConfigManager::IP, tmp[1]);
		} else if (tmp[0] == "--http-port") {
			ConfigManager::setNumber(ConfigManager::HTTP_PORT, std::stoi(tmp[1].data()));
		} else if (tmp[0] == "--game-port") {
			ConfigManager::setNumber(ConfigManager::GAME_PORT, std::stoi(tmp[1].data()));
		} else if (tmp[0] == "--status-port") {
			ConfigManager::setNumber(ConfigManager::STATUS_PORT, std::stoi(tmp[1].data()));
		} else if (tmp[0] == "--ready-file") {
			Offline::setReadyFile(std::string{tmp[1]});
		} else if (tmp[0] == "--pid-file") {
			Offline::setPidFile(std::string{tmp[1]});
		}
	}

	return true;
}

} // namespace

int main(int argc, const char** argv)
{
	std::vector<std::string_view> args(argv, argv + argc);
	if (!argumentsHandler(args)) {
		return 1;
	}

	startServer();
	return 0;
}
