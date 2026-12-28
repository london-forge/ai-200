from datetime import datetime, timezone
from fastapi import FastAPI, File, UploadFile, status
from azure.storage.blob import ContentSettings, BlobType
from azure.storage.blob.aio import BlobServiceClient
from azure.servicebus import ServiceBusMessage
from azure.servicebus.aio import ServiceBusClient, ServiceBusSender
from azure.identity import DefaultAzureCredential, VisualStudioCodeCredential, InteractiveBrowserCredential, AzureCliCredential
from os import environ
from pathlib import Path
from json import dumps
import uuid


app = FastAPI(title="Chatty API")

if environ.get("ENV_NAME","") == "local":
    azure_client_id = None
    credential = AzureCliCredential()
else:
    azure_client_id = environ["AZURE_CLIENT_ID"]
    credential = DefaultAzureCredential()

bus_endpoint = environ["BUS_ENDPOINT"]
storage_url = environ["STORAGE_URL"]

blob_service = BlobServiceClient(account_url=storage_url, credential=credential)
bus_client = ServiceBusClient(fully_qualified_namespace=bus_endpoint, credential=credential)

@app.get("/health", status_code=status.HTTP_200_OK)
async def health():
    return {
        "status": "ok",
        "service": "Chatty API",
        "timestamp": datetime.now(timezone.utc).isoformat()
    }

@app.post("/documents")
async def documents(file: UploadFile = File(...), status_code=status.HTTP_202_ACCEPTED):
    # Create non-colliding blob name
    document_id = str(uuid.uuid4())
    safe_name = Path(file.filename or "upload").name
    blob_name = f"{document_id}/{safe_name}"

    # Upload file to blob storage
    file_bytes = await file.read()
    blob_client = blob_service.get_blob_client(container="documents", blob=blob_name)
    await blob_client.upload_blob(data=file_bytes, blob_type=BlobType.BLOCKBLOB, content_settings=ContentSettings(content_type=file.content_type))
    
    # Send message to ingest_job queue for downstream processing.
    payload = {
        "document_id": document_id,
        "blob_name": blob_name,
        "filename": safe_name,
        "content_type": file.content_type
    }

    async with bus_client.get_queue_sender(queue_name="ingest_jobs", client_identifier=azure_client_id) as queue_sender:
        await queue_sender.send_messages(ServiceBusMessage(dumps(payload)))

    return {"filename": safe_name, "size": len(file_bytes)}