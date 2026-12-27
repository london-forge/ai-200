from datetime import datetime, timezone
from fastapi import FastAPI

app = FastAPI(title="AI-200 training app")

@app.get("/health")
def health():
    return {
        "status": "ok",
        "service": "ai-200",
        "timestamp": datetime.now(timezone.utc).isoformat()
    }

@app.get("/documents")
def documents():
    return {
        "status": "ok",
        "service": "/documents",
        "timestamp": datetime.now(timezone.utc).isoformat()
    }