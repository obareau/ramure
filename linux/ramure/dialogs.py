"""Les petites questions posées par-dessus la fenêtre."""
from PyQt6.QtCore import Qt
from PyQt6.QtWidgets import QDialog, QDialogButtonBox, QLabel, QLineEdit, QListWidget, QListWidgetItem, QMessageBox, QTextBrowser, QVBoxLayout

from .theme import mono


def tell(parent, title, info=""):
    choose(parent, title, info, ["Fermer"])

def choose(parent, title, info, buttons, detail=None, wide=560, tall=280):
    """Rend le rang du bouton choisi ; 0, le premier, si on ferme la fenêtre."""
    if detail is None:
        b = QMessageBox(parent)
        b.setWindowTitle("Ramure")
        b.setText(f"<b>{_safe(title)}</b>")
        b.setInformativeText(_safe(info))
        l = [b.addButton(t, QMessageBox.ButtonRole.RejectRole if k == 0 else QMessageBox.ButtonRole.AcceptRole) for k, t in enumerate(buttons)]
        b.setEscapeButton(l[0])
        b.setDefaultButton(l[-1])
        b.exec()
        return l.index(b.clickedButton()) if b.clickedButton() in l else 0
    d, box = _frame(parent, title, info)
    t = QTextBrowser()
    t.setFont(mono(12))
    t.setMinimumSize(wide, tall)
    if detail.startswith("<"): t.setHtml(detail)
    else: t.setPlainText(detail)
    box.addWidget(t)
    chosen, bar = [0], QDialogButtonBox()
    for k, s in enumerate(buttons):
        b = bar.addButton(s, QDialogButtonBox.ButtonRole.RejectRole if k == 0 else QDialogButtonBox.ButtonRole.ActionRole)
        def hit(_=False, k=k): chosen[0] = k; d.accept()
        b.clicked.connect(hit)
    box.addWidget(bar)
    d.exec()
    return chosen[0]

def _safe(s): return s.replace("&", "&amp;").replace("<", "&lt;").replace("\n", "<br>")

def _frame(parent, title, info):
    d = QDialog(parent)
    d.setWindowTitle(title.split("\n")[0][:80])
    box = QVBoxLayout(d)
    box.setSpacing(10)
    h = QLabel(f"<b>{_safe(title)}</b>")
    h.setWordWrap(True)
    box.addWidget(h)
    if info:
        l = QLabel(info)
        l.setTextFormat(Qt.TextFormat.PlainText)
        l.setWordWrap(True)
        l.setMinimumWidth(340)
        box.addWidget(l)
    return d, box

def _buttons(d, box, ok):
    b = QDialogButtonBox()
    yes = b.addButton(ok, QDialogButtonBox.ButtonRole.AcceptRole)
    b.addButton("Annuler", QDialogButtonBox.ButtonRole.RejectRole)
    b.accepted.connect(d.accept)
    b.rejected.connect(d.reject)
    yes.setDefault(True)
    box.addWidget(b)
    return yes

def ask(parent, title, info, value=""):
    """Le texte saisi, ou None si on renonce."""
    r = ask_many(parent, title, info, [(value, "")])
    return r and r[0]

def ask_many(parent, title, info, fields, ok="OK"):
    d, box = _frame(parent, title, info)
    l = []
    for v, hint in fields:
        f = QLineEdit(v)
        f.setPlaceholderText(hint)
        box.addWidget(f)
        l.append(f)
    _buttons(d, box, ok)
    l[0].setFocus()
    l[0].end(False) if l[0].text() == "-" else l[0].selectAll()
    return [f.text().strip() for f in l] if d.exec() else None

def pick_card(parent, lib, text, title):
    """Le choix d'une fiche du canon, avec recherche."""
    d, box = _frame(parent, "Lier au canon", f"La fiche dont parle « {title[:60]} ».")
    f, l = QLineEdit(text), QListWidget()
    f.setPlaceholderText("Nom, alias ou dossier")
    f.setClearButtonEnabled(True)
    l.setFont(mono(12))
    l.setMinimumSize(520, 260)
    l.setAccessibleName("Fiches")
    box.addWidget(f)
    box.addWidget(l)
    yes = _buttons(d, box, "Lier")
    def fill():
        l.clear()
        for c in lib.search(f.text())[:300]:
            i = QListWidgetItem("   ·   ".join(x for x in (c.name, c.kind, c.status) if x))
            i.setToolTip(c.path)
            i.setData(Qt.ItemDataRole.UserRole, c)
            l.addItem(i)
        l.setCurrentRow(0)
        yes.setEnabled(l.count() > 0)
    f.textChanged.connect(fill)
    l.itemDoubleClicked.connect(d.accept)
    keys = f.keyPressEvent
    def press(e):
        # Les flèches parcourent la liste sans quitter le champ.
        if e.key() in (Qt.Key.Key_Up, Qt.Key.Key_Down): l.setCurrentRow(max(0, min(l.count() - 1, l.currentRow() + (1 if e.key() == Qt.Key.Key_Down else -1))))
        else: keys(e)
    f.keyPressEvent = press
    fill()
    if not l.count(): f.clear()
    f.setFocus()
    f.selectAll()
    return l.currentItem().data(Qt.ItemDataRole.UserRole) if d.exec() and l.currentItem() else None
