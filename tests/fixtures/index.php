<?php
header('Content-Type: application/json');
header('Access-Control-Allow-Origin: https://upstream.invalid');
echo json_encode([
    'script_filename' => $_SERVER['SCRIPT_FILENAME'] ?? null,
    'script_name' => $_SERVER['SCRIPT_NAME'] ?? null,
    'path_info' => $_SERVER['PATH_INFO'] ?? null,
    'request_uri' => $_SERVER['REQUEST_URI'] ?? null,
    'query_string' => $_SERVER['QUERY_STRING'] ?? null,
]);
