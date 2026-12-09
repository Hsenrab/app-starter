from django.conf import settings
from django.urls import include, path

urlpatterns = [
    path("dev/people/", include("shared.access.urls")),
    path("example/", include("shared.example.urls")),
    path("", include(f"{settings.APP_NAME}.urls")),
]
