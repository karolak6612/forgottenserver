// Copyright 2023 The Forgotten Server Authors. All rights reserved.
// Use of this source code is governed by the GPL-2.0 License that can be found in the LICENSE file.

#include "otpch.h"

#include "launchsession.h"

#include "configmanager.h"

#include <array>
#include <boost/json/parse.hpp>
#include <boost/json/value.hpp>
#include <filesystem>
#include <fstream>

namespace json = boost::json;

namespace {

std::filesystem::path sessionDir;

// Paths in a session may be relative to the session file itself.
std::string resolvePath(std::string_view value)
{
	std::filesystem::path path{value};
	if (path.is_absolute() || sessionDir.empty()) {
		return path.generic_string();
	}
	return (sessionDir / path).lexically_normal().generic_string();
}

const json::object* getObject(const json::object& parent, std::string_view key)
{
	const auto* value = parent.if_contains(key);
	return value && value->is_object() ? &value->get_object() : nullptr;
}

// Reads a string member, ignoring null and empty values so a session can carry
// explicit nulls for "use the server default".
bool readPath(const json::object& parent, std::string_view key, ConfigManager::string_config_t target)
{
	const auto* value = parent.if_contains(key);
	if (!value || !value->is_string()) {
		return false;
	}

	const auto text = std::string_view{value->get_string()};
	if (text.empty()) {
		return false;
	}

	ConfigManager::setString(target, resolvePath(text));
	return true;
}

bool readName(const json::object& parent, std::string_view key, ConfigManager::string_config_t target)
{
	const auto* value = parent.if_contains(key);
	if (!value || !value->is_string()) {
		return false;
	}

	const auto text = std::string_view{value->get_string()};
	if (text.empty()) {
		return false;
	}

	ConfigManager::setString(target, text);
	return true;
}

bool readPort(const json::object& parent, std::string_view key, ConfigManager::integer_config_t target)
{
	const auto* value = parent.if_contains(key);
	if (!value || !value->is_int64()) {
		return false;
	}

	const auto port = value->get_int64();
	if (port <= 0 || port > 65535) {
		std::cout << "[Warning - Session] Ignoring out-of-range port for '" << key << "': " << port << std::endl;
		return false;
	}

	ConfigManager::setNumber(target, static_cast<int32_t>(port));
	return true;
}

} // namespace

namespace Session {

bool validatePaths(std::string& error)
{
	struct Override
	{
		ConfigManager::string_config_t key;
		const char* flag;
	};

	static constexpr std::array<Override, 5> overrides{{
	    {ConfigManager::ITEMS_OTB_FILE, "--items-otb"},
	    {ConfigManager::ITEMS_XML_FILE, "--items-xml"},
	    {ConfigManager::MAP_FILE, "--map-file"},
	    {ConfigManager::SPAWN_FILE, "--spawn-file"},
	    {ConfigManager::HOUSE_FILE, "--house-file"},
	}};

	std::string problems;
	for (const auto& [key, flag] : overrides) {
		const std::string& path = getString(key);
		if (path.empty()) {
			continue;
		}

		std::error_code ec;
		if (!std::filesystem::is_regular_file(path, ec)) {
			if (!problems.empty()) {
				problems += "; ";
			}
			problems += fmt::format("{:s} is not a readable file: {:s}", flag, path);
		}
	}

	if (problems.empty()) {
		return true;
	}

	error = std::move(problems);
	return false;
}

bool load(const std::string& path)
{
	std::error_code ec;
	const auto absolute = std::filesystem::absolute(path, ec);
	const auto& file = ec ? std::filesystem::path{path} : absolute;

	std::ifstream in{file, std::ios::binary};
	if (!in.is_open()) {
		std::cout << "[Error - Session] Unable to open session file: " << file.generic_string() << std::endl;
		return false;
	}

	const std::string contents{std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>()};

	json::value parsed;
	try {
		parsed = json::parse(contents);
	} catch (const std::exception& e) {
		std::cout << "[Error - Session] " << file.generic_string() << " is not valid JSON: " << e.what() << std::endl;
		return false;
	}

	if (!parsed.is_object()) {
		std::cout << "[Error - Session] " << file.generic_string() << " must contain a JSON object." << std::endl;
		return false;
	}

	const auto& root = parsed.get_object();

	const auto* schema = root.if_contains("schema");
	if (!schema || !schema->is_string() || std::string_view{schema->get_string()} != SCHEMA) {
		std::cout << "[Error - Session] Unsupported session schema; expected \"" << SCHEMA << "\"." << std::endl;
		return false;
	}

	sessionDir = file.parent_path();
	ConfigManager::setString(ConfigManager::SESSION_FILE, file.generic_string());
	readName(root, "name", ConfigManager::SESSION_NAME);

	const auto* server = getObject(root, "server");
	if (!server) {
		std::cout << "[Warning - Session] No \"server\" section; using the datapack defaults." << std::endl;
		return true;
	}

	// A session-supplied config.lua has to be applied before ConfigManager::load().
	readPath(*server, "config", ConfigManager::CONFIG_FILE);

	readPath(*server, "itemsOtb", ConfigManager::ITEMS_OTB_FILE);
	readPath(*server, "itemsXml", ConfigManager::ITEMS_XML_FILE);
	readPath(*server, "map", ConfigManager::MAP_FILE);
	readPath(*server, "spawns", ConfigManager::SPAWN_FILE);
	readPath(*server, "houses", ConfigManager::HOUSE_FILE);
	/* Without a database of its own every session shares the datapack's
	 * data/offline.sqlite, so logging into a 1098 session resumes the character
	 * a 740 session saved - same position, same item ids - and the two worlds
	 * look mixed. The session's own folder is per-session by definition. */
	if (!readPath(*server, "database", ConfigManager::SQLITE_DB)) {
		std::string name;
		if (const auto* id = root.if_contains("id"); id && id->is_string()) {
			// A session id is a file name, but this one was handed to us.
			name = std::filesystem::path{std::string_view{id->get_string()}}.filename().generic_string();
		}
		if (name.empty() || name == "." || name == "..") {
			name = file.stem().generic_string();
		}

		ConfigManager::setString(ConfigManager::SQLITE_DB,
		                         (sessionDir / (name + ".sqlite")).lexically_normal().generic_string());
	}

	if (const auto* ports = getObject(*server, "ports")) {
		readPort(*ports, "game", ConfigManager::GAME_PORT);
		readPort(*ports, "status", ConfigManager::STATUS_PORT);
		readPort(*ports, "http", ConfigManager::HTTP_PORT);
	}

	std::cout << ">> Session loaded: " << file.generic_string() << std::endl;
	return true;
}

} // namespace Session
