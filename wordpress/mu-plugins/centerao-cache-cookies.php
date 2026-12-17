<?php
/**
 * Plugin Name: Center AO - cookies compativeis com o cache de pagina
 * Description: O LearnPress envia Set-Cookie lp_session_guest em toda resposta anonima, e o nginx nao guarda em cache
 *              resposta com cookie. Remove SO esse cookie em GET anonimo, sem query string e fora de carrinho/checkout/conta.
 *              Quem ja tem o cookie (carrinho/sessao de visitante) continua sem cache no nginx (ver wp-microcache.conf).
 */
defined( 'ABSPATH' ) || exit;

add_action(
	'send_headers',
	static function () {
		if ( is_user_logged_in() || 'GET' !== ( $_SERVER['REQUEST_METHOD'] ?? '' ) || ! empty( $_SERVER['QUERY_STRING'] ) ) {
			return;
		}
		if ( ! empty( $_COOKIE['lp_session_guest'] ) ) {
			return;
		}
		$uri = $_SERVER['REQUEST_URI'] ?? '';
		if ( preg_match( '#^/(wp-admin|wp-login\.php|wp-json|cart|checkout|lp-checkout|minha-conta|my-account|finalizar|profile|area-do-aluno)(/|$)#i', $uri ) ) {
			return;
		}

		$others  = array();
		$removed = false;
		foreach ( headers_list() as $header ) {
			if ( 0 !== stripos( $header, 'Set-Cookie:' ) ) {
				continue;
			}
			if ( false !== stripos( $header, 'lp_session_guest=' ) ) {
				$removed = true;
			} else {
				$others[] = $header;
			}
		}
		if ( $removed ) {
			header_remove( 'Set-Cookie' );
			foreach ( $others as $header ) {
				header( $header, false );
			}
		}
	},
	99
);
