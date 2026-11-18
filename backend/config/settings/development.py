import importlib.util
import os

from .base import *

DEBUG = os.getenv("DEBUG", "True").lower() == "true"

ALLOWED_HOSTS = [
    h.strip()
    for h in os.getenv(
        "ALLOWED_HOSTS", "localhost,127.0.0.1,0.0.0.0,backend,opme_backend"
    ).split(",")
    if h.strip()
]

INTERNAL_IPS = ["127.0.0.1"]

if DEBUG and importlib.util.find_spec("debug_toolbar") is not None:
    if "debug_toolbar" not in INSTALLED_APPS:
        INSTALLED_APPS = [*INSTALLED_APPS, "debug_toolbar"]
    if "debug_toolbar.middleware.DebugToolbarMiddleware" not in MIDDLEWARE:
        MIDDLEWARE = [
            "debug_toolbar.middleware.DebugToolbarMiddleware",
            *MIDDLEWARE,
        ]

EMAIL_BACKEND = "django.core.mail.backends.console.EmailBackend"

# Respeita CELERY_TASK_ALWAYS_EAGER do ambiente (False no Docker Compose assíncrono)
CELERY_TASK_ALWAYS_EAGER = os.getenv("CELERY_TASK_ALWAYS_EAGER", "False").lower() == "true"
CELERY_TASK_EAGER_PROPAGATES = (
    os.getenv("CELERY_TASK_EAGER_PROPAGATES", "False").lower() == "true"
)

USE_X_FORWARDED_HOST = True
