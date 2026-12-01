require "application_system_test_case"

# ISC-811 (T2 Réunions) — l'ordre du jour AU NAVIGATEUR : l'organisateur ajoute
# deux points et une pause sans quitter la page, réordonne au glisser (DragEvent
# synthétisés — patron folders_drag_test : le drag HTML5 n'est pas pilotable par
# le drag natif de Selenium), le total se recalcule d'office ; un
# non-organisateur voit la liste mais AUCUNE affordance d'édition.
class AgendaOdjTest < ApplicationSystemTestCase
  setup do
    @orga = users(:one)
    @lecteur = users(:two)
    # Le hub COURANT d'une session est la première appartenance (created_at, id).
    # `users(:one)` en a deux et l'ordre des fixtures n'est pas garanti ; le
    # LECTEUR, lui, n'appartient qu'à wallonie. On ancre donc tout le monde là :
    # vieillir l'appartenance wallonie de l'organisateur la rend première.
    @hub = hubs(:wallonie)
    @orga.memberships.find_by(hub: @hub).update!(created_at: 10.years.ago)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga)
    [ @orga, @lecteur ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 7.days.from_now.change(hour: 9, min: 30),
                                    ends_at: 7.days.from_now.change(hour: 16, min: 30)),
      title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @orga.id ])
  end

  # DragEvent synthétisés avec un vrai DataTransfer — le contrôleur Stimulus, le
  # fetch et le serveur sont, eux, les vrais (patron folders_drag_test).
  def drag(from_selector, to_selector)
    page.execute_script(<<~JS, find(from_selector), find(to_selector))
      const from = arguments[0], to = arguments[1]
      const dt = new DataTransfer()
      from.dispatchEvent(new DragEvent("dragstart", { bubbles: true, cancelable: true, dataTransfer: dt }))
      const rect = to.getBoundingClientRect()
      const at = { clientY: rect.top + 2, clientX: rect.left + 2, bubbles: true, cancelable: true, dataTransfer: dt }
      to.dispatchEvent(new DragEvent("dragover", at))
      to.dispatchEvent(new DragEvent("drop", at))
      from.dispatchEvent(new DragEvent("dragend", { bubbles: true, dataTransfer: dt }))
    JS
  end

  # #1254 — LA FRAPPE QUI SE PERD. Le panneau d'ajout s'ouvre en animant sa
  # hauteur (`grid-template-rows`), et l'hydratation de l'éditeur Lexxy qu'il
  # porte désormais provoque des reflows pendant ce temps : des caractères
  # envoyés à un champ qui bouge encore n'atterrissent nulle part, et le
  # formulaire part avec un titre VIDE sans que rien ne le dise (mesuré sur ce
  # banc, passe rouge du 2026-09-17). On RELIT donc ce qu'on a écrit.
  def remplir!(name, valeur)
    3.times do
      fill_in name, with: valeur
      return true if find_field(name).value.to_s == valeur.to_s
    end
    flunk("le champ #{name} n'a pas gardé la valeur #{valeur.inspect}")
  end

  def ajouter_point(titre, minutes)
    remplir! "agenda_item[title]", titre
    remplir! "agenda_item[duration_minutes]", minutes
    js_click "[data-testid=agenda-submit]"
    assert_selector "[data-testid=agenda-point]", text: titre, wait: ATTENTE_SERVEUR
  end

  test "l'organisateur construit l'ODJ : deux points, une pause, un drag — total recalculé d'office" do
    sign_in_as @orga
    visit schedule_entry_path(@recording)
    assert_selector "[data-testid=agenda-section]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=agenda-empty]"

    # Ajout inline : le formulaire s'ouvre EN HAUT, sous l'en-tête (2026-11-10).
    ouvrir_le_formulaire_dajout!
    ajouter_point "Météo et tour d'ouverture", 15
    ajouter_point "Bilan du cursus", 30

    # Une pause : le porteur disparaît (D10), la durée suffit.
    select "Pause", from: "agenda_item[kind]"
    assert_no_selector "select[name='agenda_item[owner_id]']", visible: :visible
    remplir! "agenda_item[duration_minutes]", 45
    js_click "[data-testid=agenda-submit]"
    assert_selector "[data-testid=agenda-pause]", text: "Pause", wait: ATTENTE_SERVEUR

    # Le total, recalculé d'office face à la durée de l'événement (9 h 30 → 16 h 30).
    # « prévue » au singulier : l'accord suit les heures (1 h 30), pluriel dès 2 h.
    assert_selector "[data-testid=agenda-total]", text: "1 h 30 prévue (dont 45 min de pause) · sur 7 h"
    assert_equal 3, @entry.agenda_items.count
    screenshot_responsive("t2-odj-organisateur")

    # Michael, 2026-11-10 : on ajoute SANS descendre en bas de la liste. Mesuré
    # à l'écran, pas dans le balisage : l'ordre vient de `order-*` sur une cible
    # diffusée en `display: contents`, que le HTML seul ne dit pas.
    geo = page.evaluate_script(<<~JS)
      (() => {
        const top = (s) => Math.round(document.querySelector(s).getBoundingClientRect().top)
        return { entete: top("h2[data-testid=agenda-title]"), ajout: top("[data-testid=agenda-add-toggle]"),
                 formulaire: top("[data-testid=agenda-form]"), liste: top("[data-testid=agenda-items]") }
      })()
    JS
    assert_operator geo["entete"], :<, geo["ajout"]
    assert_operator geo["ajout"], :<, geo["formulaire"]
    assert_operator geo["formulaire"], :<, geo["liste"], "le formulaire d'ajout doit précéder la liste"
    assert_selector "[data-testid=agenda-form-added]", text: "« Pause » ajouté en fin d'ordre du jour."

    # Le drag : « Bilan du cursus » remonte au-dessus de « Météo ».
    bilan = @entry.agenda_items.find_by(title: "Bilan du cursus")
    meteo = @entry.agenda_items.find_by(title: "Météo et tour d'ouverture")
    drag "#row_agenda_item_#{bilan.id}", "#row_agenda_item_#{meteo.id}"
    assert_eventually(true) { @entry.agenda_items.reload.first.title == "Bilan du cursus" }
    assert_operator bilan.reload.position, :<, meteo.reload.position

    # La section rediffusée garde l'ordre à l'écran.
    assert_equal "Bilan du cursus",
                 all("[data-testid=agenda-item-title]").first.text
  end

  test "un non-organisateur voit l'ODJ en lecture seule : aucune affordance d'édition" do
    Current.user = @orga
    @entry.agenda_items.create!(kind: "point", title: "Météo et tour d'ouverture", duration_minutes: 15, position: 0)
    @entry.agenda_items.create!(kind: "pause", duration_minutes: 45, position: 1)
    Current.user = nil

    sign_in_as @lecteur
    visit schedule_entry_path(@recording)
    assert_selector "[data-testid=agenda-section]", wait: ATTENTE_SERVEUR

    # Il VOIT tout : les points, la pause, le total, le hint qui explique.
    assert_selector "[data-testid=agenda-point]", text: "Météo et tour d'ouverture"
    assert_selector "[data-testid=agenda-pause]", text: "Pause"
    assert_selector "[data-testid=agenda-total]"
    assert_selector "[data-testid=agenda-hint]", text: "aux mains des organisateurs"

    # Il ne peut RIEN toucher : ni ajouter, ni modifier, ni saisir une poignée.
    assert_no_selector "[data-testid=agenda-add-toggle]"
    assert_no_selector "[data-testid=agenda-item-edit]"
    assert_no_selector "[data-testid=agenda-drag-handle]"
    screenshot_responsive("t2-odj-lecteur")
  end

  # ── LE DESCRIPTIF (#1254), AU NAVIGATEUR ────────────────────────────────────
  #
  # Ce que seul le navigateur peut dire : le dépliant s'ouvre VRAIMENT (un
  # disclosure imbriqué qu'on ciblerait par sélecteur descendant resterait à
  # hauteur nulle, `visibility: hidden`, sans qu'aucune assertion de balisage
  # s'en plaigne — #1073), Lexxy prend le texte, et le descriptif se lit sous le
  # point SANS rechargement.

  # `lexxy-editor` est un custom element : son nœud entre dans le DOM bien avant
  # d'être HYDRATÉ, et taper entre les deux écrit dans un `contenteditable` que
  # Lexical efface à sa réconciliation. `value` de type `string` est le signal
  # d'hydratation (patron `autosave_ne_vide_jamais_test`).
  # `editeur` VISE le `<lexxy-editor>` lui-même (c'est lui qui porte le testid).
  def attendre_lexxy!(editeur, timeout: ATTENTE_SERVEUR)
    script = "(() => { const e = document.querySelector(#{editeur.to_json}); " \
             "return !!e && typeof e.value === 'string' })()"
    limite = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout
    until page.evaluate_script(script)
      flunk("l'éditeur Lexxy #{editeur} n'a jamais été hydraté") if
        Process.clock_gettime(Process::CLOCK_MONOTONIC) > limite
      sleep 0.1
    end
  end

  # Le clavier synthétique de Chrome headless ne porte pas dans cet éditeur : on
  # écrit par un COLLAGE, que Lexical traite par son propre chemin d'entrée
  # (patron `autosave_ne_vide_jamais_test` / `builder_test`).
  COLLER_JS = <<~JS.freeze
    (selecteur, texte) => {
      const zone = document.querySelector(selecteur)
      if (!zone) return false
      zone.focus()
      const dt = new DataTransfer()
      dt.setData("text/plain", texte)
      zone.dispatchEvent(new ClipboardEvent("paste", { clipboardData: dt, bubbles: true, cancelable: true }))
      return true
    }
  JS

  # Michael, 2026-11-10 : les flèches, et le glisser à la SOURIS par la poignée
  # (la ligne suit le curseur, au lieu de ne bouger qu'au lâcher).
  test "les flèches déplacent un point d'un cran, et la souris glisse par la poignée" do
    Current.user = @orga
    meteo = @entry.agenda_items.create!(kind: "point", title: "Météo", duration_minutes: 15, position: 0)
    bilan = @entry.agenda_items.create!(kind: "point", title: "Bilan", duration_minutes: 30, position: 1)
    divers = @entry.agenda_items.create!(kind: "point", title: "Divers", duration_minutes: 10, position: 2)
    Current.user = nil

    sign_in_as @orga
    visit schedule_entry_path(@recording)
    assert_selector "[data-testid=agenda-section]", wait: ATTENTE_SERVEUR
    wait_for_stimulus("agenda-reorder", scope: "[data-testid=agenda-items]")
    titres = -> { all("[data-testid=agenda-item-title]").map(&:text) }

    # Le premier n'a pas de « Monter », le dernier pas de « Descendre ».
    assert_selector "#row_agenda_item_#{meteo.id} [data-testid=agenda-item-up]", visible: :hidden
    assert_selector "#row_agenda_item_#{divers.id} [data-testid=agenda-item-down]", visible: :hidden
    assert_selector "#row_agenda_item_#{meteo.id} [data-testid=agenda-item-start]", text: "09:30"

    js_click "#row_agenda_item_#{divers.id} [data-testid=agenda-item-up]"
    assert_eventually(true) { @entry.agenda_items.reload.ordered.map(&:title) == %w[Météo Divers Bilan] }
    assert_equal %w[Météo Divers Bilan], titres.call
    # L'heure suit l'ordre : Divers démarre après Météo (9 h 30 + 15).
    assert_selector "#row_agenda_item_#{divers.id} [data-testid=agenda-item-start]", text: "09:45", wait: ATTENTE_SERVEUR

    js_click "#row_agenda_item_#{meteo.id} [data-testid=agenda-item-down]"
    assert_eventually(true) { @entry.agenda_items.reload.ordered.map(&:title) == %w[Divers Météo Bilan] }

    # La souris, par la poignée : PointerEvent « mouse », la ligne suit en direct.
    # Sélecteurs, jamais des nœuds capturés : la section se rediffuse (#1350).
    page.execute_script(<<~JS, "#row_agenda_item_#{bilan.id} [data-testid=agenda-drag-handle]", "#row_agenda_item_#{divers.id}")
      const poignee = document.querySelector(arguments[0]), cible = document.querySelector(arguments[1])
      const p = poignee.getBoundingClientRect(), c = cible.getBoundingClientRect()
      const ev = (type, el, y) => el.dispatchEvent(new PointerEvent(type, { bubbles: true, cancelable: true,
        pointerId: 1, pointerType: "mouse", isPrimary: true, button: 0, clientX: p.left + 4, clientY: y }))
      ev("pointerdown", poignee, p.top + 4)
      ev("pointermove", window.document, c.top + 3)
      ev("pointerup", window.document, c.top + 3)
    JS
    assert_eventually(true) { @entry.agenda_items.reload.ordered.map(&:title) == %w[Bilan Divers Météo] }
  end

  # #1254 — LE CLIC QUI SE PERD. Depuis que le formulaire d'ajout porte un
  # éditeur Lexxy, le boot JS de la page est plus long : un clic parti avant que
  # le contrôleur `disclosure` soit connecté n'a aucun écouteur pour le recevoir,
  # et le dépliant reste fermé sans que rien ne le dise (mesuré sur ce banc, passe
  # rouge du 2026-09-17). On attend donc Stimulus, puis on RÉESSAIE le clic.
  def ouvrir_le_formulaire_dajout!
    wait_for_stimulus("agenda-form", scope: "[data-testid=agenda-form]")
    3.times do
      js_click "[data-testid=agenda-add-toggle]"
      return true if has_selector?("[data-testid=agenda-form]", wait: 5)
    end
    flunk("le dépliant « Ajouter un point ou une pause » ne s'est jamais ouvert")
  end

  def coller_descriptif!(editeur, texte, essais: 3)
    zone = "#{editeur} [contenteditable]"
    essais.times do
      page.evaluate_script("(#{COLLER_JS})(#{zone.to_json}, #{texte.to_json})")
      return true if has_selector?(zone, text: texte, wait: 5)
    end
    flunk("le collage n'a jamais atterri dans l'éditeur #{editeur}")
  end

  # La VISIBILITÉ CALCULÉE du panneau, pas son balisage : un panneau rogné garde
  # ses nœuds et ment à `assert_selector` en `visible: :all` (#1073).
  def panneau_descriptif(racine)
    page.evaluate_script(<<~JS)
      (() => {
        const ed = document.querySelector(#{racine.to_json} + ' [data-testid=agenda-description-editor]')
        if (!ed) return { present: false }
        const panneau = ed.closest('[data-disclosure-target="panel"]')
        const r = panneau.getBoundingClientRect()
        return { present: true, visibility: getComputedStyle(panneau).visibility, hauteur: Math.round(r.height) }
      })()
    JS
  end

  test "l'organisateur ajoute un point AVEC descriptif — déplié, tapé dans Lexxy, lu sous le point" do
    sign_in_as @orga
    visit schedule_entry_path(@recording)
    assert_selector "[data-testid=agenda-section]", wait: ATTENTE_SERVEUR

    ouvrir_le_formulaire_dajout!
    remplir! "agenda_item[title]", "Budget 2026"

    # Replié d'abord : le formulaire est exactement la ligne compacte d'avant.
    replie = panneau_descriptif("[data-testid=agenda-form]")
    assert replie["present"], "l'éditeur de descriptif doit être dans le formulaire, même replié"
    assert_equal 0, replie["hauteur"], "le descriptif ne doit rien occuper tant qu'on ne l'a pas demandé"

    js_click "[data-testid=agenda-form] [data-testid=agenda-description-toggle]"
    assert_eventually(true) { panneau_descriptif("[data-testid=agenda-form]")["hauteur"].to_i.positive? }
    assert_equal "visible", panneau_descriptif("[data-testid=agenda-form]")["visibility"],
                 "le dépliant imbriqué ne s'ouvre pas VRAIMENT (panneau calculé invisible)"

    attendre_lexxy!("[data-testid=agenda-form] [data-testid=agenda-description-editor]")
    coller_descriptif! "[data-testid=agenda-form] [data-testid=agenda-description-editor]",
                       "On arbitre l'irrigation de la pépinière avant l'hiver."

    js_click "[data-testid=agenda-submit]"

    # Sous le point, sans rechargement — c'est la réponse Turbo Stream qui l'a mis là.
    assert_selector "[data-testid=agenda-item-description]", text: /irrigation de la pépinière/,
                    wait: ATTENTE_SERVEUR
    item = @entry.agenda_items.reload.find_by(title: "Budget 2026")
    assert item.description?
    screenshot_responsive("odj-descriptif")
  end

  test "l'édition inline rouvre le descriptif existant ; une pause n'en a pas du tout" do
    Current.user = @orga
    point = @entry.agenda_items.create!(kind: "point", title: "Budget 2026", position: 0,
                                        description: "<p>Premier jet du contexte.</p>")
    @entry.agenda_items.create!(kind: "pause", duration_minutes: 45, position: 1)
    Current.user = nil

    sign_in_as @orga
    visit schedule_entry_path(@recording)
    assert_selector "[data-testid=agenda-item-description]", text: /Premier jet/, wait: ATTENTE_SERVEUR
    screenshot_responsive("odj-descriptif-lecture")

    # Édition inline : le dépliant est ouvert d'emblée, le texte est dedans.
    js_click "#row_agenda_item_#{point.id} [data-testid=agenda-item-edit]"
    assert_selector "[data-testid=agenda-edit-form]", wait: ATTENTE_SERVEUR
    assert_eventually(true) { panneau_descriptif("[data-testid=agenda-edit-form]")["hauteur"].to_i.positive? }
    assert_selector "[data-testid=agenda-edit-form] [data-testid=agenda-description-editor]",
                    text: /Premier jet/, wait: ATTENTE_SERVEUR

    # « Annuler » laisse le descriptif intact.
    js_click "[data-testid=agenda-edit-cancel]"
    assert_selector "[data-testid=agenda-item-description]", text: /Premier jet/, wait: ATTENTE_SERVEUR
    assert_equal "Premier jet du contexte.", point.reload.description_text

    # Une PAUSE : à l'ajout, choisir « Pause » retire le champ (on ne décrit pas
    # un café) — et son éditeur est désarmé, pas seulement caché.
    ouvrir_le_formulaire_dajout!
    assert_selector "[data-testid=agenda-form] [data-testid=agenda-description-toggle]", visible: :visible
    select "Pause", from: "agenda_item[kind]"
    assert_no_selector "[data-testid=agenda-form] [data-testid=agenda-description-toggle]", visible: :visible
    assert page.evaluate_script(
      "document.querySelector('[data-testid=agenda-form] lexxy-editor').hasAttribute('disabled')"
    ), "l'éditeur d'une pause doit être DÉSARMÉ : un champ caché mais soumis serait un mensonge"
  end
end
