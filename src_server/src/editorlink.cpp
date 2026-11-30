// Copyright 2023 The Forgotten Server Authors. All rights reserved.
// Use of this source code is governed by the GPL-2.0 License that can be found in the LICENSE file.

#include "otpch.h"

#include "editorlink.h"

#include "fileloader.h"
#include "game.h"
#include "housetile.h"
#include "iomap.h"

extern Game g_game;

namespace {

std::optional<Position> pendingStartPosition;

constexpr uint32_t ZONE_FLAGS = TILESTATE_PROTECTIONZONE | TILESTATE_NOPVPZONE | TILESTATE_PVPZONE | TILESTATE_NOLOGOUT;

struct TileNodeRef
{
	const OTB::Node* node;
	uint16_t baseX;
	uint16_t baseY;
	uint8_t z;
};

/* Index the tile nodes of a patch by position without creating any item: items
 * are created only after the old ones are gone, so a unique id that moves with
 * its tile is free again when the new item claims it. */
bool indexTiles(OTB::Loader& loader, const OTB::Node& mapData, std::map<Position, TileNodeRef>& tiles,
                std::string& error)
{
	for (const auto& area : mapData.children) {
		if (area.type != OTBM_TILE_AREA) {
			error = "A map patch carries tile areas only.";
			return false;
		}

		PropStream areaProps;
		OTBM_Destination_coords base;
		if (!loader.getProps(area, areaProps) || !areaProps.read(base)) {
			error = "Invalid tile area in the map patch.";
			return false;
		}

		for (const auto& tileNode : area.children) {
			PropStream tileProps;
			OTBM_Tile_coords coords;
			if (!loader.getProps(tileNode, tileProps) || !tileProps.read(coords)) {
				error = "Invalid tile in the map patch.";
				return false;
			}

			const Position position{static_cast<uint16_t>(base.x + coords.x), static_cast<uint16_t>(base.y + coords.y),
			                        base.z};
			tiles.insert_or_assign(position, TileNodeRef{&tileNode, base.x, base.y, base.z});
		}
	}
	return true;
}

/* Removes the map items of a tile; creatures stay. Returns the ids of the items
 * that refuse removal (a depot locker, a bed in a house): they stay, and the
 * patch must not add a second one. Removed items are only released at the next
 * cleanup, so the pointers stay valid while a movement script runs; an item a
 * script already moved away is skipped. */
std::vector<uint16_t> clearItems(Tile& tile, EditorLink::PatchResult& result)
{
	std::vector<Item*> items;
	if (Item* ground = tile.getGround()) {
		items.push_back(ground);
	}
	if (const TileItemVector* list = tile.getItemList()) {
		items.insert(items.end(), list->begin(), list->end());
	}

	std::vector<uint16_t> kept;
	for (Item* item : items) {
		if (item->getParent() != &tile) {
			continue;
		}
		if (g_game.internalRemoveItem(item, -1, false, FLAG_NOLIMIT) != RETURNVALUE_NOERROR) {
			++result.keptItems;
			kept.push_back(item->getID());
		}
	}
	tile.resetFlag(ZONE_FLAGS);
	return kept;
}

// Puts the parsed items on the tile, except the counterparts of items that stayed.
void addItems(Tile& tile, OTBM_ParsedTile& parsed, std::vector<uint16_t>& kept)
{
	for (auto& owned : parsed.items) {
		Item* item = owned.get();
		if (item->isGroundTile() && tile.getGround()) {
			continue; // the old ground stayed; the owned pointer discards this one
		}
		if (const auto stayed = std::ranges::find(kept, item->getID()); stayed != kept.end()) {
			kept.erase(stayed);
			continue;
		}

		owned.release();
		tile.internalAddThing(item);
		item->startDecaying();
		item->setLoadedFromMap(true);
	}
	parsed.items.clear();
	tile.setFlag(parsed.flags);
}

Tile* createTile(const Position& position, const OTBM_ParsedTile& parsed)
{
	if (parsed.isHouseTile) {
		if (House* house = g_game.map.houses.getHouse(parsed.houseId)) {
			auto* tile = new HouseTile(position.x, position.y, position.z, house);
			house->addTile(tile);
			g_game.map.setTile(position, tile);
			return tile;
		}
		std::cout << "[Warning - EditorLink] House " << parsed.houseId << " does not exist; " << position
		          << " is added as a plain tile." << std::endl;
	}

	Tile* tile = new DynamicTile(position.x, position.y, position.z);
	g_game.map.setTile(position, tile);
	return tile;
}

void sendTileToSpectators(const Tile& tile, const Position& position)
{
	SpectatorVec spectators;
	g_game.map.getSpectators(spectators, position, true, true);
	for (Creature* spectator : spectators) {
		if (Player* player = spectator->getPlayer()) {
			player->sendUpdateTile(&tile, position);
		}
	}
}

} // namespace

namespace EditorLink {

void setStartPosition(const Position& position) { pendingStartPosition = position; }

std::optional<Position> takeStartPosition() { return std::exchange(pendingStartPosition, std::nullopt); }

PatchResult applyMapPatch(std::string otbm, const std::vector<Position>& positions)
{
	PatchResult result;

	try {
		OTB::Loader loader{OTB::Loader::FromMemory{}, std::move(otbm), OTB::Identifier{{'O', 'T', 'B', 'M'}}};
		const OTB::Node& root = loader.parseTree();
		if (root.children.size() != 1 || root.children[0].type != OTBM_MAP_DATA) {
			result.error = "The map patch has no map data node.";
			return result;
		}

		std::map<Position, TileNodeRef> tiles;
		if (!indexTiles(loader, root.children[0], tiles, result.error)) {
			return result;
		}

		/* Every listed position is cleared before any new item is created: a
		 * unique id that moves from one changed tile to another is released by
		 * the removal (Item::onRemoved) and is free when the new item claims it. */
		struct Change
		{
			Position position;
			Tile* tile;
			std::vector<uint16_t> kept;
		};
		std::vector<Change> changes;
		changes.reserve(positions.size());
		// A position listed twice would be cleared and filled twice (and a new
		// tile created twice); each one is handled once.
		std::set<Position> seen;
		for (const Position& position : positions) {
			if (!seen.insert(position).second) {
				continue;
			}
			Tile* tile = g_game.map.getTile(position);
			changes.push_back({position, tile, tile ? clearItems(*tile, result) : std::vector<uint16_t>{}});
		}

		IOMap reader;
		OTBM_ParsedTile parsed;
		for (Change& change : changes) {
			const auto source = tiles.find(change.position);
			if (source != tiles.end()) {
				const TileNodeRef& ref = source->second;
				if (reader.readTile(loader, *ref.node, ref.baseX, ref.baseY, ref.z, parsed)) {
					if (!change.tile) {
						change.tile = createTile(change.position, parsed);
					} else {
						const auto* houseTile = dynamic_cast<const HouseTile*>(change.tile);
						const uint32_t currentHouse = houseTile ? houseTile->getHouse()->getId() : 0;
						if (parsed.isHouseTile != (houseTile != nullptr) ||
						    (parsed.isHouseTile && currentHouse != parsed.houseId)) {
							std::cout << "[Warning - EditorLink] House changes are not applied live; "
							          << change.position << " keeps its current house." << std::endl;
						}
					}
					addItems(*change.tile, parsed, change.kept);
					++result.replaced;
				} else if (result.error.empty()) {
					// The other tiles still get their state; the first problem is reported.
					result.error = fmt::format("{:s} (at {:d}, {:d}, {:d})", reader.getLastErrorString(),
					                           change.position.x, change.position.y, change.position.z);
				}
			} else if (change.tile) {
				++result.cleared;
			}

			if (change.tile) {
				sendTileToSpectators(*change.tile, change.position);
			}
		}
	} catch (const OTB::InvalidOTBFormat& e) {
		result.error = e.what();
	}

	return result;
}

} // namespace EditorLink
