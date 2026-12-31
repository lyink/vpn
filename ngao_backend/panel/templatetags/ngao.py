import math
import re
from pathlib import Path

from django import template
from django.templatetags.static import static
from django.utils.html import escape, format_html, format_html_join
from django.utils.safestring import mark_safe

from .worldmap import LAND

register = template.Library()
FLAGS = {p.stem for p in (Path(__file__).parent.parent / 'static/panel/flags').glob('*.png')}

ICONS = {
    'overview': 'M3 11l9-8 9 8M5.500 9.500V20h13V9.500M12 20v-5',
    'people': 'M9 11a4 4 0 1 0 0-8 4 4 0 0 0 0 8ZM2 20c.6-3.600 3.300-5.500 7-5.500s6.400 1.900 7 5.500M16 3.500a4 4 0 0 1 0 7M18.500 14.800c2 .8 3.200 2.600 3.500 5.200',
    'servers': 'M4 4h16v6H4zM4 14h16v6H4zM8 7h.01M8 17h.01',
    'plans': 'M12 2.500C17 6 19.500 9 19.500 12S17 18 12 21.500C7 18 4.500 15 4.500 12S7 6 12 2.500ZM12 8v8',
    'payments': 'M3 6h18v12H3zM3 10h18M7 15h3',
    'pages': 'M6 3h9l4 4v14H6zM9 12h7M9 16h7',
    'activity': 'M12 7v5l3.500 2M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18Z',
    'settings': 'M3 7h9M19 7h2M3 17h2M12 17h9M15.500 10a3 3 0 1 0 0-6 3 3 0 0 0 0 6ZM8.500 20a3 3 0 1 0 0-6 3 3 0 0 0 0 6Z',
    'staff': 'M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8ZM4.500 20.500c.8-3.600 3.700-5.500 7.500-5.500s6.700 1.900 7.500 5.500',
    'theme': 'M12 3a9 9 0 1 0 9 9c-4 2-9-1-9-9Z', 'out': 'M14 4h5v16h-5M4 12h11M11 8l4 4-4 4',
    'search': 'M10.500 17a6.500 6.500 0 1 0 0-13 6.500 6.500 0 0 0 0 13ZM15.500 15.500L20 20',
    'menu': 'M4 7h16M4 12h16M4 17h16', 'alert': 'M12 4l9 16H3ZM12 10v4M12 17h.01', 'check': 'M4 12.500l5 5L20 6.500',
}


@register.simple_tag
def icon(name, size=20):
    return format_html('<svg class="icon" width="{0}" height="{0}" viewBox="0 0 24 24" aria-hidden="true"><path d="{1}"/></svg>', size, ICONS[name])


@register.simple_tag
def mark(width=24):
    return format_html(
        '<svg width="{}" height="{}" viewBox="0 0 48 64" aria-hidden="true">'
        '<path d="M24 2C38 12 44 22 44 32S38 52 24 62C10 52 4 42 4 32S10 12 24 2Z" fill="#00E5A0"/>'
        '<path d="M24 13C30 19 32 25 32 32S30 45 24 51C18 45 16 39 16 32S18 19 24 13Z" fill="#0B1220"/>'
        '<g fill="#00E5A0"><circle cx="24" cy="23" r="2.5"/><circle cx="24" cy="32" r="2.5"/><circle cx="24" cy="41" r="2.5"/></g></svg>',
        width, round(width * 4 / 3))


@register.simple_tag
def flag(code, size=28):
    if code in FLAGS:
        return format_html('<img class="flag" src="{}" alt="" width="{}" height="{}">', static(f'panel/flags/{code}.png'), size, size)
    return format_html('<span class="flag code">{}</span>', code.upper())


@register.filter
def data(n):
    for size, unit in ((10 ** 12, 'TB'), (10 ** 9, 'GB'), (10 ** 6, 'MB')):
        if n >= size:
            return f'{n / size:.1f}'.removesuffix('.0') + f' {unit}' if n < size * 100 else f'{n / size:.0f} {unit}'
    return f'{math.ceil(n / 1000)} KB'


@register.simple_tag
def beads(percent):
    """Load as five beads, the way the app shows it."""
    dots = format_html_join('', '<circle cx="{}" cy="6" r="4"{}/>',
                            ((6 + i * 12, mark_safe(' class="full"') if i < math.ceil(percent / 20) else '') for i in range(5)))
    return format_html('<svg class="beads" width="60" height="12" viewBox="0 0 60 12" role="img" aria-label="{}% busy">{}</svg>', percent, dots)


@register.inclusion_tag('panel/_map.html')
def server_map(servers):
    points = []
    for s in servers:
        x, y = (s.longitude + 130) / 285 * 390, (76 - s.latitude) / 4.385 * 6
        if 0 <= x <= 390 and 0 <= y <= 180:
            points.append({'server': s, 'x': round(x, 1), 'y': round(y, 1), 'ring': round(5 + min(s.connected / max(s.capacity, 1), 1) * 6, 1)})
    return {'land': LAND, 'points': points}


@register.inclusion_tag('panel/_chart.html')
def traffic_chart(days):
    """One bar a day. The height is that day's data for everyone together."""
    top = max((n for _, n in days), default=0) or 10 ** 9
    step = 10 ** math.floor(math.log10(top))
    step = next(step * m for m in (.5, 1, 2, 5) if top / (step * m) <= 4)
    ceiling = math.ceil(top / step) * step
    left, right, base, height = 68, 760, 200, 180
    wide = (right - left) / len(days)
    return {
        'left': left, 'right': right, 'days': days,
        'grid': [{'y': round(base - height * step * i / ceiling, 1), 'label': data(step * i) if i else '0'} for i in range(round(ceiling / step) + 1)],
        'bars': [{'x': round(left + wide * i + 3, 1), 'mid': round(left + wide * (i + .5), 1), 'slot': round(left + wide * i, 1),
                  'w': round(wide - 6, 1), 'slot_w': round(wide, 1), 'h': round(height * n / ceiling, 1), 'y': round(base - height * n / ceiling, 1),
                  'day': d, 'bytes': n, 'last': i == len(days) - 1, 'label': (len(days) - 1 - i) % 2 == 0} for i, (d, n) in enumerate(days)]}


@register.filter
def prose(text):
    """Plain text to paragraphs, with # for headings. Everything is escaped."""
    out = []
    for block in re.split(r'\n\s*\n', text.replace('\r\n', '\n').strip()):
        lines = block.split('\n')
        if lines[0].startswith('#'):
            out.append(f'<h2>{escape(lines.pop(0).lstrip("# "))}</h2>')
        if lines:
            out.append('<p>' + '<br>'.join(escape(x) for x in lines) + '</p>')
    return mark_safe(''.join(out))


@register.simple_tag(takes_context=True)
def current(context, *names):
    match = context['request'].resolver_match
    return mark_safe(' aria-current="page"') if match and match.url_name in names else ''


@register.filter
def can(user, role):
    return user.can(role)


@register.filter
def kind(field):
    return field.field.widget.__class__.__name__.lower()
