#!/bin/bash

# Exit on any error
set -e

# Fast startup mode for Kubernetes Rollouts
if [ "${ROLLOUT_MODE:-false}" = "true" ]; then
    echo "🚀 Starting Textil-APP (${APP_VERSION:-v1}) in Kubernetes Rollout mode..."
    python manage.py migrate --noinput >/dev/null 2>&1 || true
    exec gunicorn LoginCRUD.wsgi:application \
        --bind 0.0.0.0:8000 \
        --workers ${GUNICORN_WORKERS:-1} \
        --timeout 120 \
        --keep-alive ${GUNICORN_KEEP_ALIVE:-0} \
        --access-logfile - \
        --error-logfile -
fi

echo "🚀 Starting Django application with SQLite..."

# Run migrations
echo "📋 Applying database migrations..."
python manage.py migrate --noinput

# Collect static files
echo "📁 Collecting static files..."
python manage.py collectstatic --noinput

#!/bin/bash

# Exit on any error
set -e

echo "🚀 Starting Django application with SQLite..."

# Ensure database file has correct permissions
echo "🔒 Setting database permissions..."
if [ -f "db.sqlite3" ]; then
    chmod 664 db.sqlite3
    echo "📊 Database file found with $(python manage.py shell -c "from Texcore.models import Materia; print(Materia.objects.count())" 2>/dev/null || echo "0") records"
else
    echo "📋 No database file found, will create new one"
fi

# Run migrations with existing data protection
echo "📋 Applying database migrations (preserving existing data)..."
python manage.py migrate --noinput || {
    echo "❌ Migration failed"
    exit 1
}

# Collect static files with error handling
echo "📁 Collecting static files..."
# Create staticfiles directory if it doesn't exist
mkdir -p /app/staticfiles
# Collect without clearing to avoid permission issues
python manage.py collectstatic --noinput --verbosity=1 || {
    echo "❌ Static file collection failed, trying without compression..."
    # Fallback: try without whitenoise compression
    STATICFILES_STORAGE='django.contrib.staticfiles.storage.StaticFilesStorage' \
    python manage.py collectstatic --noinput --verbosity=1 || {
        echo "❌ Static file collection failed completely"
        exit 1
    }
}

# Create default users with better error handling
echo "👥 Creating default users..."
python manage.py shell << 'EOF'
try:
    from django.contrib.auth.models import User
    from Texcore.models import Profile
    import os

    # Create admin user if not exists
    admin_username = os.environ.get('ADMIN_USERNAME', 'admin')
    admin_email = os.environ.get('ADMIN_EMAIL', 'admin@textilapp.com')
    admin_password = os.environ.get('ADMIN_PASSWORD', 'admin123')

    if not User.objects.filter(username=admin_username).exists():
        admin_user = User.objects.create_superuser(
            username=admin_username,
            email=admin_email,
            password=admin_password,
            first_name='Administrador',
            last_name='Sistema'
        )
        # Ensure profile exists with admin role
        profile, created = Profile.objects.get_or_create(user=admin_user)
        profile.role = 'admin'
        profile.save()
        print(f'✅ Superuser {admin_username} created successfully')
    else:
        print(f'ℹ️ Superuser {admin_username} already exists')

    # Create demo operario if not exists
    operario_username = os.environ.get('OPERARIO_USERNAME', 'operario')
    operario_email = os.environ.get('OPERARIO_EMAIL', 'operario@textilapp.com')
    operario_password = os.environ.get('OPERARIO_PASSWORD', 'operario123')

    if not User.objects.filter(username=operario_username).exists():
        operario_user = User.objects.create_user(
            username=operario_username,
            email=operario_email,
            password=operario_password,
            first_name='Demo',
            last_name='Operario'
        )
        # Ensure profile exists with operario role
        profile, created = Profile.objects.get_or_create(user=operario_user)
        profile.role = 'operario'
        profile.save()
        print(f'✅ Demo operario {operario_username} created successfully')
    else:
        print(f'ℹ️ Operario {operario_username} already exists')

    # Create demo preparador if not exists
    preparador_username = os.environ.get('PREPARADOR_USERNAME', 'preparador')
    preparador_email = os.environ.get('PREPARADOR_EMAIL', 'preparador@textilapp.com')
    preparador_password = os.environ.get('PREPARADOR_PASSWORD', 'preparador123')

    if not User.objects.filter(username=preparador_username).exists():
        preparador_user = User.objects.create_user(
            username=preparador_username,
            email=preparador_email,
            password=preparador_password,
            first_name='Demo',
            last_name='Preparador'
        )
        # Ensure profile exists with preparador role
        profile, created = Profile.objects.get_or_create(user=preparador_user)
        profile.role = 'preparador'
        profile.save()
        print(f'✅ Demo preparador {preparador_username} created successfully')
    else:
        print(f'ℹ️ Preparador {preparador_username} already exists')
        
except Exception as e:
    print(f"❌ Error during user creation: {e}")
    raise
EOF

echo "🎉 Initialization complete!"

# Initialize sample data if database is empty
echo "📊 Checking for sample data..."
python init_data.py || {
    echo "⚠️ Sample data initialization failed, but continuing deployment..."
}

# Start Gunicorn
echo "Starting Gunicorn..."
exec gunicorn LoginCRUD.wsgi:application \
    --bind 0.0.0.0:8000 \
    --workers 3 \
    --timeout 120 \
    --keep-alive 2 \
    --max-requests 1000 \
    --max-requests-jitter 50 \
    --access-logfile - \
    --error-logfile -