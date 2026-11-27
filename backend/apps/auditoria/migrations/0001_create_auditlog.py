# Generated migration: Create AuditLog model
from django.conf import settings
from django.db import migrations, models
import uuid


class Migration(migrations.Migration):

    initial = True

    dependencies = [
        migrations.swappable_dependency(settings.AUTH_USER_MODEL),
    ]

    operations = [
        migrations.CreateModel(
            name='AuditLog',
            fields=[
                ('id', models.UUIDField(default=uuid.uuid4, editable=False, primary_key=True, serialize=False)),
                ('modelo', models.CharField(max_length=100, verbose_name='modelo')),
                ('objeto_id', models.UUIDField(verbose_name='ID do objeto')),
                ('campo', models.CharField(max_length=100, verbose_name='campo alterado')),
                ('valor_anterior', models.JSONField(blank=True, null=True, verbose_name='valor anterior')),
                ('valor_novo', models.JSONField(blank=True, null=True, verbose_name='valor novo')),
                ('ip', models.GenericIPAddressField(blank=True, null=True, verbose_name='IP')),
                ('user_agent', models.TextField(blank=True, null=True, verbose_name='User Agent')),
                ('criado_em', models.DateTimeField(auto_now_add=True, db_index=True, verbose_name='criado em')),
                ('usuario', models.ForeignKey(blank=True, null=True, on_delete=models.deletion.SET_NULL, related_name='audit_logs', to=settings.AUTH_USER_MODEL, verbose_name='usuário')),
            ],
            options={
                'verbose_name': 'log de auditoria',
                'verbose_name_plural': 'logs de auditoria',
                'ordering': ('-criado_em',),
                'db_table': 'auditoria_auditlog',
            },
        ),
        migrations.AddIndex(
            model_name='auditlog',
            index=models.Index(fields=['usuario', 'modelo'], name='auditoria_aud_usuario_mo_abc123_idx'),
        ),
        migrations.AddIndex(
            model_name='auditlog',
            index=models.Index(fields=['objeto_id'], name='auditoria_aud_objeto_id_def456_idx'),
        ),
        migrations.AddIndex(
            model_name='auditlog',
            index=models.Index(fields=['-criado_em'], name='auditoria_aud_criado_em_ghi789_idx'),
        ),
    ]