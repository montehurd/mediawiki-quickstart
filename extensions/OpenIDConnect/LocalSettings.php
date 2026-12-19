<?php

wfLoadExtension( 'OpenIDConnect' );
$wgPluggableAuth_Config = [
  "Keycloak" => [
    'plugin' => 'OpenIDConnect',
    'data' => [
      'providerURL' => 'http://' . $_SERVER['HOST_IP'] . ':8888/realms/test',
      'clientID' => 'wiki',
      // The secret that setup.keycloak.sh gives Keycloak's 'wiki' client
      'clientsecret' => 'quickstart-test-secret'
    ]
  ]
];
