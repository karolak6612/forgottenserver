// Copyright 2023 The Forgotten Server Authors. All rights reserved.
// Use of this source code is governed by the GPL-2.0 License that can be found in the LICENSE file.

#include "otpch.h"

#include "database.h"

#include "configmanager.h"

#include <mysql/errmsg.h>
#include <mysql/mysql.h>

namespace tfs::detail {

struct MysqlDeleter
{
	void operator()(MYSQL* handle) const { mysql_close(handle); }
	void operator()(MYSQL_RES* handle) const { mysql_free_result(handle); }
};

using Mysql_ptr = std::unique_ptr<MYSQL, MysqlDeleter>;
using MysqlResult_ptr = std::unique_ptr<MYSQL_RES, MysqlDeleter>;

} // namespace tfs::detail

namespace {

using tfs::detail::Mysql_ptr;
using tfs::detail::MysqlResult_ptr;

Mysql_ptr connectToDatabase(const bool retryIfError)
{
	bool isFirstAttemptToConnect = true;

retry:
	if (!isFirstAttemptToConnect) {
		std::this_thread::sleep_for(std::chrono::seconds(1));
	}
	isFirstAttemptToConnect = false;

// MariaDB requires explicit SSL settings to avoid the following error:
// "SSL is required, but the server does not support it"
// For more details see issue #4954 ( https://github.com/otland/forgottenserver/issues/4954 )
#ifdef MARIADB_VERSION_ID
	// this needs to be above "goto" otherwise it won't build
	bool ssl_enforce = false;
	bool ssl_verify = false;
#endif

	Mysql_ptr handle{mysql_init(nullptr)};
	if (!handle) {
		std::cout << std::endl << "Failed to initialize MySQL connection handle." << std::endl;
		goto error;
	}

// MariaDB explicit SSL settings continued
#ifdef MARIADB_VERSION_ID
	mysql_options(handle.get(), MYSQL_OPT_SSL_ENFORCE, &ssl_enforce);
	mysql_options(handle.get(), MYSQL_OPT_SSL_VERIFY_SERVER_CERT, &ssl_verify);
	mysql_ssl_set(handle.get(), nullptr, nullptr, nullptr, nullptr, nullptr);
#endif

	// connects to database
	if (!mysql_real_connect(handle.get(), getString(ConfigManager::MYSQL_HOST).c_str(),
	                        getString(ConfigManager::MYSQL_USER).c_str(), getString(ConfigManager::MYSQL_PASS).c_str(),
	                        getString(ConfigManager::MYSQL_DB).c_str(), getNumber(ConfigManager::SQL_PORT),
	                        getString(ConfigManager::MYSQL_SOCK).c_str(), 0)) {
		std::cout << std::endl << "MySQL Error Message: " << mysql_error(handle.get()) << std::endl;
		goto error;
	}
	return handle;

error:
	if (retryIfError) {
		goto retry;
	}
	return nullptr;
}

bool isLostConnectionError(const unsigned error)
{
	return error == CR_SERVER_LOST || error == CR_SERVER_GONE_ERROR || error == CR_CONN_HOST_ERROR ||
	       error == 1053 /*ER_SERVER_SHUTDOWN*/ || error == CR_CONNECTION_ERROR;
}

bool executeQuery(Mysql_ptr& handle, std::string_view query, const bool retryIfLostConnection)
{
	while (mysql_real_query(handle.get(), query.data(), query.length()) != 0) {
		std::cout << "[Error - mysql_real_query] Query: " << query.substr(0, 256) << std::endl
		          << "Message: " << mysql_error(handle.get()) << std::endl;
		const unsigned error = mysql_errno(handle.get());
		if (!isLostConnectionError(error) || !retryIfLostConnection) {
			return false;
		}
		handle = connectToDatabase(true);
	}
	return true;
}

class MySQLResult final : public DBResult
{
public:
	explicit MySQLResult(MysqlResult_ptr&& res) : handle{std::move(res)}
	{
		size_t i = 0;
		MYSQL_FIELD* field = mysql_fetch_field(handle.get());
		while (field) {
			listNames[field->name] = i++;
			field = mysql_fetch_field(handle.get());
		}

		row = mysql_fetch_row(handle.get());
	}

	std::string_view getString(std::string_view column) const override
	{
		auto it = listNames.find(column);
		if (it == listNames.end()) {
			std::cout << "[Error - DBResult::getString] Column '" << column << "' does not exist in result set."
			          << std::endl;
			return {};
		}

		if (!row || !row[it->second]) {
			return {};
		}

		auto size = mysql_fetch_lengths(handle.get())[it->second];
		return {row[it->second], size};
	}

	bool hasNext() const override { return row != nullptr; }

	bool next() override
	{
		row = mysql_fetch_row(handle.get());
		return row != nullptr;
	}

private:
	MysqlResult_ptr handle;
	MYSQL_ROW row = nullptr;
	std::map<std::string_view, size_t> listNames;
};

class MySQLBackend final : public DatabaseBackend
{
public:
	bool connect() override
	{
		auto newHandle = connectToDatabase(false);
		if (!newHandle) {
			return false;
		}

		handle = std::move(newHandle);
		DBResult_ptr result = storeQuery("SHOW VARIABLES LIKE 'max_allowed_packet'", true);
		if (result) {
			maxPacketSize = result->getNumber<uint64_t>("Value");
		}
		return true;
	}

	bool executeQuery(std::string_view query, bool retryIfLostConnection) override
	{
		auto success = ::executeQuery(handle, query, retryIfLostConnection);

		// executeQuery can be called with command that produces result (e.g. SELECT)
		// we have to store that result, even though we do not need it, otherwise handle will get blocked
		auto mysql_res = mysql_store_result(handle.get());
		mysql_free_result(mysql_res);

		return success;
	}

	DBResult_ptr storeQuery(std::string_view query, bool retryIfLostConnection) override
	{
	retry:
		if (!::executeQuery(handle, query, retryIfLostConnection) && !retryIfLostConnection) {
			return nullptr;
		}

		// we should call that every time as someone would call executeQuery('SELECT...')
		// as it is described in MySQL manual: "it doesn't hurt" :P
		MysqlResult_ptr res{mysql_store_result(handle.get())};
		if (!res) {
			std::cout << "[Error - mysql_store_result] Query: " << query << std::endl
			          << "Message: " << mysql_error(handle.get()) << std::endl;
			const unsigned error = mysql_errno(handle.get());
			if (!isLostConnectionError(error) || !retryIfLostConnection) {
				return nullptr;
			}
			goto retry;
		}

		auto result = std::make_shared<MySQLResult>(std::move(res));
		if (!result->hasNext()) {
			return nullptr;
		}
		return result;
	}

	std::string escapeText(std::string_view text) const override
	{
		return escapeBlob(text.data(), static_cast<uint32_t>(text.length()));
	}

	std::string escapeBlob(const char* s, uint32_t length) const override
	{
		// the worst case is 2n + 1
		size_t maxLength = (length * 2) + 1;

		std::string escaped;
		escaped.reserve(maxLength + 2);
		escaped.push_back('\'');

		if (length != 0) {
			char* output = new char[maxLength];
			mysql_real_escape_string(handle.get(), output, s, length);
			escaped.append(output);
			delete[] output;
		}

		escaped.push_back('\'');
		return escaped;
	}

	uint64_t getLastInsertId() const override { return static_cast<uint64_t>(mysql_insert_id(handle.get())); }
	std::string getClientVersion() const override { return mysql_get_client_info(); }
	uint64_t getMaxPacketSize() const override { return maxPacketSize; }

	bool beginTransaction() override { return executeQuery("START TRANSACTION", true); }
	bool rollback() override { return executeQuery("ROLLBACK", false); }
	bool commit() override { return executeQuery("COMMIT", false); }

	DatabaseType getType() const override { return DatabaseType::MySQL; }

private:
	Mysql_ptr handle = nullptr;
	uint64_t maxPacketSize = 1048576;
};

} // namespace

std::unique_ptr<DatabaseBackend> makeDatabaseBackend() { return std::make_unique<MySQLBackend>(); }
