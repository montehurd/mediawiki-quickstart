// Serves the built viewer and the run results it reads, using only Node built-ins
import http from 'node:http'
import fs from 'node:fs'
import fsp from 'node:fs/promises'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const port = Number( process.env.PORT || 8088 )
const resultsDir = process.env.RESULTS_PATH || '/results'
const resultsBase = path.normalize( resultsDir + path.sep )
const distDir = path.join( path.dirname( fileURLToPath( import.meta.url ) ), 'dist' )
const distBase = distDir + path.sep
const assetsBase = path.join( distDir, 'assets' ) + path.sep

const staticTypes = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.ico': 'image/x-icon',
  '.png': 'image/png'
}

// Sent with every response. A page may load from and send to this server only,
// and inline scripts don't run, so a log page can't run code or reach other sites.
// Inline styles stay allowed, since the log pages carry their colors that way
const securityHeaders = {
  'X-Content-Type-Options': 'nosniff',
  'Content-Security-Policy': [
    "default-src 'self'",
    "style-src 'self' 'unsafe-inline'",
    "object-src 'none'",
    "base-uri 'none'",
    "form-action 'none'",
    "frame-ancestors 'self'"
  ].join( '; ' )
}

const getHeadersForFile = ( filename ) => {
  const ext = path.extname( filename ).toLowerCase()
  const extensionHeaders = {
    '.html': { 'Content-Type': 'text/html' },
    '.yaml': { 'Content-Type': 'text/yaml' },
    '.yml': { 'Content-Type': 'text/yaml' },
    '.ansi': {
      'Content-Type': 'application/octet-stream',
      'Content-Disposition': `attachment; filename="${ filename }"`
    }
  }
  return extensionHeaders[ ext ] || { 'Content-Type': 'text/plain' }
}

const sendJson = ( res, status, body, headers = {} ) => {
  res.statusCode = status
  res.setHeader( 'Content-Type', 'application/json' )
  for ( const [ k, v ] of Object.entries( headers ) ) {
    res.setHeader( k, v )
  }
  res.end( JSON.stringify( body ) )
}

const streamFile = ( file, res ) => {
  const stream = fs.createReadStream( file )
  stream.on( 'error', ( err ) => {
    if ( res.headersSent ) {
      return res.destroy()
    }
    res.removeHeader( 'Content-Disposition' )
    res.removeHeader( 'Cache-Control' )
    if ( err.code === 'ENOENT' || err.code === 'EISDIR' ) {
      sendJson( res, 404, { error: 'Not found' } )
    } else {
      sendJson( res, 500, { error: 'Internal error' } )
    }
  } )
  stream.pipe( res )
}

const exists = async( p ) => {
  try {
    await fsp.access( p )
    return true
  } catch {
    return false
  }
}

const listRuns = async() => {
  const dirents = await fsp.readdir( resultsDir, { withFileTypes: true } )
  const runs = dirents
    .filter( ( d ) => d.isDirectory() && /^\d+$/.test( d.name ) )
    .map( ( d ) => d.name )
    .sort( ( a, b ) => b.localeCompare( a ) )

  const results = []
  for ( const ts of runs ) {
    const yamlRel = `${ ts }/run.yaml`
    if ( await exists( path.join( resultsDir, yamlRel ) ) ) {
      results.push( {
        filename: yamlRel,
        timestamp: ts,
        displayName: new Date( parseInt( ts, 10 ) * 1000 ).toUTCString(),
        files: [ yamlRel ]
      } )
    }
  }
  return results
}

// `url` is the request URL with the /api/results prefix removed
const serveResults = async( url, res ) => {
  if ( url === '/available' ) {
    return sendJson( res, 200, await listRuns(), {
      'Cache-Control': 'public, max-age=15, stale-while-revalidate=60'
    } )
  }

  const rel = url.slice( 1 ).split( '?' )[ 0 ]
  const candidate = path.join( resultsDir, rel )
  if ( !candidate.startsWith( resultsBase ) ) {
    return sendJson( res, 403, { error: 'Forbidden' } )
  }

  for ( const [ k, v ] of Object.entries( getHeadersForFile( rel ) ) ) {
    res.setHeader( k, v )
  }
  res.setHeader( 'Cache-Control', 'public, max-age=300, stale-while-revalidate=86400' )
  streamFile( candidate, res )
}

const serveStatic = ( pathname, res ) => {
  const file = path.join( distDir, pathname === '/' ? 'index.html' : pathname )
  if ( !file.startsWith( distBase ) ) {
    return sendJson( res, 404, { error: 'Not found' } )
  }

  res.setHeader( 'Content-Type', staticTypes[ path.extname( file ).toLowerCase() ] || 'application/octet-stream' )
  // Asset filenames carry a content hash, so they never change in place
  res.setHeader( 'Cache-Control', file.startsWith( assetsBase ) ? 'public, max-age=31536000, immutable' : 'no-cache' )
  streamFile( file, res )
}

const server = http.createServer( async( req, res ) => {
  for ( const [ k, v ] of Object.entries( securityHeaders ) ) {
    res.setHeader( k, v )
  }
  try {
    if ( req.method !== 'GET' && req.method !== 'HEAD' ) {
      return sendJson( res, 405, { error: 'Method not allowed' }, { Allow: 'GET, HEAD' } )
    }
    if ( req.url.startsWith( '/api/results/' ) ) {
      return await serveResults( req.url.slice( '/api/results'.length ), res )
    }
    serveStatic( new URL( req.url, 'http://localhost' ).pathname, res )
  } catch( err ) {
    console.error( err )
    if ( !res.headersSent ) {
      sendJson( res, err.code === 'ENOENT' ? 404 : 500, { error: 'Request failed' } )
    }
  }
} )

// As PID 1 in its container, Node gets no default handling for these
for ( const signal of [ 'SIGTERM', 'SIGINT' ] ) {
  process.on( signal, () => process.exit( 0 ) )
}

server.listen( port, () => console.log( `Serving results from ${ resultsDir } on port ${ port }` ) )
