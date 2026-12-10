import { defineConfig } from 'vite'
import vue from '@vitejs/plugin-vue'

// Built into static files at image build time; server.js serves them and the results
export default defineConfig( {
  plugins: [ vue() ]
} )
