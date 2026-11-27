#!/usr/bin/env python3
"""Build doc/Tang_Primer_20K_Image_Lab_Design_and_Architecture.pdf from architecture.html.

Needs WeasyPrint and the fonts Roboto, Roboto Slab, Roboto Condensed, Roboto Mono.
The table of contents is generated here from the chapter and section headings;
page numbers, figure and table numbers are filled in by WeasyPrint (CSS counters).
"""
import html, os, re, sys
from weasyprint import HTML

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, '..', 'Tang_Primer_20K_Image_Lab_Design_and_Architecture.pdf')


def strip(s):
    return html.unescape(re.sub(r'<[^>]+>', '', s)).strip()


def make_toc(src):
    out, chap, app, open_sub = ['<ul class="toc">'], 0, 0, False
    for m in re.finditer(r'<section class="chapter( appendix)?">|<h([12]) id="([^"]+)">(.*?)</h\2>', src, re.S):
        if m.group(0).startswith('<section'):
            is_app = bool(m.group(1))
            continue
        level, hid, text = m.group(2), m.group(3), strip(m.group(4))
        if level == '1':
            if open_sub:
                out.append('</ul></li>')
            if is_app:
                app += 1
                label = 'Appendix %s. %s' % (chr(64 + app), text)
            else:
                chap += 1
                label = 'Chapter %d. %s' % (chap, text)
            sec = 0
            out.append('<li><a href="#%s">%s</a><ul>' % (hid, html.escape(label)))
            open_sub = True
        else:
            sec += 1
            out.append('<li><a href="#%s">%d.%d. %s</a></li>' % (hid, chap, sec, html.escape(text)))
    if open_sub:
        out.append('</ul></li>')
    out.append('</ul>')
    return '\n'.join(out)


def main():
    src = open(os.path.join(HERE, 'architecture.html'), encoding='utf-8').read()
    src = src.replace('<div id="toc"></div>', make_toc(src))
    out = sys.argv[1] if len(sys.argv) > 1 else OUT
    HTML(string=src, base_url=HERE + '/').write_pdf(out)
    print('wrote', os.path.normpath(out))


if __name__ == '__main__':
    main()
