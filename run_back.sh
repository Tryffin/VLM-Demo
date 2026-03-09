#!/bin/bash

# 配置部分
PASSWORD="seeed"
API_URL="http://0.0.0.0:5010/api/v1/live-stream"
ALERTS_API_URL="http://0.0.0.0:5010/api/v1/alerts"
HEALTH_CHECK_URL="http://0.0.0.0:5015/v1/health"
RTSP_URL="rtsp://admin:j12345678@192.168.7.160:554/stream1"
# RTSP_URL="rtsp://admin:IHFXnM8k@192.168.49.15:554//Streaming/Channels/1"
MAX_RETRIES=300  # 最大重试次数
RETRY_INTERVAL=2  # 重试间隔(秒)

# 启动基础服务
echo "正在启动系统服务..."
services=(
    jetson-ingress
    jetson-monitoring
    jetson-sys-monitoring
    jetson-gpu-monitoring
    jetson-redis
    jetson-vst
)

for service in "${services[@]}"; do
    echo "$PASSWORD" | sudo -S systemctl restart "$service" && \
        echo "[OK] $service 启动成功" || \
        echo "[ERROR] $service 启动失败"
done

# 启动Docker容器
echo "正在启动Docker容器..."
cd ~/vlm/example_1 && \
echo "$PASSWORD" | sudo -S docker compose up -d && \
echo "Docker容器已启动" || \
{ echo "Docker启动失败"; exit 1; }

# 等待健康检查通过
echo "等待服务就绪(检测 $HEALTH_CHECK_URL)..."
for ((i=1; i<=$MAX_RETRIES; i++)); do
    response=$(curl -s "$HEALTH_CHECK_URL")
    if [[ "$response" == '{"detail":"ready"}' ]]; then
        echo "服务已就绪!"
        break
    else
        echo "检测中... (尝试 $i/$MAX_RETRIES) 当前响应: $response"
        if [ $i -eq $MAX_RETRIES ]; then
            echo "错误：服务未在预期时间内就绪"
            exit 1
        fi
        sleep $RETRY_INTERVAL
    fi
done

# 创建直播流并获取ID
echo "正在创建直播流..."
response=$(curl -s --location "$API_URL" \
    --header 'Content-Type: application/json' \
    --data "{\"liveStreamUrl\": \"$RTSP_URL\"}")

# 直接截取固定位置的ID
stream_id=${response:7:36}  # 从第8个字符开始截取36个字符

# 验证ID格式
if [[ "$stream_id" == *-*-*-* ]]; then
    echo "直播流创建成功！"
    echo "流ID: $stream_id"
else
    echo "错误：无法从响应中提取有效流ID"
    echo "完整响应: $response"
    exit 1
fi

# 将 stream_id 写入全局环境变量（所有终端可用）
echo "STREAM_ID=$stream_id" | sudo tee -a /etc/environment > /dev/null
echo "✅ 全局环境变量已设置: STREAM_ID=$stream_id"

# 设置警报规则
echo -e "\n===== 设置警报规则 ====="
alerts_payload=$(cat <<EOF
{
    "alerts": ["Is there anyone in the picture?"],
    "id": "$stream_id"
}
EOF
)

alerts_response=$(curl -s -w "\nHTTP_STATUS:%{http_code}" --location "$ALERTS_API_URL" \
    --header 'Content-Type: application/json' \
    --data "$alerts_payload")

# 提取HTTP状态码
http_status=$(echo "$alerts_response" | grep "HTTP_STATUS:" | cut -d':' -f2)
alerts_content=$(echo "$alerts_response" | grep -v "HTTP_STATUS:")

# 检查请求结果
if [[ "$http_status" -eq 200 ]]; then
    echo "警报规则设置成功!"
    echo "API响应: $alerts_content"
else
    echo "警报规则设置失败 (HTTP状态码: $http_status)"
    echo "错误响应: $alerts_content"
    echo "请求负载: $alerts_payload"
    exit 1
fi

python run.py


