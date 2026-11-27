from django.contrib.auth.models import User
from django.db import models
class UserProfile(models.Model):
    user=models.OneToOneField(User,on_delete=models.CASCADE,related_name='profile')
    phone_number=models.CharField(max_length=20,unique=True)
    created_at=models.DateTimeField(auto_now_add=True)
    updated_at=models.DateTimeField(auto_now=True)
    recommendation_reset_at=models.DateTimeField(null=True, blank=True)
    def __str__(self): return self.user.email or self.user.username
