import cv2

rtsp_url = "rtsp://0.0.0.0:5011/out"
cap = cv2.VideoCapture(rtsp_url)

if not cap.isOpened():
    print("Cannot open RTSP stream")
    exit()

# Create a named window and set it to full-screen
cv2.namedWindow('RTSP Stream', cv2.WINDOW_NORMAL)
cv2.setWindowProperty('RTSP Stream', cv2.WND_PROP_FULLSCREEN, cv2.WINDOW_FULLSCREEN)

while True:
    ret, frame = cap.read()
    if not ret:
        print("Failed to retrieve frame")
        break
    
    cv2.imshow('RTSP Stream', frame)
    
    if cv2.waitKey(1) & 0xFF == ord('q'):
        break

cap.release()
cv2.destroyAllWindows()