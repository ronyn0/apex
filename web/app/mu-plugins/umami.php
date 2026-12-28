<?php

/**
 * Plugin Name: Umami Analytics
 * Description: Adds the Umami tracker in production for visitors who aren't logged in.
 */

defined('ABSPATH') || exit;

add_action('wp_head', function () {
    if (!defined('WP_ENV') || WP_ENV !== 'production') {
        return;
    }
    if (is_user_logged_in() || is_preview() || is_customize_preview()) {
        return;
    }
    if (!defined('UMAMI_SCRIPT_URL') || !defined('UMAMI_WEBSITE_ID')
        || UMAMI_SCRIPT_URL === '' || UMAMI_WEBSITE_ID === '') {
        return;
    }

    wp_print_script_tag([
        'src'             => esc_url(UMAMI_SCRIPT_URL),
        'defer'           => true,
        'data-host-url'   => 'https://stats.ronyn.cx',
        'data-website-id' => UMAMI_WEBSITE_ID,
        'data-domains'    => 'ronyn.cx',
    ]);
}, 20);
