<?php
/**
 * Plugin Name: Center-AO - hero: foto colada na base do banner
 * Description: A camada da foto (Slider Revolution 7, modulo bannerHomeBlue) fica 11px acima da base do slide.
 *              Fixa a camada na base com CSS, valido em qualquer largura (o slider escala a altura do slide).
 */
if (!defined('ABSPATH')) {
    exit;
}

add_action('wp_head', static function () {
    if (!is_front_page()) {
        return;
    }
    echo '<style id="centerao-hero-fix">'
        . '#bannerHomeBlue-1-0{top:auto!important;bottom:0!important}'
        . '</style>' . "\n";
}, 99);
