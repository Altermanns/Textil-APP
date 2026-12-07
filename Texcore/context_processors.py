import os
import socket


def app_version_info(request):
    return {
        'app_version': os.environ.get('APP_VERSION', 'v1'),
        'pod_name': socket.gethostname(),
        'rollout_mode': os.environ.get('ROLLOUT_MODE', 'false').lower() == 'true',
    }
