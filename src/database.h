// Copyright 2023 The Forgotten Server Authors. All rights reserved.
// Use of this source code is governed by the GPL-2.0 License that can be found in the LICENSE file.

#ifndef FS_DATABASE_H
#define FS_DATABASE_H

#include "database_backend.h"

class Database
{
public:
	Database();
	~Database();

	// non-copyable
	Database(const Database&) = delete;
	Database& operator=(const Database&) = delete;

	static Database& getInstance()
	{
		static Database instance;
		return instance;
	}

	bool connect();
	bool executeQuery(const std::string& query);
	DBResult_ptr storeQuery(std::string_view query);

	std::string escapeString(std::string_view s) const { return backend->escapeText(s); }
	std::string escapeBlob(const char* s, uint32_t length) const { return backend->escapeBlob(s, length); }
	std::string escapeBlob(std::string_view s) const
	{
		return backend->escapeBlob(s.data(), static_cast<uint32_t>(s.size()));
	}

	uint64_t getLastInsertId() const { return backend->getLastInsertId(); }
	std::string getClientVersion() const { return backend->getClientVersion(); }
	uint64_t getMaxPacketSize() const { return maxPacketSize; }
	DatabaseType getType() const { return backend->getType(); }
	bool isSQLite() const { return getType() == DatabaseType::SQLite; }

private:
	bool beginTransaction();
	bool rollback();
	bool commit();

	std::unique_ptr<DatabaseBackend> backend;
	std::recursive_mutex databaseLock;
	uint64_t maxPacketSize = 1048576;
	// Do not retry queries if we are in the middle of a transaction
	bool retryQueries = true;

	friend class DBTransaction;
};

class DBInsert
{
public:
	explicit DBInsert(std::string query);
	bool addRow(const std::string& row);
	bool addRow(std::ostringstream& row);
	bool execute();

private:
	std::string query;
	std::string values;
	size_t length;
};

class DBTransaction
{
public:
	constexpr DBTransaction() = default;

	~DBTransaction()
	{
		if (state == STATE_START) {
			Database::getInstance().rollback();
		}
	}

	// non-copyable
	DBTransaction(const DBTransaction&) = delete;
	DBTransaction& operator=(const DBTransaction&) = delete;

	bool begin()
	{
		state = STATE_START;
		return Database::getInstance().beginTransaction();
	}

	bool commit()
	{
		if (state != STATE_START) {
			return false;
		}

		state = STATE_COMMIT;
		return Database::getInstance().commit();
	}

private:
	enum TransactionStates_t
	{
		STATE_NO_START,
		STATE_START,
		STATE_COMMIT,
	};

	TransactionStates_t state = STATE_NO_START;
};

#endif // FS_DATABASE_H
