// Copyright 2023 The Forgotten Server Authors. All rights reserved.
// Use of this source code is governed by the GPL-2.0 License that can be found in the LICENSE file.

#ifndef FS_EDITORLINK_H
#define FS_EDITORLINK_H

#include "position.h"

/* A map editor that started this offline server (launcher-driven, with a ready
 * token) can steer the running world: where the next login appears, and live
 * map patches that replace tiles while players walk on them. The HTTP side is
 * src/http/editor.cpp; see session/README.md for the contract. */
namespace EditorLink {

// Dispatcher only. The next character to log in appears here instead of at its
// saved position; consumed by that login.
void setStartPosition(const Position& position);
std::optional<Position> takeStartPosition();

struct PatchResult
{
	uint32_t replaced = 0;
	uint32_t cleared = 0;
	// map items that refused to be removed (e.g. a container a player has open)
	uint32_t keptItems = 0;
	std::string error;
};

/* Dispatcher only. otbm is an OTBM tree (identifier included) whose tile areas
 * carry the new state of changed tiles; positions lists every changed position.
 * A position without a tile in the tree is cleared. Creatures stay where they
 * are; house membership of an existing tile is kept; an item that refuses
 * removal (depot locker, house bed) stays and is not added a second time. A tile
 * that cannot be read is left cleared and reported in error; the others apply. */
PatchResult applyMapPatch(std::string otbm, const std::vector<Position>& positions);

} // namespace EditorLink

#endif // FS_EDITORLINK_H
