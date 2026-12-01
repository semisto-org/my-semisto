require "application_system_test_case"

# ISC-1065→1067 (#1169) puis ISC-1437→1446 (2026-09-21) — LES NOTES PAR POINT,
# AU NAVIGATEUR, CO-ÉDITÉES.
#
# Le geste que Michael décrit le 2026-09-09 : pendant la réunion, on clique sur
# un point, une modale s'ouvre, on écrit, tout le monde voit. Et le 2026-09-21,
# après le premier CA : « un participant prenait note, puis un autre prenait la
# plume et ses modifications étaient écrasées ». Il n'y a plus de plume : un
# document Yjs par point, ProseMirror dessus, ActionCable dessous.
#
# ── COMMENT CE BANC ÉCRIT ────────────────────────────────────────────────────
# Par la VRAIE porte de l'éditeur : la vue ProseMirror (`view.dispatch` d'une
# transaction `insertText`), exposée sur l'élément par le contrôleur
# (`element.collabNote`). Jamais un clic synthétique ni un `send_keys` sur un
# contenteditable, perdus sous charge (repère #1073). Ce que ce banc prouve,
# c'est la CO-ÉDITION (deux sessions), la persistance HTML, le suivi du point
# en cours et la tenue de la page — pas la saisie clavier de ProseMirror.
#
# Sert aussi de banc de captures (desktop 1440 · mobile 390).
class AgendaNotesTest < ApplicationSystemTestCase
  setup do
    @orga = users(:one)
    @lecteur = users(:two)
    @hub = hubs(:wallonie)
    @orga.memberships.find_by(hub: @hub).update!(created_at: 10.years.ago)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga)
    [ @orga, @lecteur ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga).root_recording
    type = @hub.meeting_types.create!(name: "Point Academy")
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 1.hour.ago, ends_at: 2.hours.from_now, meeting_type: type),
      title: "Point Academy — septembre")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @orga.id ])
    @entry.designate_participants!([ @orga.id, @lecteur.id ])

    Current.user = @orga
    @meteo = @entry.agenda_items.create!(kind: "point", title: "Météo et tour d'ouverture", duration_minutes: 15, position: 0)
    @budget = @entry.agenda_items.create!(kind: "point", title: "Budget pépinière", duration_minutes: 30, position: 1)
    @pause = @entry.agenda_items.create!(kind: "pause", duration_minutes: 20, position: 2)
    Current.user = nil

    @entry.start_meeting!(@orga)
    @entry.move_to_agenda_item!(@meteo, @orga)
  end

  test "ouvrir la modale d'un point, écrire, fermer — l'extrait et la pastille arrivent dans la ligne" do
    sign_in_as @orga
    visit schedule_entry_path(@recording)
    assert_selector "[data-testid=agenda-section]", wait: ATTENTE_SERVEUR

    # Aucune note nulle part, et la PAUSE n'a pas de porte.
    assert_selector "#row_agenda_item_#{@budget.id} [data-testid=agenda-item-notes]"
    assert_no_selector "#row_agenda_item_#{@pause.id} [data-testid=agenda-item-notes]"

    js_click "#row_agenda_item_#{@budget.id} [data-testid=agenda-item-notes]"
    assert_selector "[data-testid=agenda-note-modal]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=agenda-note-title]", text: "Budget pépinière"
    editeur_collab_pret!("agenda-note")

    ecrire!("agenda-note", "Trois cents plants commandés chez Bio-Forêt.")

    # LA PREUVE DU DIRECT : rien n'a été rechargé, et pourtant la LIGNE de
    # l'ordre du jour porte maintenant la pastille et l'extrait — ils arrivent
    # par la diffusion Turbo du modèle, chez tout le monde.
    assert_selector "#row_agenda_item_#{@budget.id} [data-testid=agenda-item-has-notes]", wait: ATTENTE_SERVEUR
    assert_no_selector "#row_agenda_item_#{@budget.id} [data-testid=agenda-item-note-excerpt]"
    assert_equal "Trois cents plants commandés chez Bio-Forêt.", @budget.reload.note.plain_text
    capturer("reunions-r3-modale-notes")

    js_click "[data-testid=agenda-note-modal-close]"
    assert_no_selector "[data-testid=agenda-note-modal]", wait: ATTENTE_SERVEUR

    # ROUVRIR ET RELIRE — l'éditeur se recharge depuis le document Yjs, il n'est
    # jamais un souvenir du DOM.
    js_click "#row_agenda_item_#{@budget.id} [data-testid=agenda-item-has-notes]"
    assert_selector "[data-testid=agenda-note-modal]", wait: ATTENTE_SERVEUR
    editeur_collab_pret!("agenda-note")
    assert_includes texte_de("agenda-note"), "Trois cents plants commandés"
  end

  # ── ISC-1437/1438 — DEUX PERSONNES, EN MÊME TEMPS, SANS S'ÉCRASER ──────────
  test "deux personnes écrivent en même temps dans la note du point en cours — les deux mots restent, et chacun voit le curseur de l'autre" do
    sign_in_as @orga
    visit schedule_entry_path(@recording)
    assert_selector "[data-testid=meeting-notes-column] [data-testid=agenda-note-panel-title]", text: "Météo", wait: ATTENTE_SERVEUR
    editeur_collab_pret!("agenda-note-panel")

    using_session(:deuxieme) do
      sign_in_as @lecteur
      visit schedule_entry_path(@recording)
      assert_selector "[data-testid=agenda-note-panel-title]", text: "Météo", wait: ATTENTE_SERVEUR
      editeur_collab_pret!("agenda-note-panel")
    end

    # Les deux écrivent « en même temps » : chacun dans SON éditeur, sans
    # attendre l'autre — c'est le CRDT qui doit mettre tout le monde d'accord.
    ecrire!("agenda-note-panel", "Alpha dit bonjour. ")
    using_session(:deuxieme) { ecrire!("agenda-note-panel", "Bravo répond. ") }

    # Chez A : les deux mots. Chez B : les deux mots. En base : les deux mots.
    assert_selector "[data-testid=agenda-note-panel-editor] .ProseMirror", text: /Alpha dit bonjour/, wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=agenda-note-panel-editor] .ProseMirror", text: /Bravo répond/, wait: ATTENTE_SERVEUR
    using_session(:deuxieme) do
      assert_selector "[data-testid=agenda-note-panel-editor] .ProseMirror", text: /Alpha dit bonjour/, wait: ATTENTE_SERVEUR
      assert_selector "[data-testid=agenda-note-panel-editor] .ProseMirror", text: /Bravo répond/, wait: ATTENTE_SERVEUR
      # ISC-1438 — le curseur de l'autre, nommé par son prénom.
      assert_selector ".ProseMirror-yjs-cursor", text: @orga.display_name.split(" ").first, wait: ATTENTE_SERVEUR
    end
    assert_selector ".ProseMirror-yjs-cursor", text: @lecteur.display_name.split(" ").first, wait: ATTENTE_SERVEUR
    capturer("reunions-co-edition-deux-curseurs")

    # La copie HTML suit (débattue à 1,5 s) — c'est elle que lisent l'extrait,
    # le mur et l'API.
    assert_selector "#row_agenda_item_#{@meteo.id} [data-testid=agenda-item-has-notes]", wait: ATTENTE_SERVEUR
    texte = nil
    Timeout.timeout(ATTENTE_SERVEUR) do
      loop do
        texte = @meteo.reload.note&.plain_text.to_s
        break if texte.include?("Alpha") && texte.include?("Bravo")
        sleep 0.25
      end
    end
    assert_includes texte, "Alpha dit bonjour"
    assert_includes texte, "Bravo répond"
  end

  # ── ISC-1439 — ce qui existait avant est repris, une seule fois ────────────
  test "une note écrite avant (HTML) est semée dans le document — et n'est pas dupliquée quand deux onglets arrivent ensemble" do
    AgendaNote.write!(agenda_item: @meteo, user: @orga, html: "<div>Écrit la veille de la réunion.</div>")

    sign_in_as @orga
    visit schedule_entry_path(@recording)
    editeur_collab_pret!("agenda-note-panel")
    using_session(:deuxieme) do
      sign_in_as @lecteur
      visit schedule_entry_path(@recording)
      editeur_collab_pret!("agenda-note-panel")
      assert_selector "[data-testid=agenda-note-panel-editor] .ProseMirror", text: "Écrit la veille de la réunion.", wait: ATTENTE_SERVEUR
    end
    assert_selector "[data-testid=agenda-note-panel-editor] .ProseMirror", text: "Écrit la veille de la réunion.", wait: ATTENTE_SERVEUR
    assert_equal 1, texte_de("agenda-note-panel").scan("Écrit la veille").size, "semé une fois, pas deux"
    assert_equal "Écrit la veille de la réunion.", @meteo.reload.note.plain_text
  end

  # ── LA RÈGLE DE L'ISA (2026-09-09), REJOUÉE AU NAVIGATEUR ──────────────────
  #
  # Une sauvegarde de FOND (le `disconnect()` du contrôleur : clone de cache
  # Turbo, navigation, frame rechargée) ne vide jamais rien. On rejoue le pire
  # cas : un éditeur qui se LIT vide au moment du départ (document pas encore
  # synchronisé), puis le retrait du nœud — donc le vrai `disconnect()`.
  test "UNE SAUVEGARDE DE FOND NE VIDE PAS LA NOTE — le départ sur un éditeur vide rejoué" do
    AgendaNote.write!(agenda_item: @budget, user: @orga, html: "<div>Écrit la veille de la réunion.</div>")

    sign_in_as @orga
    visit schedule_entry_path(@recording)
    assert_selector "[data-testid=agenda-section]", wait: ATTENTE_SERVEUR
    js_click "#row_agenda_item_#{@budget.id} [data-testid=agenda-item-has-notes]"
    assert_selector "[data-testid=agenda-note-modal]", wait: ATTENTE_SERVEUR
    editeur_collab_pret!("agenda-note")

    page.execute_script(<<~JS)
      const bloc = document.querySelector('[data-testid="agenda-note-collab"]')
      // L'éditeur se lit vide au départ — comme un document pas encore reçu.
      bloc.collabNote.vide = () => true
      bloc.collabNote.html = () => "<p></p>"
      // Le retrait du nœud déclenche le VRAI disconnect() du contrôleur Stimulus.
      bloc.remove()
    JS

    visit schedule_entry_path(@recording)
    assert_selector "[data-testid=agenda-section]", wait: ATTENTE_SERVEUR
    assert_selector "#row_agenda_item_#{@budget.id} [data-testid=agenda-item-has-notes]"
    assert_equal "Écrit la veille de la réunion.", @budget.reload.note.plain_text
  end

# ── ISC-1445 — la colonne suit le point en cours, et laisse regarder ailleurs ─
test "la colonne de notes suit le point en cours, montre une puce qu'on clique, et suit à nouveau dès que le point change" do
  Current.user = @orga
  tour = @entry.agenda_items.create!(kind: "point", title: "Tour de table", duration_minutes: 10, position: 3)
  Current.user = nil

  sign_in_as @orga
  visit schedule_entry_path(@recording)
  assert_selector "[data-testid=agenda-note-panel-title]", text: "Météo", wait: ATTENTE_SERVEUR
  assert_no_selector "[data-testid=agenda-note-panel-follow]"

  # (a) Une puce montre Budget pendant que Météo est en cours.
  js_click "[data-testid=agenda-note-chip][data-active=false]", text: "Budget"
  assert_selector "[data-testid=agenda-note-panel-title]", text: "Budget", wait: ATTENTE_SERVEUR
  capturer("reunions-colonne-notes-epinglee")

  # (b) Le point en cours passe à Budget : la colonne y est déjà, elle y reste.
  js_click "#row_agenda_item_#{@budget.id} [data-testid=agenda-item-make-current]"
  assert_selector "[data-testid=agenda-cursor][data-item-id='#{@budget.id}']", visible: :all, wait: ATTENTE_SERVEUR
  assert_selector "[data-testid=agenda-note-panel-title]", text: "Budget"

  # (c) On regarde Météo pendant que Budget est en cours…
  js_click "[data-testid=agenda-note-chip][data-active=false]", text: "Météo"
  assert_selector "[data-testid=agenda-note-panel-title]", text: "Météo", wait: ATTENTE_SERVEUR

  # (d) …et dès que le point en cours CHANGE (Tour de table), la colonne suit.
  js_click "#row_agenda_item_#{tour.id} [data-testid=agenda-item-make-current]"
  assert_selector "[data-testid=agenda-note-panel-title]", text: "Tour de table", wait: ATTENTE_SERVEUR
end

  # ── ISC-1444/1446 — le haut de la page est ce qui compte ; mobile ──────────
  test "à 1440×900 la présence, le premier point, le relevé d'actions et l'éditeur de notes tiennent dans l'écran ; à 390 rien ne déborde" do
    sign_in_as @orga
    visit schedule_entry_path(@recording)
    assert_selector "[data-testid=agenda-note-panel-title]", text: "Météo", wait: ATTENTE_SERVEUR
    editeur_collab_pret!("agenda-note-panel")
    assert_selector "[data-testid=meeting-participant][data-user-id='#{@orga.id}'][data-present='true']", wait: ATTENTE_SERVEUR

    mesures = page.evaluate_script(<<~JS)
      (() => {
        const bas = (s) => Math.round(document.querySelector(s).getBoundingClientRect().bottom)
        const haut = (s) => Math.round(document.querySelector(s).getBoundingClientRect().top)
        return {
          fenetre: window.innerHeight,
          presence: document.querySelector('[data-testid="meeting-columns"] > div [data-testid="meeting-participants"]') ? 1 : 0,
          premierPoint: bas('#row_agenda_item_#{@meteo.id}'),
          actions: haut('[data-testid="meeting-actions-slot"]'),
          editeur: haut('[data-testid="agenda-note-panel-editor"]'),
          sidebar: document.querySelector('[data-testid="meeting-sidebar"]') ? 1 : 0
        }
      })()
    JS
    assert_equal 0, mesures["sidebar"], "plus de sidebar pendant la réunion"
    assert_equal 1, mesures["presence"], "« Qui est là » vit dans la colonne principale, sous l'ODJ (retour Michael 2026-10-26)"
    assert mesures["premierPoint"] <= mesures["fenetre"], "le premier point de l'ODJ est dans l'écran — bas à #{mesures['premierPoint']} px (fenêtre #{mesures['fenetre']} px)"
    assert mesures["actions"] <= mesures["fenetre"], "le relevé d'actions commence dans l'écran — haut à #{mesures['actions']} px (fenêtre #{mesures['fenetre']} px)"
    assert mesures["editeur"] <= mesures["fenetre"] - 120, "l'éditeur de notes est visible avec au moins 120 px — haut à #{mesures['editeur']} px (fenêtre #{mesures['fenetre']} px)"
    capturer("reunions-page-en-reunion")

    en_mobile do |largeur|
      assert_equal 390, largeur
      debordement = page.evaluate_script("document.documentElement.scrollWidth - window.innerWidth").to_i
      assert debordement <= 0, "aucun défilement horizontal à 390 px — mesuré #{debordement} px"
      assert_selector "[data-testid=agenda-note-panel]"
    end
  end

  test "le MUR de projection montre les notes du point courant" do
    AgendaNote.write!(agenda_item: @meteo, user: @orga, html: "<div>Tout le monde est là, sauf Anaïs.</div>")

    sign_in_as @orga
    visit schedule_entry_projection_path(@recording)
    assert_selector "[data-testid=projection-current-title]", text: "Météo", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=projection-current-note]", text: "Tout le monde est là, sauf Anaïs."
    capturer("reunions-r3-mur")
  end

  private

  # L'éditeur co-édité est prêt quand ProseMirror est monté ET que le canal a
  # répondu (`provider.ready`) : avant, une frappe partirait dans la file — ce
  # serait valide, mais le banc veut mesurer le direct, pas la file.
  def editeur_collab_pret!(prefixe)
    Timeout.timeout(ATTENTE_SERVEUR) do
      loop do
        pret = page.evaluate_script(<<~JS)
          (() => { const b = document.querySelector('[data-testid="#{prefixe}-collab"]'); return Boolean(b && b.collabNote && b.collabNote.provider.ready) })()
        JS
        break if pret
        sleep 0.1
      end
    end
  rescue Timeout::Error
    flunk "l'éditeur co-édité « #{prefixe} » n'est pas prêt après #{ATTENTE_SERVEUR} s"
  end

  # Écrit par la VRAIE porte : une transaction ProseMirror, à la fin du
  # document, avec le focus (c'est le focus qui publie le curseur aux autres).
  def ecrire!(prefixe, texte)
    page.execute_script(<<~JS, texte)
      const texte = arguments[0]
      const editeur = document.querySelector('[data-testid="#{prefixe}-collab"]').collabNote
      const view = editeur.view
      view.focus()
      const fin = view.state.doc.content.size - 1
      view.dispatch(view.state.tr.insertText(texte, fin))
    JS
  end

  def texte_de(prefixe)
    page.evaluate_script(%(document.querySelector('[data-testid="#{prefixe}-editor"] .ProseMirror')?.textContent || ""))
  end

  # Captures desktop 1440 et mobile 390 (émulation CDP, jamais `resize_to` :
  # Chrome headless recadre sous ~500 px au lieu de rétrécir).
  def capturer(nom)
    dir = Rails.root.join("tmp", "screenshots")
    FileUtils.mkdir_p(dir)
    page.execute_script("window.scrollTo(0, 0)")
    page.save_screenshot(dir.join("#{nom}-desktop.png").to_s)
    en_mobile do |largeur|
      assert_equal 390, largeur, "l'émulation mobile n'a pas pris : la capture mentirait"
      page.save_screenshot(dir.join("#{nom}-mobile.png").to_s)
    end
  end
end
