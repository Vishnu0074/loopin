from django.contrib.auth.models import User
from rest_framework import serializers
from .models import UserProfile

class UserSerializer(serializers.ModelSerializer):
    phone_number = serializers.SerializerMethodField()
    is_staff = serializers.BooleanField(read_only=True)
    class Meta:
        model = User
        fields = ('id','username','email','first_name','last_name','phone_number','is_staff')
    def get_phone_number(self,obj):
        return getattr(getattr(obj,'profile',None),'phone_number','')

class RegisterSerializer(serializers.ModelSerializer):
    phone_number=serializers.CharField(write_only=True,max_length=20)
    password=serializers.CharField(write_only=True,min_length=8)
    password_confirm=serializers.CharField(write_only=True)
    class Meta:
        model=User; fields=('email','phone_number','password','password_confirm')
    def validate_email(self,value):
        value=value.strip().lower()
        if User.objects.filter(email__iexact=value).exists(): raise serializers.ValidationError('Email is already registered.')
        return value
    def validate_phone_number(self,value):
        value=''.join(ch for ch in value.strip() if ch.isdigit() or ch=='+')
        if len(value.replace('+',''))<8: raise serializers.ValidationError('Enter a valid phone number.')
        if UserProfile.objects.filter(phone_number=value).exists(): raise serializers.ValidationError('Phone number is already registered.')
        return value
    def validate(self,attrs):
        if attrs['password']!=attrs.pop('password_confirm'): raise serializers.ValidationError({'password_confirm':'Passwords do not match.'})
        return attrs
    def create(self,validated_data):
        phone=validated_data.pop('phone_number'); email=validated_data['email']; username=email.split('@')[0][:140]; base=username; counter=1
        while User.objects.filter(username=username).exists():
            counter+=1; username=f'{base[:(150-len(str(counter)))]}{counter}'
        user=User.objects.create_user(username=username,**validated_data); UserProfile.objects.create(user=user,phone_number=phone); return user
