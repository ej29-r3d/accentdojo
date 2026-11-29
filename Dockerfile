# Accent Dojo: one container with the FastAPI backend and the built frontend.
# Models are not in the image. The first start downloads about 2.7 GB into /app/backend/.cache,
# so mount a volume there (compose.yaml does).

# The frontend is plain static files, so build it once on the build machine's own platform.
FROM --platform=$BUILDPLATFORM node:22-slim AS frontend
ARG VITE_SOURCE_URL=
WORKDIR /app/frontend
COPY frontend/package.json frontend/package-lock.json ./
RUN npm ci --no-audit --no-fund
COPY frontend/ ./
COPY content/ /app/content/
RUN VITE_SOURCE_URL="$VITE_SOURCE_URL" npm run build

FROM python:3.11-slim
RUN apt-get update \
 && apt-get install -y --no-install-recommends ffmpeg \
 && rm -rf /var/lib/apt/lists/*

# CPU-only torch first: it is the biggest layer and changes least often.
RUN pip install --no-cache-dir --index-url https://download.pytorch.org/whl/cpu torch
# misaki (Kokoro's English front end) would otherwise pip-install this spaCy model at run time.
RUN pip install --no-cache-dir \
    https://github.com/explosion/spacy-models/releases/download/en_core_web_sm-3.8.0/en_core_web_sm-3.8.0-py3-none-any.whl

WORKDIR /app/backend
COPY backend/pyproject.toml ./
COPY backend/accentdojo/ ./accentdojo/
# Editable, so the code stays in /app/backend and finds ../content and ../frontend/dist.
RUN pip install --no-cache-dir -e .

COPY content/ /app/content/
COPY --from=frontend /app/frontend/dist /app/frontend/dist

RUN useradd --create-home --uid 1000 accentdojo \
 && mkdir -p /app/backend/.cache \
 && chown accentdojo:accentdojo /app/backend/.cache
USER accentdojo

ENV HF_HOME=/app/backend/.cache/huggingface \
    PYTHONUNBUFFERED=1
VOLUME /app/backend/.cache
EXPOSE 8000

HEALTHCHECK --interval=30s --timeout=5s --start-period=30s \
  CMD python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/api/health', timeout=4)"

CMD ["uvicorn", "accentdojo.app:app", "--host", "0.0.0.0", "--port", "8000", "--workers", "1"]
