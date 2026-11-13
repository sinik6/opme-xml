import django
import pytest


def pytest_configure(config):
    # Use the actual Django settings instead of configuring manually
    import os
    os.environ.setdefault('DJANGO_SETTINGS_MODULE', 'config.settings.test')
    django.setup()

@pytest.fixture(autouse=True)
def enable_db_access_for_all_tests(db):
    pass