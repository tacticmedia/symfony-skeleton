<?php

/**
 * Returns the importmap for this application.
 *
 * - "path" is a path inside the asset mapper system. Use the
 *     "debug:asset-map" command to see the full list of paths.
 *
 * - "entrypoint" (JavaScript only) set to true for any module that will
 *     be used as an "entrypoint" (and passed to the importmap() Twig function).
 *
 * The "importmap:require" command can be used to add new entries to this file.
 *
 * @return array<string, array{    // Import name as key, description of the imported file as value
 *     path: string,               // Logical, relative or absolute path to the file
 *     type?: 'js'|'css'|'json',   // Type of the file, defaults to 'js'
 *     entrypoint?: bool,          // Whether the file is an entrypoint, for 'js' only
 * }|array{
 *     version: string,            // Version of the remote package
 *     package_specifier?: string, // Remote "package-name/path" specifier, defaults to the import name
 *     type?: 'js'|'css'|'json',
 *     entrypoint?: bool,
 *     esm?: bool,                 // Whether jsDelivr's ESM build is used, defaults to true
 * }>
 */
return [
    '@fullstory/browser' => ['version' => '2.1.2'],
    '@fullstory/snippet' => ['version' => '2.1.0'],
    '@hotwired/stimulus' => ['version' => '3.2.2'],
    '@hotwired/turbo' => ['version' => '8.0.23'],
    '@sentry-internal/tracing' => ['version' => '7.114.0'],
    '@sentry/browser' => ['version' => '11.21.0'],
    '@sentry/browser-utils' => ['version' => '11.21.0'],
    '@sentry/conventions/attributes' => ['version' => '0.37.0'],
    '@sentry/conventions/metrics' => ['version' => '0.37.0'],
    '@sentry/conventions/op' => ['version' => '0.37.0'],
    '@sentry/core' => ['version' => '11.21.0'],
    '@sentry/core/browser' => ['version' => '11.21.0'],
    '@sentry/feedback' => ['version' => '11.21.0'],
    '@sentry/integrations' => ['version' => '7.114.0'],
    '@sentry/replay' => ['version' => '11.21.0'],
    '@sentry/replay-canvas' => ['version' => '11.21.0'],
    '@sentry/tracing' => ['version' => '7.120.4'],
    '@sentry/utils' => ['version' => '8.55.2'],
    '@symfony/stimulus-bundle' => ['path' => './vendor/symfony/stimulus-bundle/assets/dist/loader.js'],
    'app' => ['path' => './assets/app.js', 'entrypoint' => true],
    'localforage' => ['version' => '1.10.0'],
    'web-vitals' => ['version' => '6.2.3'],
];
