// Copyright 2023 The Forgotten Server Authors. All rights reserved.
// Use of this source code is governed by the GPL-2.0 License that can be found in the LICENSE file.

#ifndef FS_LAUNCHSESSION_H
#define FS_LAUNCHSESSION_H

#include <string>

namespace Session {

// Schema accepted by load(); see launch/README.md for the full contract.
inline constexpr auto SCHEMA = "otlocal.session/1";

/* Apply a launch session file to the configuration.
 *
 * Only the "server" half of the session is read here; "client" and "launch"
 * belong to whoever starts the client. Relative paths are resolved against the
 * session file's own directory, so an editor can write a session next to the
 * files it refers to.
 *
 * Returns false (and explains why on stdout) if the file is missing, is not
 * valid JSON, or carries an unknown schema.
 */
bool load(const std::string& path);

/* Check every launcher-supplied path up front.
 *
 * Without this a bad path surfaces deep inside a parser - a missing .otbm
 * aborts the process instead of reporting a startup error - and a launcher
 * polling the ready file would wait for its timeout with nothing to show.
 *
 * Returns false and fills `error` with every problem found. */
bool validatePaths(std::string& error);

} // namespace Session

#endif // FS_LAUNCHSESSION_H
