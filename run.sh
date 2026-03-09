#!/bin/bash

# Configuration section
PASSWORD="seeed"
API_URL="http://0.0.0.0:5010/api/v1/live-stream"
ALERTS_API_URL="http://0.0.0.0:5010/api/v1/alerts"
HEALTH_CHECK_URL="http://0.0.0.0:5015/v1/health"
RTSP_URL="rtsp://admin:VBQUYH@192.168.7.177:554/h264/ch1/main/av_stream"
# RTSP_URL="rtsp://admin:j12345678@192.168.7.160:554/stream1"
# RTSP_URL="rtsp://admin:IHFXnM8k@192.168.49.15:554//Streaming/Channels/1"
MAX_RETRIES=300  # Maximum retry attempts
RETRY_INTERVAL=2  # Retry interval in seconds

# Stop and remove Docker containers
echo "Stopping and removing Docker containers..."
cd ~/vlm/example_1 && \
echo "$PASSWORD" | sudo -S docker compose down && \
echo "Container group stopped successfully" || \
echo "Failed to stop container group or directory doesn't exist"

# Force remove all remaining Docker containers
echo "Force removing all remaining Docker containers..."
echo "$PASSWORD" | sudo -S docker rm -f $(sudo docker ps -aq) 2>/dev/null && \
echo "All containers removed" || \
echo "No containers to remove"

# Start base services
echo "Starting system services..."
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
        echo "[OK] $service started successfully" || \
        echo "[ERROR] Failed to start $service"
done

# Start Docker containers
echo "Starting Docker containers..."
cd ~/vlm/example_1 && \
echo "$PASSWORD" | sudo -S docker compose up -d && \
echo "Docker containers started" || \
{ echo "Docker startup failed"; exit 1; }

# Wait for health check to pass
echo "Waiting for service to become ready (checking $HEALTH_CHECK_URL)..."
for ((i=1; i<=$MAX_RETRIES; i++)); do
    response=$(curl -s "$HEALTH_CHECK_URL")
    if [[ "$response" == '{"detail":"ready"}' ]]; then
        echo "Service is ready!"
        break
    else
        echo "Checking... (Attempt $i/$MAX_RETRIES) Current response: $response"
        if [ $i -eq $MAX_RETRIES ]; then
            echo "Error: Service did not become ready within expected time"
            exit 1
        fi
        sleep $RETRY_INTERVAL
    fi
done

# Create live stream and get ID
echo "Creating live stream..."
response=$(curl -s --location "$API_URL" \
    --header 'Content-Type: application/json' \
    --data "{\"liveStreamUrl\": \"$RTSP_URL\"}")

# Extract fixed-position ID
stream_id=${response:7:36}  # Extract 36 characters starting from position 8

# Validate ID format
if [[ "$stream_id" == *-*-*-* ]]; then
    echo "Live stream created successfully!"
    echo "Stream ID: $stream_id"
else
    echo "Error: Could not extract valid stream ID from response"
    echo "Full response: $response"
    exit 1
fi

# Write stream_id to global environment variables (available in all terminals)
echo "STREAM_ID=$stream_id" | sudo tee -a /etc/environment > /dev/null
echo "✅ Global environment variable set: STREAM_ID=$stream_id"

# Set alert rules
echo -e "\n===== Setting Alert Rules ====="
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

# Extract HTTP status code
http_status=$(echo "$alerts_response" | grep "HTTP_STATUS:" | cut -d':' -f2)
alerts_content=$(echo "$alerts_response" | grep -v "HTTP_STATUS:")

# Check request result
if [[ "$http_status" -eq 200 ]]; then
    echo "Alert rules set successfully!"
    echo "API response: $alerts_content"
else
    echo "Failed to set alert rules (HTTP status: $http_status)"
    echo "Error response: $alerts_content"
    echo "Request payload: $alerts_payload"
    exit 1
fi

python run.py

