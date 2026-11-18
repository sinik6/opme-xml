import os

ENV = os.getenv("DJANGO_SETTINGS_MODULE", "config.settings.development")

if ENV == "config.settings.production":
    from .production import *
elif ENV == "config.settings.test":
    from .test import *
else:
    from .development import *
