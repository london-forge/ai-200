# Stage 1 - build image
FROM python:3.12-slim AS builder
WORKDIR /build

RUN python -m venv /opt/venv
ENV PATH="opt/venv/bin:$PATH"

COPY requirements.txt .
#RUN pip install --no-cache-dir -r requirements.txt
RUN /opt/venv/bin/pip install --no-cache-dir -r requirements.txt

# Stage 2 - runtime image
FROM python:3.12-slim AS runtime
WORKDIR /app

RUN useradd --create-home --shell /bin/bash appuser
COPY --from=builder /opt/venv /opt/venv
COPY main.py .

ENV PATH="/opt/venv/bin:$PATH" \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBEFFERED=1

USER appuser
EXPOSE 8000

#CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000"]
CMD ["/opt/venv/bin/python", "-m", "uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000"]