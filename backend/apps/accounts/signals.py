from django.contrib.auth import get_user_model
from django.db.models.signals import post_save
from django.dispatch import receiver

Usuario = get_user_model()

@receiver(post_save, sender=Usuario)
def usuario_post_save(sender, instance, created, **kwargs):
    if created:
        pass