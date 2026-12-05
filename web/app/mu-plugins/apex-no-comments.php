<?php

/**
 * Comments and trackbacks are off everywhere.
 *
 * The public comment form only ever brought spam. These filters override each
 * post's own discussion settings, so nothing in the dashboard turns them back
 * on. Existing comments stay in the database but are no longer shown.
 */

// Closed on every post, which also blocks wp-comments-post.php, the REST API
// comments endpoint and wp-trackback.php.
add_filter('comments_open', '__return_false', 20);
add_filter('pings_open', '__return_false', 20);

// Hide existing comments on the front end; the theme shows the comments
// section only when comments are open or a post has some.
add_filter('comments_array', fn() => [], 20);
add_filter('get_comments_number', fn($count) => is_admin() ? $count : 0, 20);

// No comment feeds, and no link to them in the page head.
add_filter('feed_links_show_comments_feed', '__return_false');
foreach (['do_feed_rss2', 'do_feed_atom'] as $feed_action) {
    add_action($feed_action, function ($is_comment_feed) {
        if ($is_comment_feed) {
            wp_die(esc_html__('Comments are turned off on this site.', 'apex'), '', ['response' => 404]);
        }
    }, 1);
}

// Remove comments from the editor and the admin.
add_action('init', function () {
    foreach (get_post_types_by_support('comments') as $type) {
        remove_post_type_support($type, 'comments');
        remove_post_type_support($type, 'trackbacks');
    }
}, 100);

add_action('admin_menu', function () {
    remove_menu_page('edit-comments.php');
    remove_submenu_page('options-general.php', 'options-discussion.php');
});

add_action('admin_bar_menu', fn(WP_Admin_Bar $bar) => $bar->remove_node('comments'), 100);

add_action('wp_dashboard_setup', function () {
    remove_meta_box('dashboard_recent_comments', 'dashboard', 'normal');
});
