// Copyright 2023 The Forgotten Server Authors. All rights reserved.
// Use of this source code is governed by the GPL-2.0 License that can be found in the LICENSE file.

#ifndef FS_DATABASE_BACKEND_H
#define FS_DATABASE_BACKEND_H

#include "pugicast.h"

#include <cstdint>
#include <memory>
#include <string>
#include <string_view>

class DBResult
{
public:
	virtual ~DBResult() = default;

	// non-copyable
	DBResult(const DBResult&) = delete;
	DBResult& operator=(const DBResult&) = delete;

	virtual std::string_view getString(std::string_view column) const = 0;
	virtual bool hasNext() const = 0;
	virtual bool next() = 0;

	template <typename T>
	T getNumber(std::string_view column) const
	{
		auto value = getString(column);
		if (value.empty()) {
			return {};
		}

		std::string copy{value};
		return pugi::cast<T>(copy.c_str());
	}

protected:
	DBResult() = default;
};

using DBResult_ptr = std::shared_ptr<DBResult>;

enum class DatabaseType
{
	MySQL,
	SQLite,
};

class DatabaseBackend
{
public:
	virtual ~DatabaseBackend() = default;

	// non-copyable
	DatabaseBackend(const DatabaseBackend&) = delete;
	DatabaseBackend& operator=(const DatabaseBackend&) = delete;

	virtual bool connect() = 0;
	virtual bool executeQuery(std::string_view query, bool retryIfLostConnection) = 0;
	virtual DBResult_ptr storeQuery(std::string_view query, bool retryIfLostConnection) = 0;
	virtual std::string escapeText(std::string_view text) const = 0;
	virtual std::string escapeBlob(const char* data, uint32_t length) const = 0;
	virtual uint64_t getLastInsertId() const = 0;
	virtual std::string getClientVersion() const = 0;
	virtual uint64_t getMaxPacketSize() const = 0;
	virtual bool beginTransaction() = 0;
	virtual bool rollback() = 0;
	virtual bool commit() = 0;
	virtual DatabaseType getType() const = 0;

protected:
	DatabaseBackend() = default;
};

std::unique_ptr<DatabaseBackend> makeDatabaseBackend();

#endif // FS_DATABASE_BACKEND_H
