from django.urls import path

from . import views as v

app_name = 'panel'
urlpatterns = [
    path('', v.overview, name='overview'),
    path('login/', v.sign_in, name='login'),
    path('logout/', v.sign_out, name='logout'),
    path('forgot/', v.forgot, name='forgot'),
    path('people/', v.people, name='people'),
    path('people/<int:pk>/', v.person, name='person'),
    path('people/<int:pk>/payment/', v.payment_add, name='payment_add'),
    path('people/<int:pk>/<slug:action>/', v.person_action, name='person_action'),
    path('servers/', v.servers, name='servers'),
    path('servers/add/', v.server_edit, name='server_add'),
    path('servers/<int:pk>/', v.server, name='server'),
    path('servers/<int:pk>/edit/', v.server_edit, name='server_edit'),
    path('servers/<int:pk>/<slug:action>/', v.server_action, name='server_action'),
    path('plans/', v.plans, name='plans'),
    path('plans/add/', v.plan_edit, name='plan_add'),
    path('plans/<int:pk>/', v.plan_edit, name='plan'),
    path('payments/', v.payments, name='payments'),
    path('payments/download/', v.payments_csv, name='payments_csv'),
    path('payments/<int:pk>/refund/', v.payment_refund, name='payment_refund'),
    path('pages/', v.pages, name='pages'),
    path('pages/<int:pk>/', v.page_edit, name='page'),
    path('activity/', v.activity, name='activity'),
    path('settings/', v.site_settings, name='settings'),
    path('staff/', v.staff_list, name='staff'),
    path('staff/<int:pk>/', v.staff_role, name='staff_role'),
]
