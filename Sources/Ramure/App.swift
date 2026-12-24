import AppKit
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let documents = Documents() // le premier créé devient le contrôleur partagé

    private var flash: Flash!, hotKey: HotKey!, taken = false
    private let flashMenu = NSMenu(title: "Raccourci de la saisie éclair"), flashItem = NSMenuItem(title: "Saisie éclair", action: #selector(showFlash), keyEquivalent: "")

    func applicationWillFinishLaunching(_ n: Notification) {
        NSApp.mainMenu = MainMenu.build(self)
        flash = Flash(editors: { [documents] in
            // De la carte du dessus à celle du dessous, puis celles qu'on ne voit pas.
            var l = NSApp.orderedDocuments.compactMap { $0 as? MapDocument }
            for case let d as MapDocument in documents.documents where !l.contains(d) { l.append(d) }
            return l.map { ($0.editor, ($0.displayName as NSString).pathExtension == "ramure" ? ($0.displayName as NSString).deletingPathExtension : $0.displayName) }
        }, fresh: { [documents] in _ = try? documents.add($0, changed: true) })
        hotKey = HotKey { [weak self] in self?.flash.toggle() }
        if let m = NSApp.mainMenu?.items.first?.submenu {
            let choice = NSMenuItem(title: flashMenu.title, action: nil, keyEquivalent: "")
            choice.submenu = flashMenu
            flashItem.target = self
            m.insertItem(flashItem, at: 2); m.insertItem(choice, at: 3); m.insertItem(.separator(), at: 4)
        }
        setHotKey()
    }

    @objc func showFlash() { flash.toggle() }

    /// Réglage « eclair » : rang du raccourci choisi, -1 pour aucun.
    private func setHotKey() {
        let n = UserDefaults.standard.object(forKey: "eclair") as? Int ?? 0, all = HotKey.combos, c = all.indices.contains(n) ? all[n] : nil
        taken = !hotKey.set(c)
        flashItem.keyEquivalent = c?.key ?? ""
        flashItem.keyEquivalentModifierMask = c?.flags ?? []
        flashMenu.removeAllItems()
        for (k, o) in all.enumerated() {
            let i = flashMenu.addItem(withTitle: o.name + (k == n && taken ? " (déjà pris par une autre app)" : ""), action: #selector(pickHotKey(_:)), keyEquivalent: "")
            i.tag = k; i.target = self; i.state = k == n ? .on : .off
        }
        flashMenu.addItem(.separator())
        let none = flashMenu.addItem(withTitle: "Aucun", action: #selector(pickHotKey(_:)), keyEquivalent: "")
        none.tag = -1; none.target = self; none.state = c == nil ? .on : .off
    }
    @objc private func pickHotKey(_ s: NSMenuItem) {
        UserDefaults.standard.set(s.tag, forKey: "eclair")
        setHotKey()
        guard taken else { return }
        let a = NSAlert()
        a.messageText = "Ce raccourci est déjà pris"
        a.informativeText = "Une autre app s'en sert. Choisis-en un autre dans le menu Ramure."
        a.runModal()
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func showGuide() {
        guard let u = Bundle.main.url(forResource: "guide", withExtension: "html", subdirectory: "Guide") else { NSSound.beep(); return }
        NSWorkspace.shared.open(u)
    }

    /// Le canon a pu changer pendant qu'on écrivait ailleurs.
    func applicationDidBecomeActive(_ n: Notification) { Vault.reload() }

    /// Au tout premier lancement, la carte de découverte ; ensuite, une carte vierge.
    func applicationOpenUntitledFile(_ app: NSApplication) -> Bool {
        if !UserDefaults.standard.bool(forKey: "decouverte") {
            UserDefaults.standard.set(true, forKey: "decouverte")
            showTour(nil)
        } else { documents.newDocument(nil) }
        return true
    }

    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        documents.documents.forEach { ($0.windowControllers.first as? MapWindow)?.settle() }
        return .terminateNow
    }

    private lazy var shelf = Shelf { [documents] in _ = try? documents.add($0, changed: false) }
    @objc func showModels(_ sender: Any?) { shelf.show() }

    @objc func showTour(_ sender: Any?) { _ = try? documents.add(MindMap(root: Tour.map), changed: false) }

    @objc func openAny(_ sender: Any?) {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        p.allowedContentTypes = ([MapDocument.typeName].compactMap { UTType($0) }) + (["ramure"] + Formats.foreign).compactMap { UTType(filenameExtension: $0) }
        p.message = "Carte Ramure, Freeplane (.mm), OPML, Markdown ou texte indenté"
        guard p.runModal() == .OK else { return }
        p.urls.forEach(open)
    }

    private func open(_ url: URL) {
        documents.openDocument(withContentsOf: url, display: true) { _, _, e in if let e { NSApp.presentError(e) } }
    }

    // MARK: fichiers récents

    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        for u in documents.recentDocumentURLs {
            let i = m.addItem(withTitle: u.lastPathComponent, action: #selector(openRecent), keyEquivalent: "")
            i.target = self; i.representedObject = u
        }
        if m.items.isEmpty { m.addItem(withTitle: "Aucun", action: nil, keyEquivalent: "") }
        else { m.addItem(.separator()); m.addItem(withTitle: "Effacer la liste", action: #selector(NSDocumentController.clearRecentDocuments(_:)), keyEquivalent: "").target = documents }
    }
    @objc private func openRecent(_ s: NSMenuItem) { if let u = s.representedObject as? URL { open(u) } }
}

enum MainMenu {
    typealias W = MapWindow
    private static func item(_ t: String, _ a: Selector?, _ k: String = "", _ m: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let i = NSMenuItem(title: t, action: a, keyEquivalent: k)
        i.keyEquivalentModifierMask = k.isEmpty ? [] : m
        return i
    }
    private static func menu(_ t: String, _ items: [NSMenuItem]) -> NSMenu {
        let m = NSMenu(title: t)
        items.forEach(m.addItem)
        return m
    }
    private static func sub(_ m: NSMenu) -> NSMenuItem { let i = NSMenuItem(title: m.title, action: nil, keyEquivalent: ""); i.submenu = m; return i }
    private static var bar: NSMenuItem { .separator() }
    private static func arrow(_ c: Int) -> String { String(UnicodeScalar(c)!) }

    private static func colors(_ a: Selector) -> NSMenu {
        let none = item("Couleur de la carte", a)
        return menu("Couleur", [none, bar] + Inks.all.map { ink in
            let i = item(ink.name, a)
            i.representedObject = ink.css
            i.image = NSImage(size: NSSize(width: 14, height: 14), flipped: false) { r in NSColor(css: ink.css)!.setFill(); NSBezierPath(ovalIn: r.insetBy(dx: 1, dy: 1)).fill(); return true }
            return i
        })
    }

    /// Clic droit sur une flèche.
    static func arrow() -> NSMenu {
        menu("Flèche", [item("Texte…", #selector(W.labelArrow)), item("Inverser", #selector(W.reverseArrow)), item("Double sens", #selector(W.bothArrow)),
                        sub(colors(#selector(W.colorArrow(_:)))), sub(signals("Câble", "Simple flèche", #selector(W.cableKind(_:)))), bar, item("Supprimer la flèche", #selector(W.deleteArrow))])
    }

    private static func signals(_ t: String, _ none: String, _ a: Selector) -> NSMenu {
        menu(t, [item(none, a)] + Signal.allCases.map { let i = item($0.label, a); i.representedObject = $0.rawValue; return i })
    }

    /// Menu de la loupe : filtre et critères.
    static func search(_ w: MapWindow) -> NSMenu {
        let f = item("N'afficher que les résultats", #selector(W.toggleFilter))
        let tokens = [("Faites", "#fait"), ("À faire", "#afaire"), ("Voyant allumé", "#voyant"), ("Avec note", "#note"), ("Avec lien", "#lien"), ("Avec image", "#image"), ("Voilées", "#voile"), ("Liées au canon", "#canon"), ("Qui divergent du canon", "#divergence"), ("Modules", "#module"), ("Avec son", "#son"), ("Avec durée", "#durée"), ("Avec tampon", "#tampon")].map { t -> NSMenuItem in
            let i = item(t.0, #selector(W.addToken(_:))); i.representedObject = t.1; return i
        }
        let m = menu("Chercher", [f, bar] + tokens)
        m.items.forEach { $0.target = w }
        return m
    }

    /// Le menu « Idée », aussi servi au clic droit.
    static func idea() -> NSMenu {
        menu("Idée", [
            item("Ajouter un enfant (Tab)", #selector(W.addChild)), item("Ajouter une sœur (Retour)", #selector(W.addSister)),
            item("Modifier le texte", #selector(W.editIdea), "\r"), item("Dupliquer la branche", #selector(W.duplicateIdea), "d"), bar,
            item("Relier par une flèche", #selector(W.linkIdeas), "j"), item("Réunir sous une accolade", #selector(W.summarize), "j", [.command, .shift]), item("Défaire l'accolade", #selector(W.dropBrace)), item("Ajouter une image…", #selector(W.insertImage), "i", [.command, .shift]),
            item("Retirer l'image", #selector(W.removeImage)), bar,
            item("Ajouter un son…", #selector(W.insertSound), "a", [.command, .shift]), item("Écouter le son (⇧Espace)", #selector(W.playSound)),
            item("Retirer le son", #selector(W.removeSound)), item("Durée prévue…", #selector(W.setTime), "d", [.command, .shift]), bar,
            item("Voiler", #selector(W.toggleVeil)), item("Voyant", #selector(W.toggleLamp), "l"), item("Fait", #selector(W.toggleDone), "k"),
            item("Fiche : note, détail, attributs, lien", #selector(W.toggleNote), "i"), item("Ouvrir le lien", #selector(W.openLink), "o", [.command, .shift]),
            item("Copier l'adresse de l'idée", #selector(W.copyAddress)), bar,
            item("Replier la branche", #selector(W.toggleFold)), item("Isoler la branche", #selector(W.isolateBranch), "b", [.command, .option]),
            item("Ouvrir la branche dans une nouvelle carte", #selector(W.branchToMap)), bar,
            item("Monter", #selector(W.moveUp2), arrow(NSUpArrowFunctionKey)), item("Descendre", #selector(W.moveDown2), arrow(NSDownArrowFunctionKey)),
            item("Déplacer vers la gauche", #selector(W.moveLeft2), arrow(NSLeftArrowFunctionKey)),
            item("Déplacer vers la droite", #selector(W.moveRight2), arrow(NSRightArrowFunctionKey)),
            item("Remettre à sa place", #selector(W.putBack)), item("Trier les enfants", #selector(W.sortChildren)), item("Scinder par lignes", #selector(W.splitIdea)), item("Fusionner les idées choisies", #selector(W.joinIdeas)), bar,
            item("Supprimer", #selector(NSText.delete(_:))),
        ])
    }

    static func build(_ d: AppDelegate) -> NSMenu {
        let recent = NSMenu(title: "Ouvrir l'élément récent")
        recent.delegate = d
        let exports = menu("Exporter", [("PDF…", "pdf"), ("Image PNG…", "png"), ("Carte qui pousse, GIF animé…", "gif"), ("Page web…", "html"), ("Markdown…", "md"), ("Texte indenté…", "txt"), ("Freeplane (.mm)…", "mm"), ("OPML…", "opml")].map {
            let i = item($0.0, #selector(W.export(_:))); i.representedObject = $0.1; return i
        })
        let open = item("Ouvrir…", #selector(AppDelegate.openAny), "o"), tour = item("Carte de découverte", #selector(AppDelegate.showTour))
        let guide = item("Guide de Ramure", #selector(AppDelegate.showGuide), "?")
        let models = item("Nouvelle carte d'après un modèle…", #selector(AppDelegate.showModels), "n", [.command, .shift])
        open.target = d; tour.target = d; guide.target = d; models.target = d
        let levels = [1, 2, 3, 0].map { n -> NSMenuItem in
            let i = item(n == 0 ? "Tout déplier" : "Afficher \(n) niveau\(n > 1 ? "x" : "")", #selector(W.showLevels(_:)), "\(n)", n == 0 ? [.command, .option] : .command)
            i.tag = n
            return i
        }
        let window = menu("Fenêtre", [item("Placer dans le Dock", #selector(NSWindow.performMiniaturize(_:)), "m"), item("Réduire/agrandir", #selector(NSWindow.performZoom(_:)))])
        NSApp.windowsMenu = window
        return menu("", [
            sub(menu("Ramure", [
                item("À propos de Ramure", #selector(NSApplication.orderFrontStandardAboutPanel(_:))), bar,
                item("Masquer Ramure", #selector(NSApplication.hide(_:)), "h"), item("Masquer les autres", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]), bar,
                item("Quitter Ramure", #selector(NSApplication.terminate(_:)), "q"),
            ])),
            sub(menu("Fichier", [
                item("Nouvelle carte", #selector(NSDocumentController.newDocument(_:)), "n"), models, open, sub(recent), bar,
                item("Fermer", #selector(NSWindow.performClose(_:)), "w"), item("Enregistrer…", #selector(NSDocument.save(_:)), "s"),
                item("Dupliquer", #selector(NSDocument.duplicate(_:)), "s", [.command, .shift]), item("Enregistrer comme modèle…", #selector(W.saveModel)), item("Renommer…", #selector(NSDocument.rename(_:))),
                item("Déplacer vers…", #selector(NSDocument.move(_:))), item("Revenir à la version enregistrée", #selector(NSDocument.revertToSaved(_:))), bar, sub(exports), item("Imprimer…", #selector(NSDocument.printDocument(_:)), "p"),
            ])),
            sub(menu("Édition", [
                item("Annuler", Selector(("undo:")), "z"), item("Rétablir", Selector(("redo:")), "z", [.command, .shift]), bar,
                item("Couper", #selector(NSText.cut(_:)), "x"), item("Copier", #selector(NSText.copy(_:)), "c"), item("Coller", #selector(NSText.paste(_:)), "v"),
                item("Tout sélectionner", #selector(NSText.selectAll(_:)), "a"), bar, item("Chercher", #selector(W.startSearch), "f"),
                item("N'afficher que les résultats", #selector(W.toggleFilter), "f", [.command, .option]), item("Remplacer…", #selector(W.replaceText), "f", [.command, .shift]),
            ])),
            sub(idea()),
            sub(menu("Style", [
                item("Boîte à styles", #selector(W.toggleStyles), "t"), bar, item("Gras", #selector(W.toggleBold2), "b"),
                item("Texte plus grand", #selector(W.biggerText), "+", [.command, .option]), item("Texte plus petit", #selector(W.smallerText), "-", [.command, .option]), bar,
                item("Une couleur par branche", #selector(W.colorBranches)), item("Effacer la mise en forme", #selector(W.clearLook)),
            ])),
            sub(menu("Canon", [
                item("Lier à une fiche…", #selector(W.linkCanon), "k", [.command, .shift]), item("Reconnaître les noms de la branche", #selector(W.matchCanon)),
                item("Voir la fiche et ce qui diverge", #selector(W.showCanon), "k", [.command, .option]), item("Délier", #selector(W.unlinkCanon)), bar,
                item("Dossier du canon…", #selector(W.pickVault)), item("Relire le dossier", #selector(W.rereadCanon)),
            ])),
            sub(menu("Patch", [
                item("Mode patch", #selector(W.togglePatch), "c", [.command, .option]), sub(signals("Prochain câble", "Deviner", #selector(W.setSignal(_:)))), bar,
                sub(menu("Ajouter un module", Patch.modules.enumerated().map { let i = item($1.name, #selector(W.addModule(_:))); i.tag = $0; return i })),
                item("Prises du module…", #selector(W.editJacks)), bar, item("Feuille de patch…", #selector(W.patchSheet)),
            ])),
            sub(menu("Jeu", [
                item("Écran du MJ", #selector(W.toggleDeck), "r", [.command, .option]), bar,
                item("Tirer au sort, lancer le dé écrit", #selector(W.rollDice), "r"), item("Pile ou face", #selector(W.flipCoin), "r", [.command, .shift]), item("Lancer des dés…", #selector(W.rollFormula)), bar,
                item("Entrer en combat", #selector(W.enterCombat)), item("Tour suivant", #selector(W.nextTurn), "t", [.command, .shift]), item("Finir le combat", #selector(W.endCombat)), item("Ajouter une jauge…", #selector(W.addGauge)), bar,
                item("Voiler", #selector(W.toggleVeil), "e"),
                item("Vue des joueurs", #selector(W.togglePlayers), "j", [.command, .option]), item("Montrer en grand aux joueurs", #selector(W.showBig), "m", [.command, .shift]),
                item("Rideau sur l'écran des joueurs", #selector(W.toggleCurtain), "b", [.command, .shift]), item("Montrer les lancers aux joueurs", #selector(W.toggleOpenDice)), bar,
                item("Ranger le journal dans la carte", #selector(W.keepJournal)),
            ])),
            sub(menu("Affichage", [
                item("Raconter la carte", #selector(W.tellStory), "p", [.command, .shift]), item("Conducteur", #selector(W.toggleConductor), "p", [.command, .option]), bar,
                item("Voir toute la carte", #selector(W.fitMap), "0"), item("Agrandir", #selector(W.zoomIn), "+"), item("Réduire", #selector(W.zoomOut), "-"), bar,
                item("Idée précédente", #selector(W.goBack), "["), item("Idée suivante", #selector(W.goForward), "]"), bar,
            ] + levels + [bar, item("Pose libre", #selector(W.toggleLoose), "l", [.command, .option]), item("Tout remettre en place", #selector(W.putAllBack)), item("Branches des deux côtés", #selector(W.toggleSides)), bar, item("Touches Jeu, Patch et Antenne", #selector(W.toggleExtras)), item("Papier de nuit", #selector(W.toggleNight), "n", [.command, .option]), bar,
                          item("Plein écran", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])])),
            sub(window), sub(menu("Aide", [guide, tour])),
        ])
    }
}

/// Carte montrée au premier lancement : elle explique l'outil en étant l'outil.
enum Tour {
    static var map: Idea {
        Idea("Ramure,\nune idée en appelle une autre", [
            Idea("Écrire", [
                Idea("Tab : une idée enfant"), Idea("Retour : une idée sœur"), Idea("⇧⌘N part d'un modèle"),
                Idea("⌃⌥I note une idée depuis n'importe quelle app"), Idea("Taper remplace, F2 modifie", [Idea("Échap abandonne"), Idea("⇧ Retour va à la ligne")]),
            ]),
            Idea("Ranger", [
                Idea("Glisser une idée emporte toute sa branche"), Idea("⇧ pendant le glisser : elle reste où tu la poses"), Idea("⌘ + clic en choisit plusieurs, ⇧ + glisser les entoure"),
                Idea("⇧⌘J réunit les idées choisies sous une accolade"), Idea("Espace replie la branche", [Idea("⌘1 ⌘2 ⌘3 règlent la profondeur")]),
            ]),
            Idea("Marquer", [
                Idea("Le voyant dit « important »", lamp: true), Idea("Une idée faite se raye", done: true),
                Idea("Chaque idée a sa note", note: "Ouvre la fiche avec ⌘I.\n\nIci tu peux écrire long, la carte reste lisible."),
            ]),
            Idea("Habiller", [
                Idea("⌘T ouvre la boîte à styles"), Idea("⌘J tire une flèche vers une autre idée"), Idea("Glisse ou colle une image sur une idée"),
            ]),
            Idea("Passer à l'antenne", [
                Idea("Dépose un son sur une idée, ⇧Espace l'écoute"), Idea("⇧⌘D donne une durée"), Idea("⌥⌘P déroule la carte au chronomètre"),
            ]),
            Idea("Mener une partie", [
                Idea("⌘E voile une branche, ⌥⌘J ouvre la vue des joueurs"), Idea("⌥⌘R ouvre l'écran du MJ : dés, combat, journal"), Idea("⌘R tire au sort parmi les enfants"), Idea("⇧⌘R : pile ou face entre deux idées"), Idea("Un attribut « PV : 7/10 » devient une jauge"),
            ]),
            Idea("Brancher, vérifier", [
                Idea("⌥⌘C passe en mode patch : tire un câble d'une prise à l'autre"), Idea("⇧⌘K lie une idée à une fiche ; un carré rouge dit qu'elle diverge"),
            ]),
            Idea("Se déplacer", [
                Idea("Deux doigts pour glisser, pincer pour zoomer"), Idea("⌘0 cadre toute la carte"), Idea("⌘F cherche, Retour passe au suivant"), Idea("⇧⌘P raconte la carte en plein écran"),
            ]),
            Idea("Échanger", [
                Idea("Ouvre Freeplane, OPML, Markdown"), Idea("Exporte en PDF et PNG"), Idea("Colle un texte indenté : il devient une branche"),
            ]),
        ])
    }
}
