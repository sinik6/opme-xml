import os
import socket
from pathlib import Path

from .base import *


def _resolve_service_host(env_var: str, docker_service: str, fallback: str = "localhost") -> str:
    val = os.getenv(env_var)
    if val:
        return val
    try:
        socket.getaddrinfo(docker_service, None)
        return docker_service
    except OSError:
        return fallback


DEBUG = False

ALLOWED_HOSTS = ["localhost", "127.0.0.1", "testserver", "backend"]

DATABASES = {
    "default": {
        "ENGINE": "django.db.backends.postgresql",
        "NAME": os.getenv("DB_NAME", "opme_db"),
        "USER": os.getenv("DB_USER", "postgres"),
        "PASSWORD": os.getenv("DB_PASSWORD", "postgres"),
        "HOST": _resolve_service_host("DB_HOST", "postgres", "localhost"),
        "PORT": os.getenv("DB_PORT", "5432"),
        "OPTIONS": {
            "options": "-c search_path=public",
        },
    }
}

_redis_host = _resolve_service_host("REDIS_HOST", "redis", "localhost")
CELERY_BROKER_URL = os.getenv("CELERY_BROKER_URL", f"redis://{_redis_host}:6379/0")
CELERY_RESULT_BACKEND = os.getenv("CELERY_RESULT_BACKEND", f"redis://{_redis_host}:6379/1")

PASSWORD_HASHERS = [
    "django.contrib.auth.hashers.MD5PasswordHasher",
]

CELERY_TASK_ALWAYS_EAGER = True
CELERY_TASK_EAGER_PROPAGATES = True

EMAIL_BACKEND = "django.core.mail.backends.locmem.EmailBackend"

MEDIA_ROOT = Path(os.getenv("TEST_MEDIA_ROOT", "/tmp/opme_test_media"))
USE_X_ACCEL_REDIRECT = False

LOGGING = {
    "version": 1,
    "disable_existing_loggers": False,
    "handlers": {
        "console": {
            "class": "logging.StreamHandler",
        },
    },
    "root": {
        "handlers": ["console"],
        "level": "WARNING",
    },
}
