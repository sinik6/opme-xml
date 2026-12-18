# syntax=docker/dockerfile:1
# ==============================================================================
# Stage 1: Builder (compilers, headers & isolated Python virtualenv)
# ==============================================================================
FROM python:3.12-slim AS builder

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

WORKDIR /build

RUN apt-get update && apt-get install -y --no-install-recommends \
    gcc \
    libpq-dev \
    libffi-dev \
    pkg-config \
    && rm -rf /var/lib/apt/lists/*

RUN python -m venv /opt/venv
ENV PATH="/opt/venv/bin:$PATH"

COPY requirements.txt .
RUN pip install --no-cache-dir --upgrade pip \
    && pip install --no-cache-dir -r requirements.txt

# ==============================================================================
# Stage 2: Hardened Non-Root Runtime (WeasyPrint + PostgreSQL client libs)
# ==============================================================================
FROM python:3.12-slim AS runtime

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PATH="/opt/venv/bin:$PATH" \
    HOME="/home/opmeuser" \
    XDG_CACHE_HOME="/tmp/.cache" \
    COVERAGE_FILE="/tmp/.coverage" \
    RUFF_CACHE_DIR="/tmp/.ruff_cache" \
    PYTEST_ADDOPTS="-o cache_dir=/tmp/.pytest_cache"

WORKDIR /app

RUN apt-get update && apt-get install -y --no-install-recommends \
    libcairo2 \
    libpango-1.0-0 \
    libpangoft2-1.0-0 \
    libgdk-pixbuf-xlib-2.0-0 \
    libffi8 \
    shared-mime-info \
    fonts-dejavu-core \
    libpq5 \
    poppler-utils \
    tesseract-ocr \
    tesseract-ocr-por \
    && rm -rf /var/lib/apt/lists/*

RUN groupadd -g 10001 opmeuser \
    && useradd -u 10001 -g opmeuser -r -m -d /home/opmeuser -s /usr/sbin/nologin opmeuser \
    && mkdir -p /app/staticfiles /app/media \
    && chown -R opmeuser:opmeuser /app /home/opmeuser

COPY --from=builder /opt/venv /opt/venv

COPY --chown=opmeuser:opmeuser entrypoint.sh /app/entrypoint.sh
RUN chmod +x /app/entrypoint.sh

COPY --chown=opmeuser:opmeuser . /app
RUN mkdir -p /app/staticfiles /app/media \
    && chown -R opmeuser:opmeuser /app/staticfiles /app/media \
    && chmod 775 /app/staticfiles /app/media

USER opmeuser

EXPOSE 8000

HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
    CMD python -c "import sys, urllib.request; req = urllib.request.Request('http://127.0.0.1:8000/health/', headers={'Host': 'localhost', 'X-Forwarded-Proto': 'https'}); r = urllib.request.urlopen(req, timeout=4); sys.exit(0 if r.status == 200 else 1)"

ENTRYPOINT ["/app/entrypoint.sh"]
CMD ["gunicorn", "config.wsgi:application", "--bind", "0.0.0.0:8000", "--workers", "3", "--timeout", "120"]
