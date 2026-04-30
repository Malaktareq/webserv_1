// #ifndef ERRORHANDLER_HPP
// #define ERRORHANDLER_HPP
//
// #include <string>
// #include "AHandler.hpp"
//
// class ErrorHandler : public AHandler
// {
// public:
//     ErrorHandler(HttpRequest& req, LocationConfig& loc,
//                  ServerConfig& cfg, int code);
//
//     void handle(HttpResponse& res);
//
// private:
//     int _code;
//
//     std::string defaultPage(int code);
//     std::string loadPage(const std::string& path);
// };
//
// #endif
