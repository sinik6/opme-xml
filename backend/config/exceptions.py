import logging

from rest_framework import status
from rest_framework.response import Response
from rest_framework.views import exception_handler

logger = logging.getLogger(__name__)

def custom_exception_handler(exc, context):
    response = exception_handler(exc, context)
    
    if response is not None:
        custom_response = {
            'error': {
                'code': response.status_code,
                'message': 'Erro na requisição',
                'details': response.data,
            }
        }
        response.data = custom_response
        logger.warning(f'API Error: {response.status_code} - {response.data}')
    else:
        logger.exception('Unhandled exception', exc_info=exc)
        response = Response(
            {'error': {'code': 500, 'message': 'Erro interno do servidor', 'details': {}}},
            status=status.HTTP_500_INTERNAL_SERVER_ERROR
        )
    
    return response