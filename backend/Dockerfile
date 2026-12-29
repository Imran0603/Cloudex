FROM python:3.11-slim

WORKDIR /workspace/backend

COPY backend/requirements.txt /workspace/backend/requirements.txt
RUN pip install --no-cache-dir -r /workspace/backend/requirements.txt

COPY toolhub /workspace/toolhub
COPY backend /workspace/backend

RUN useradd -m -u 1000 bytex && chown -R bytex:bytex /workspace
USER bytex

EXPOSE 8000
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
