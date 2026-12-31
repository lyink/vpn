class ContentSecurityPolicy:
    """Everything the pages use comes from this site, so nothing else may load."""

    def __init__(self, get_response):
        self.get_response = get_response

    def __call__(self, request):
        response = self.get_response(request)
        response.headers.setdefault('Content-Security-Policy',
                                    "default-src 'self'; img-src 'self' data:; object-src 'none'; base-uri 'none'; "
                                    "form-action 'self'; frame-ancestors 'none'")
        if request.path.startswith(('/panel/', '/reset/')):
            response.headers.setdefault('Cache-Control', 'no-store')
        return response
