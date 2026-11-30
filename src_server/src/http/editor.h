#pragma once

#include <boost/beast/http/status.hpp>
#include <boost/json/value.hpp>

namespace tfs::http {

// Requests from the map editor that launched this offline server; every one
// carries the server's ready token. See session/README.md ("Editor link").
std::pair<boost::beast::http::status, boost::json::value> handle_editor_start_position(const boost::json::object& body);
std::pair<boost::beast::http::status, boost::json::value> handle_editor_map_patch(const boost::json::object& body);

} // namespace tfs::http
