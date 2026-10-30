// Copyright 2023 The Forgotten Server Authors. All rights reserved.
// Use of this source code is governed by the GPL-2.0 License that can be found in the LICENSE file.

#include "otpch.h"

#include "database.h"

#include "configmanager.h"
#include "tools.h"

#include <boost/asio/ip/address.hpp>
#include <sqlite3.h>

#include <cstring>
#include <filesystem>

namespace {

std::string toHex(std::string_view value)
{
	static constexpr char digits[] = "0123456789abcdef";

	std::string out;
	out.reserve(value.size() * 2);
	for (unsigned char c : value) {
		out.push_back(digits[c >> 4]);
		out.push_back(digits[c & 0x0F]);
	}
	return out;
}

bool fromHex(std::string_view value, std::string& out)
{
	if (value.size() % 2 != 0) {
		return false;
	}

	out.clear();
	out.reserve(value.size() / 2);
	auto nibble = [](char c) -> int {
		if (c >= '0' && c <= '9') {
			return c - '0';
		}
		if (c >= 'a' && c <= 'f') {
			return c - 'a' + 10;
		}
		if (c >= 'A' && c <= 'F') {
			return c - 'A' + 10;
		}
		return -1;
	};

	for (size_t i = 0; i < value.size(); i += 2) {
		const int high = nibble(value[i]);
		const int low = nibble(value[i + 1]);
		if (high < 0 || low < 0) {
			return false;
		}
		out.push_back(static_cast<char>((high << 4) | low));
	}
	return true;
}

void sqliteInet6Aton(sqlite3_context* context, int, sqlite3_value** values)
{
	if (sqlite3_value_type(values[0]) == SQLITE_NULL) {
		sqlite3_result_null(context);
		return;
	}

	const auto* text = reinterpret_cast<const char*>(sqlite3_value_text(values[0]));
	if (!text) {
		sqlite3_result_null(context);
		return;
	}

	boost::system::error_code ec;
	auto address = boost::asio::ip::make_address(text, ec);
	if (ec) {
		sqlite3_result_null(context);
		return;
	}

	if (address.is_v6()) {
		const auto bytes = address.to_v6().to_bytes();
		sqlite3_result_blob(context, bytes.data(), static_cast<int>(bytes.size()), SQLITE_TRANSIENT);
	} else {
		const auto bytes = address.to_v4().to_bytes();
		sqlite3_result_blob(context, bytes.data(), static_cast<int>(bytes.size()), SQLITE_TRANSIENT);
	}
}

void sqliteInet6Ntoa(sqlite3_context* context, int, sqlite3_value** values)
{
	if (sqlite3_value_type(values[0]) == SQLITE_NULL) {
		sqlite3_result_null(context);
		return;
	}

	const void* blob = sqlite3_value_blob(values[0]);
	const int size = sqlite3_value_bytes(values[0]);
	if (!blob || (size != 4 && size != 16)) {
		sqlite3_result_null(context);
		return;
	}

	std::string text;
	if (size == 4) {
		boost::asio::ip::address_v4::bytes_type bytes;
		std::memcpy(bytes.data(), blob, bytes.size());
		text = boost::asio::ip::address_v4(bytes).to_string();
	} else {
		boost::asio::ip::address_v6::bytes_type bytes;
		std::memcpy(bytes.data(), blob, bytes.size());
		text = boost::asio::ip::address_v6(bytes).to_string();
	}

	sqlite3_result_text(context, text.c_str(), static_cast<int>(text.size()), SQLITE_TRANSIENT);
}

void sqliteUnhex(sqlite3_context* context, int, sqlite3_value** values)
{
	if (sqlite3_value_type(values[0]) == SQLITE_NULL) {
		sqlite3_result_null(context);
		return;
	}

	const auto* text = reinterpret_cast<const char*>(sqlite3_value_text(values[0]));
	const int length = sqlite3_value_bytes(values[0]);
	if (!text) {
		sqlite3_result_null(context);
		return;
	}

	std::string decoded;
	if (!fromHex({text, static_cast<size_t>(length)}, decoded)) {
		sqlite3_result_null(context);
		return;
	}

	sqlite3_result_blob(context, decoded.data(), static_cast<int>(decoded.size()), SQLITE_TRANSIENT);
}

void sqliteSha1(sqlite3_context* context, int, sqlite3_value** values)
{
	if (sqlite3_value_type(values[0]) == SQLITE_NULL) {
		sqlite3_result_null(context);
		return;
	}

	const auto* text = reinterpret_cast<const char*>(sqlite3_value_text(values[0]));
	const int length = sqlite3_value_bytes(values[0]);
	if (!text) {
		sqlite3_result_null(context);
		return;
	}

	const std::string digest = transformToSHA1({text, static_cast<size_t>(length)});
	const std::string hex = toHex(digest);
	sqlite3_result_text(context, hex.c_str(), static_cast<int>(hex.size()), SQLITE_TRANSIENT);
}

class SQLiteResult final : public DBResult
{
public:
	explicit SQLiteResult(sqlite3_stmt* statement) : handle{statement}
	{
		const int columns = sqlite3_column_count(handle);
		for (int i = 0; i < columns; ++i) {
			listNames[sqlite3_column_name(handle, i)] = static_cast<size_t>(i);
		}
		advance();
	}

	~SQLiteResult() override
	{
		if (handle) {
			sqlite3_finalize(handle);
		}
	}

	std::string_view getString(std::string_view column) const override
	{
		auto it = listNames.find(column);
		if (it == listNames.end()) {
			std::cout << "[Error - DBResult::getString] Column '" << column << "' does not exist in result set."
			          << std::endl;
			return {};
		}

		if (!hasRow) {
			return {};
		}

		const auto* text = reinterpret_cast<const char*>(sqlite3_column_text(handle, static_cast<int>(it->second)));
		if (!text) {
			return {};
		}

		const int bytes = sqlite3_column_bytes(handle, static_cast<int>(it->second));
		return {text, static_cast<size_t>(bytes)};
	}

	bool hasNext() const override { return hasRow; }

	bool next() override { return advance(); }

private:
	bool advance()
	{
		const int result = sqlite3_step(handle);
		if (result == SQLITE_ROW) {
			hasRow = true;
			return true;
		}
		if (result != SQLITE_DONE) {
			std::cout << "[Error - SQLiteResult] " << sqlite3_errmsg(sqlite3_db_handle(handle)) << std::endl;
		}
		hasRow = false;
		return false;
	}

	sqlite3_stmt* handle = nullptr;
	std::map<std::string_view, size_t> listNames;
	bool hasRow = false;
};

class SQLiteBackend final : public DatabaseBackend
{
public:
	~SQLiteBackend() override
	{
		if (handle) {
			sqlite3_close(handle);
		}
	}

	bool connect() override
	{
		if (handle) {
			sqlite3_close(handle);
			handle = nullptr;
		}

		const auto& databasePath = getString(ConfigManager::SQLITE_DB);
		if (databasePath.empty()) {
			std::cout << "SQLite database path is empty." << std::endl;
			return false;
		}

		const auto parent = std::filesystem::path(databasePath).parent_path();
		if (!parent.empty()) {
			std::error_code ec;
			std::filesystem::create_directories(parent, ec);
			if (ec) {
				std::cout << "Failed to create SQLite directory '" << parent.string() << "': " << ec.message()
				          << std::endl;
				return false;
			}
		}

		const int result = sqlite3_open_v2(databasePath.c_str(), &handle,
		                                   SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX,
		                                   nullptr);
		if (result != SQLITE_OK) {
			std::cout << "SQLite Error Message: " << (handle ? sqlite3_errmsg(handle) : "unknown error")
			          << std::endl;
			if (handle) {
				sqlite3_close(handle);
				handle = nullptr;
			}
			return false;
		}

		sqlite3_busy_timeout(handle, 5000);
		sqlite3_extended_result_codes(handle, 1);

		if (!executeQuery("PRAGMA journal_mode=WAL", true) || !executeQuery("PRAGMA foreign_keys=ON", true)) {
			return false;
		}

		registerFunctions();
		return true;
	}

	bool executeQuery(std::string_view query, bool) override
	{
		std::string statement{query};
		char* error = nullptr;
		const int result = sqlite3_exec(handle, statement.c_str(), nullptr, nullptr, &error);
		if (result != SQLITE_OK) {
			std::cout << "[Error - sqlite3_exec] Query: " << query.substr(0, 256) << std::endl
			          << "Message: " << (error ? error : sqlite3_errmsg(handle)) << std::endl;
			sqlite3_free(error);
			return false;
		}
		return true;
	}

	DBResult_ptr storeQuery(std::string_view query, bool) override
	{
		sqlite3_stmt* statement = nullptr;
		std::string statementText{query};
		if (sqlite3_prepare_v2(handle, statementText.c_str(), static_cast<int>(statementText.size()), &statement,
		                       nullptr) != SQLITE_OK) {
			std::cout << "[Error - sqlite3_prepare_v2] Query: " << query.substr(0, 256) << std::endl
			          << "Message: " << sqlite3_errmsg(handle) << std::endl;
			return nullptr;
		}

		auto result = std::make_shared<SQLiteResult>(statement);
		if (!result->hasNext()) {
			return nullptr;
		}
		return result;
	}

	std::string escapeText(std::string_view text) const override
	{
		std::string escaped;
		escaped.reserve(text.size() + 2);
		escaped.push_back('\'');
		for (char c : text) {
			if (c == '\'') {
				escaped.push_back('\'');
			}
			escaped.push_back(c);
		}
		escaped.push_back('\'');
		return escaped;
	}

	std::string escapeBlob(const char* data, uint32_t length) const override
	{
		std::string escaped = "X'";
		escaped += toHex({data, length});
		escaped.push_back('\'');
		return escaped;
	}

	uint64_t getLastInsertId() const override { return static_cast<uint64_t>(sqlite3_last_insert_rowid(handle)); }
	std::string getClientVersion() const override { return sqlite3_libversion(); }
	uint64_t getMaxPacketSize() const override { return 16 * 1024 * 1024; }

	bool beginTransaction() override { return executeQuery("BEGIN IMMEDIATE", true); }
	bool rollback() override { return executeQuery("ROLLBACK", true); }
	bool commit() override { return executeQuery("COMMIT", true); }

	DatabaseType getType() const override { return DatabaseType::SQLite; }

private:
	void registerFunctions()
	{
		sqlite3_create_function(handle, "INET6_ATON", 1, SQLITE_UTF8 | SQLITE_DETERMINISTIC, nullptr,
		                        sqliteInet6Aton, nullptr, nullptr);
		sqlite3_create_function(handle, "INET6_NTOA", 1, SQLITE_UTF8 | SQLITE_DETERMINISTIC, nullptr,
		                        sqliteInet6Ntoa, nullptr, nullptr);
		sqlite3_create_function(handle, "UNHEX", 1, SQLITE_UTF8 | SQLITE_DETERMINISTIC, nullptr, sqliteUnhex,
		                        nullptr, nullptr);
		sqlite3_create_function(handle, "SHA1", 1, SQLITE_UTF8 | SQLITE_DETERMINISTIC, nullptr, sqliteSha1, nullptr,
		                        nullptr);
	}

	sqlite3* handle = nullptr;
};

} // namespace

std::unique_ptr<DatabaseBackend> makeDatabaseBackend() { return std::make_unique<SQLiteBackend>(); }
