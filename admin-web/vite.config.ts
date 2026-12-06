import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'

export default defineConfig({
  plugins: [react()],
  server: {
    host: 'localhost',
    proxy: {
      '/api': {
        target: process.env.ATTENDANCE_API_TARGET ?? 'http://localhost:5175',
        changeOrigin: true,
      },
    },
  },
})
