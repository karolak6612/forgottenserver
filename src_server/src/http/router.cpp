#include "router.h"

#include "cacheinfo.h"
#include "editor.h"
#include "error.h"
#include "login.h"

#include <boost/json/monotonic_resource.hpp>
#include <boost/json/parse.hpp>
#include <boost/json/serialize.hpp>

namespace beast = boost::beast;
namespace json = boost::json;

namespace {

auto router(std::string_view type, const json::object& body, std::string_view ip)
{
	using namespace tfs::http;

	if (type == "cacheinfo") {
		return handle_cacheinfo(body, ip);
	}
	if (type == "login") {
		return handle_login(body, ip);
	}
	if (type == "editor_start_position") {
		return handle_editor_start_position(body);
	}
	if (type == "editor_map_patch") {
		return handle_editor_map_patch(body);
	}

	return make_error_response();
}

} // namespace

beast::http::message_generator tfs::http::handle_request(const beast::http::request<beast::http::string_body>& req,
                                                         std::string_view ip)
{
	auto&& [status, responseBody] = [&req, ip]() {
		// Per request: a monotonic resource only frees on destruction, and editor
		// map patches send up to a megabyte several times a second. The response
		// is built in the default resource, so it outlives this one.
		json::monotonic_resource mr;
		boost::system::error_code ec;
		auto requestBody = json::parse(req.body(), ec, &mr);
		if (ec || !requestBody.is_object()) {
			return make_error_response({.code = 2, .message = "Invalid request body."});
		}

		const auto& requestBodyObj = requestBody.get_object();
		auto typeField = requestBodyObj.if_contains("type");
		if (!typeField || !typeField->is_string()) {
			return make_error_response({.code = 2, .message = "Invalid request type."});
		}

		return router(typeField->get_string(), requestBodyObj, ip);
	}();

	beast::http::response<beast::http::string_body> res{status, req.version()};
	res.body() = json::serialize(responseBody);
	res.keep_alive(req.keep_alive());
	res.prepare_payload();
	return res;
}
