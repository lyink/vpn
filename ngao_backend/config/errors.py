from rest_framework.views import exception_handler as drf_handler


def exception_handler(exc, context):
    """The app shows one line, so every error answers with one "detail"."""
    response = drf_handler(exc, context)
    if response is None:
        return None
    data = response.data
    while not isinstance(data, str) and data:
        data = data.get('detail') or next(iter(data.values())) if isinstance(data, dict) else data[0]
    response.data = {'detail': str(data) if data else 'Something went wrong. Please try again.'}
    return response
