set(tests_SRC
    ${CMAKE_CURRENT_LIST_DIR}/test_base64.cpp
    ${CMAKE_CURRENT_LIST_DIR}/test_generate_token.cpp
    ${CMAKE_CURRENT_LIST_DIR}/test_matrixarea.cpp
    ${CMAKE_CURRENT_LIST_DIR}/test_rsa.cpp
    ${CMAKE_CURRENT_LIST_DIR}/test_sha1.cpp
    ${CMAKE_CURRENT_LIST_DIR}/test_xtea.cpp
    )

if (USE_SQLITE)
    list(APPEND tests_SRC
        ${CMAKE_CURRENT_LIST_DIR}/test_database_sqlite.cpp
        ${CMAKE_CURRENT_LIST_DIR}/test_offline.cpp
        )
endif()

foreach(test_src ${tests_SRC})
    get_filename_component(test_name ${test_src} NAME_WE)
    add_executable(${test_name} ${test_src})
    # Boost::json: the offline test parses the ready record it produces.
    target_link_libraries(${test_name} PRIVATE tfslib Boost::json Boost::unit_test_framework)
    target_compile_definitions(${test_name} PRIVATE TFS_SOURCE_DIR="${CMAKE_SOURCE_DIR}")

    add_test(NAME ${test_name} COMMAND ${test_name})
endforeach()
