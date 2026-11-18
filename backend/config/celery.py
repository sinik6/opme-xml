import logging
import os

from celery import Celery

logger = logging.getLogger(__name__)

os.environ.setdefault("DJANGO_SETTINGS_MODULE", "config.settings")

app = Celery("opme")

app.config_from_object("django.conf:settings", namespace="CELERY")

app.autodiscover_tasks()

app.conf.beat_schedule = {}


@app.task(bind=True, ignore_result=True)
def debug_task(self):
    logger.debug("Celery debug task executed: %s", getattr(self.request, "id", None))
