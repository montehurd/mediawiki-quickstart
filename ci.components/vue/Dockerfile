FROM node:24.22.1-alpine AS build
WORKDIR /app
COPY package.json package-lock.json ./
# The build needs no install scripts, so a dependency can't run code at install time
RUN npm ci --ignore-scripts
COPY . .
RUN npm run build

# Only the built files and the server, which uses no npm packages
FROM node:24.22.1-alpine
WORKDIR /app
COPY package.json server.js ./
COPY --from=build /app/dist ./dist
EXPOSE 8088
USER node
CMD ["node", "server.js"]
