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


@pytest.fixture
def unidade_hospital(db):
    from apps.unidades.models import Unidade
    return Unidade.objects.create(
        nome="Hospital Santa Thereza",
        cnpj="12345678000199",
        codigo_sus="123456",
    )


@pytest.fixture
def usuario_admin(db, unidade_hospital):
    from apps.accounts.models import Usuario, Perfil
    user = Usuario.objects.create_user(
        username="admin_test",
        email="admin_test@hospital.com",
        password="Password123!",
        perfil=Perfil.ADMINISTRADOR,
    )
    user.unidades.add(unidade_hospital)
    return user
