#include "../otpch.h"

#include "editor.h"

#include "../base64.h"
#include "../configmanager.h"
#include "../editorlink.h"
#include "../game.h"
#include "../map.h"
#include "../tasks.h"
#include "error.h"

#include <future>

extern Game g_game;

namespace json = boost::json;
using boost::beast::http::status;

namespace {

// A patch the dispatcher has not run by then is reported as failed; it may still
// run later, so the task owns everything it touches. Shorter than the editor's
// own timeout, so the editor hears this answer; and short, because a shutdown
// joins this HTTP thread from the dispatcher while it waits here.
constexpr auto DISPATCHER_TIMEOUT = std::chrono::seconds(10);

std::optional<std::pair<status, json::value>> checkToken(const json::object& body)
{
	const std::string& readyToken = getString(ConfigManager::READY_TOKEN);
	if (!ConfigManager::isOffline() || readyToken.empty()) {
		return tfs::http::make_error_response(
		    {.code = 10, .message = "The editor link needs an offline server started with a ready token.",
		     .status = status::forbidden});
	}

	const auto* token = body.if_contains("token");
	if (!token || !token->is_string() || std::string_view{token->get_string()} != readyToken) {
		return tfs::http::make_error_response(
		    {.code = 11, .message = "Wrong editor token.", .status = status::forbidden});
	}
	return std::nullopt;
}

std::optional<Position> readPosition(const json::value& value)
{
	if (!value.is_array()) {
		return std::nullopt;
	}

	const auto& coords = value.get_array();
	if (coords.size() != 3 || !coords[0].is_int64() || !coords[1].is_int64() || !coords[2].is_int64()) {
		return std::nullopt;
	}

	const auto x = coords[0].get_int64();
	const auto y = coords[1].get_int64();
	const auto z = coords[2].get_int64();
	if (x < 0 || x > std::numeric_limits<uint16_t>::max() || y < 0 || y > std::numeric_limits<uint16_t>::max() ||
	    z < 0 || z >= MAP_MAX_LAYERS) {
		return std::nullopt;
	}
	return Position{static_cast<uint16_t>(x), static_cast<uint16_t>(y), static_cast<uint8_t>(z)};
}

template <typename Result>
std::optional<Result> runOnDispatcher(std::function<Result()> work)
{
	// A shutting-down game must not be patched. A dispatcher that already stopped
	// drops the task, which breaks the promise: handled below.
	if (g_game.getGameState() == GAME_STATE_SHUTDOWN) {
		return std::nullopt;
	}

	auto promise = std::make_shared<std::promise<Result>>();
	auto future = promise->get_future();
	g_dispatcher.addTask([promise, work = std::move(work)]() {
		try {
			promise->set_value(work());
		} catch (...) {
			promise->set_exception(std::current_exception());
		}
	});

	if (future.wait_for(DISPATCHER_TIMEOUT) != std::future_status::ready) {
		return std::nullopt;
	}
	try {
		// A dropped task leaves a broken promise; a failed one its exception.
		return future.get();
	} catch (const std::exception& e) {
		std::cout << "[Warning - EditorLink] " << e.what() << std::endl;
		return std::nullopt;
	}
}

} // namespace

std::pair<status, json::value> tfs::http::handle_editor_start_position(const json::object& body)
{
	if (auto denied = checkToken(body)) {
		return *denied;
	}

	const auto* positionField = body.if_contains("position");
	const auto position = positionField ? readPosition(*positionField) : std::nullopt;
	if (!position) {
		return make_error_response({.code = 12, .message = "position must be [x, y, z]."});
	}

	const auto done = runOnDispatcher<bool>([position = *position]() {
		EditorLink::setStartPosition(position);
		return true;
	});
	if (!done) {
		return make_error_response({.code = 13, .message = "The game did not answer in time."});
	}
	return {status::ok, {{"ok", true}}};
}

std::pair<status, json::value> tfs::http::handle_editor_map_patch(const json::object& body)
{
	if (auto denied = checkToken(body)) {
		return *denied;
	}

	const auto* positionsField = body.if_contains("positions");
	const auto* otbmField = body.if_contains("otbm");
	if (!positionsField || !positionsField->is_array() || !otbmField || !otbmField->is_string()) {
		return make_error_response({.code = 12, .message = "A map patch needs positions and otbm."});
	}

	std::vector<Position> positions;
	positions.reserve(positionsField->get_array().size());
	for (const auto& value : positionsField->get_array()) {
		const auto position = readPosition(value);
		if (!position) {
			return make_error_response({.code = 12, .message = "Every position must be [x, y, z]."});
		}
		positions.push_back(*position);
	}

	std::string otbm = tfs::base64::decode(std::string_view{otbmField->get_string()});

	const auto result = runOnDispatcher<EditorLink::PatchResult>(
	    [otbm = std::move(otbm), positions = std::move(positions)]() mutable {
		    return EditorLink::applyMapPatch(std::move(otbm), positions);
	    });
	if (!result) {
		return make_error_response({.code = 13, .message = "The game did not apply the patch in time."});
	}

	json::object response{
	    {"replaced", result->replaced},
	    {"cleared", result->cleared},
	    {"keptItems", result->keptItems},
	};
	if (!result->error.empty()) {
		response["error"] = result->error;
		return {status::unprocessable_entity, std::move(response)};
	}
	return {status::ok, std::move(response)};
}
