<?php

wfLoadExtension( 'WikibaseRepository', "$IP/extensions/Wikibase/extension-repo.json" );
require_once "$IP/extensions/Wikibase/repo/ExampleSettings.php";

wfLoadExtension( 'WikibaseClient', "$IP/extensions/Wikibase/extension-client.json" );
require_once "$IP/extensions/Wikibase/client/ExampleSettings.php";

require_once "$IP/extensions/Wikibase/repo/config/Wikibase.ci.php";

// Wikibase's CI settings turn CirrusSearch indexing off unless Quibble reports
// OpenSearch. Here the search service is there whenever CirrusSearch is installed
$wgCirrusSearchDisableUpdate = false;
