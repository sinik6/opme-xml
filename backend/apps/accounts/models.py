from django.contrib.auth.models import AbstractUser
from django.db import models
from django.utils.translation import gettext_lazy as _


class Perfil(models.TextChoices):
    ADMINISTRADOR = 'administrador', _('Administrador')
    FATURAMENTO_GLOSA = 'faturamento_glosa', _('Faturamento/Glosa')
    CONSULTA = 'consulta', _('Consulta (somente leitura)')

class Usuario(AbstractUser):
    email = models.EmailField(_('e-mail'), unique=True)
    perfil = models.CharField(
        _('perfil'),
        max_length=30,
        choices=Perfil.choices,
        default=Perfil.CONSULTA,
    )
    unidades = models.ManyToManyField(
        'unidades.Unidade',
        verbose_name=_('unidades permitidas'),
        blank=True,
        related_name='usuarios',
    )
    telefone = models.CharField(_('telefone'), max_length=20, blank=True)
    ativo = models.BooleanField(_('ativo'), default=True)
    criado_em = models.DateTimeField(_('criado em'), auto_now_add=True)
    atualizado_em = models.DateTimeField(_('atualizado em'), auto_now=True)

    USERNAME_FIELD = 'email'
    REQUIRED_FIELDS = ['username']

    class Meta:
        db_table = 'usuarios'
        verbose_name = _('usuário')
        verbose_name_plural = _('usuários')
        ordering = ['-criado_em']

    def __str__(self):
        return self.email

    def tem_acesso_unidade(self, unidade_id):
        if self.perfil == Perfil.ADMINISTRADOR:
            return True
        return self.unidades.filter(id=unidade_id).exists()

    def pode_editar(self):
        return self.perfil in [Perfil.ADMINISTRADOR, Perfil.FATURAMENTO_GLOSA]

    def pode_importar(self):
        return self.perfil in [Perfil.ADMINISTRADOR, Perfil.FATURAMENTO_GLOSA]