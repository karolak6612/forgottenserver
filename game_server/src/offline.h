// Copyright 2023 The Forgotten Server Authors. All rights reserved.
// Use of this source code is governed by the GPL-2.0 License that can be found in the LICENSE file.

#ifndef FS_OFFLINE_H
#define FS_OFFLINE_H

#include <cstdint>
#include <string>
#include <string_view>

namespace Offline {

inline constexpr int32_t SCHEMA_VERSION = 37;

bool initialize();
bool seed();

/* Report a successful startup: prints TFS_READY and, when a launcher asked for
 * one, writes the ready file a launcher polls. */
void writeReadyFile();

/* Report a failed startup through the same ready file, so a launcher fails fast
 * instead of waiting for its timeout. Safe to call before anything is loaded. */
void writeStartupFailure(std::string_view message);

/* When --parent-pid is set, shut the server down once that process is gone.
 * Covers a launcher that crashed without terminating its child. */
void startParentWatchdog();

void setReadyFile(std::string path);
void setPidFile(std::string path);

} // namespace Offline

#endif // FS_OFFLINE_H
