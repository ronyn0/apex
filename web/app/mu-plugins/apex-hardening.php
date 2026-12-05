<?php

/**
 * Close the non-SSO ways into WordPress.
 *
 * Everyone logs in through Authentik SSO, so nothing needs XML-RPC or
 * application passwords. Both accept a user's local WordPress password and
 * are what automated tools use to post to a site.
 */

// XML-RPC: no methods at all (pingbacks included), and stop advertising it.
add_filter('xmlrpc_enabled', '__return_false');
add_filter('xmlrpc_methods', fn() => []);
remove_action('wp_head', 'rsd_link');
add_filter('wp_headers', function (array $headers) {
    unset($headers['X-Pingback']);

    return $headers;
});

// Application passwords (REST API / XML-RPC logins with a generated password).
add_filter('wp_is_application_passwords_available', '__return_false');

// Local passwords: nothing may log in with one, wherever it is submitted.
// SSO logins set the auth cookie directly and never pass through here.
remove_filter('authenticate', 'wp_authenticate_username_password', 20);
remove_filter('authenticate', 'wp_authenticate_email_password', 20);
add_filter('allow_password_reset', '__return_false');

/**
 * wp-login.php has no login form any more. Sign-in starts at
 * wp-login.php?force_redirect=1, which the OIDC plugin sends straight to
 * Authentik on `init`, before this runs. Everything else (expired sessions,
 * logged-out visits to wp-admin, lost-password and register links) goes to
 * the home page. SSO logins the plugin refuses get the 403 page.
 */
add_action('login_init', function () {
    $action = $_REQUEST['action'] ?? 'login';

    // Logout, password-protected posts and privacy-request confirmations
    // don't involve a login.
    if (in_array($action, ['logout', 'postpass', 'confirmaction'], true)) {
        return;
    }

    // Refusals get the 403 page: "unauthorized" is no mapped group, and the
    // link-* codes are an SSO login the plugin wouldn't link to an existing
    // account. Other errors (expired sessions, bad state) go home.
    $error  = is_string($_GET['login-error'] ?? null) ? $_GET['login-error'] : '';
    $denied = $error === 'unauthorized' || str_starts_with($error, 'link-');
    $target = $denied ? home_url('/error/403/') : home_url('/');

    wp_safe_redirect($target);
    exit;
}, 100);

// The "session expired" pop-up in wp-admin loads the login form in a frame.
// That form is gone, so let the next page load redirect instead.
remove_action('admin_enqueue_scripts', 'wp_auth_check_load');
