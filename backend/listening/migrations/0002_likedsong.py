from django.db import migrations, models
import django.db.models.deletion

class Migration(migrations.Migration):
    dependencies = [('listening', '0001_initial')]
    operations = [
        migrations.CreateModel(
            name='LikedSong',
            fields=[
                ('id', models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name='ID')),
                ('song_id', models.CharField(max_length=128)),
                ('title', models.CharField(max_length=255)),
                ('artist', models.CharField(blank=True, max_length=255)),
                ('album', models.CharField(blank=True, max_length=255)),
                ('image_url', models.URLField(blank=True, max_length=1000)),
                ('liked_at', models.DateTimeField(auto_now=True)),
                ('user', models.ForeignKey(on_delete=django.db.models.deletion.CASCADE, related_name='liked_songs', to='auth.user')),
            ],
            options={'ordering': ['-liked_at']},
        ),
        migrations.AddConstraint(
            model_name='likedsong',
            constraint=models.UniqueConstraint(fields=('user', 'song_id'), name='unique_user_liked_song'),
        ),
    ]
