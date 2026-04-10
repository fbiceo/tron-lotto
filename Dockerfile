# ---------------------------------------------------------
# Stage 1: 開發與編譯環境 (使用 Node.js)
# ---------------------------------------------------------
FROM node:22-alpine as build-stage

WORKDIR /app

# 先複製 package 檔案，利用 Docker Cache 加速未來的 npm install
COPY package*.json ./
RUN npm install

# 將所有原始碼複製進來
COPY . .

# 執行正式版編譯 (輸出到 /app/dist)
RUN npm run build

# ---------------------------------------------------------
# Stage 2: 正式上線環境 (只留下 Nginx 負責發送靜態檔案)
# ---------------------------------------------------------
FROM nginx:alpine as production-stage

# 把上一階段 (build-stage) 編譯好的 dist 資料夾，複製到 Nginx 的預設網頁目錄
COPY --from=build-stage /app/dist /usr/share/nginx/html

# 開放 80 port
EXPOSE 80

# 啟動 Nginx (背景執行)
CMD ["nginx", "-g", "daemon off;"]
