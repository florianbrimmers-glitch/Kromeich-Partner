"""Eine Webseite in Textstücke und Tabellen zerlegen – nur Standardbibliothek.

Mit einem Parser statt mit regulären Ausdrücken: Ein Ausdruck über ganze Seiten lief sich beim
Bau an 250-KB-Seiten fest (22.12.2026)."""
from __future__ import annotations

from html.parser import HTMLParser

_STUMM = {"script", "style", "noscript", "svg", "template"}
_ZELLE = {"td", "th"}


class _Leser(HTMLParser):
    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.texte: list[str] = []
        self.tabellen: list[list[list[str]]] = []
        self._stumm = 0
        self._zelle: list[str] | None = None

    def handle_starttag(self, tag: str, attrs) -> None:
        if tag in _STUMM:
            self._stumm += 1
        elif tag == "table":
            self.tabellen.append([])
        elif tag == "tr" and self.tabellen:
            self.tabellen[-1].append([])
        elif tag in _ZELLE and self.tabellen:
            if not self.tabellen[-1]:
                self.tabellen[-1].append([])
            self._zelle = []

    def handle_endtag(self, tag: str) -> None:
        if tag in _STUMM and self._stumm:
            self._stumm -= 1
        elif tag in _ZELLE and self._zelle is not None:
            # Leere Zellen bleiben stehen: sonst rutschen bei CTP die Spalten („02“ hat keine Halle)
            self.tabellen[-1][-1].append(" ".join(self._zelle))
            self._zelle = None

    def handle_data(self, data: str) -> None:
        # „Duisburg\u200b“: GARBE liefert unsichtbare Zeichen in der Anschrift
        text = " ".join(data.replace("\u200b", "").replace("\xad", "").split())
        if not text or self._stumm:
            return
        self.texte.append(text)
        if self._zelle is not None:
            self._zelle.append(text)


def lies(html: str) -> tuple[list[str], list[list[list[str]]]]:
    """(sichtbare Textstücke in Reihenfolge, Tabellen als Zeilen von Zellen)."""
    leser = _Leser()
    leser.feed(html)
    leser.close()
    return leser.texte, [[zeile for zeile in tabelle if zeile] for tabelle in leser.tabellen]


def nach(texte: list[str], marke: str, versatz: int = 1) -> str | None:
    """Das Textstück hinter einer Beschriftung („Verfügbar“ → „ab sofort“)."""
    try:
        return texte[texte.index(marke) + versatz]
    except (ValueError, IndexError):
        return None
