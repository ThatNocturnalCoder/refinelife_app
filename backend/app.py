# app.py
import tempfile, os, uuid
from fastapi import FastAPI, File, UploadFile
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles
from ultralytics import YOLO
import cv2
import firebase_admin
from firebase_admin import credentials, firestore

# ---------- CONFIG ----------
SERVICE_ACCOUNT = "serviceAccountKey.json"   # put your Firebase admin JSON here
YOLO_WEIGHTS = "yolov8n.pt"                  # ensure this file exists in the folder
STATIC_DIR = "static"                        # local folder to serve annotated images
# ----------------------------

# 🔹 Initialize Firebase (Firestore only)
cred = credentials.Certificate(SERVICE_ACCOUNT)
firebase_admin.initialize_app(cred)
db = firestore.client()

# 🔹 Initialize YOLO model
model = YOLO(YOLO_WEIGHTS)  # small model for prototype

# 🔹 FastAPI setup
app = FastAPI()
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],    # tighten later for production
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# 🔹 Serve static files (for annotated image preview)
os.makedirs(STATIC_DIR, exist_ok=True)
app.mount("/static", StaticFiles(directory=STATIC_DIR), name="static")

@app.get("/")
def root():
    return {"status": "ok"}

@app.post("/predict")
async def predict(file: UploadFile = File(...)):
    # Save uploaded image temporarily
    contents = await file.read()
    in_temp = tempfile.NamedTemporaryFile(delete=False, suffix=".jpg")
    in_temp.write(contents)
    in_temp.flush()
    in_path = in_temp.name

    try:
        # Run YOLO inference
        results = model.predict(source=in_path, conf=0.25, imgsz=640)
        res = results[0]

        # Extract predictions
        preds = []
        if hasattr(res, "boxes") and len(res.boxes) > 0:
            xyxy = res.boxes.xyxy.tolist()
            confs = res.boxes.conf.tolist()
            cls_ids = res.boxes.cls.tolist()
            for xy, c, cid in zip(xyxy, confs, cls_ids):
                name = model.names[int(cid)] if hasattr(model, "names") else str(int(cid))
                preds.append({
                    "bbox": [float(x) for x in xy],
                    "confidence": float(c),
                    "class_id": int(cid),
                    "class_name": name
                })

        # 🔹 Create annotated image
        annotated = res.plot()  # returns numpy array
        filename = f"{uuid.uuid4().hex}.jpg"
        local_path = os.path.join(STATIC_DIR, filename)
        cv2.imwrite(local_path, annotated)

        # 🔹 Local URL for the annotated image
        image_url = f"http://localhost:8000/static/{filename}"

        # 🔹 Log result to Firestore (metadata only)
        doc_ref = db.collection("detections").document()
        doc_ref.set({
            "timestamp": firestore.SERVER_TIMESTAMP,
            "predictions": preds,
            "image_url": image_url,
        })

        # 🔹 Return response
        return {"predictions": preds, "image_url": image_url}

    finally:
        # Clean up temp files
        try:
            os.remove(in_path)
        except Exception:
            pass
