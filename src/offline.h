// Copyright 2023 The Forgotten Server Authors. All rights reserved.
// Use of this source code is governed by the GPL-2.0 License that can be found in the LICENSE file.

#ifndef FS_OFFLINE_H
#define FS_OFFLINE_H

#include <cstdint>
#include <string>

namespace Offline {

inline constexpr int32_t SCHEMA_VERSION = 37;

bool initialize();
bool seed();
void writeReadyFile();

void setReadyFile(std::string path);
void setPidFile(std::string path);

} // namespace Offline

#endif // FS_OFFLINE_H
