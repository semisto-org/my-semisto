require "application_system_test_case"

# #1173 (ISC-1092/1093/1094) — « UNE SAUVEGARDE DE FOND NE VIDE JAMAIS UNE NOTE ».
#
# L'incident, raconté par Michael le 2026-09-09 : « j'avais commencé à écrire des
# notes avant la réunion, je suis parti sur une autre page, je suis revenu, et
# les notes étaient vides ».
#
# LE MÉCANISME, une fois nommé. Turbo prend un CLONE DE CACHE de la page avant
# chaque visite, et rejoue ce clone au retour arrière. Sur ce clone,
# `<lexxy-editor>` est un custom element qui n'a PAS été hydraté : sa `value` se
# lit vide — une chaîne vide qui ne veut RIEN dire. Le `#flush()` posé dans
# `disconnect()` l'envoyait alors au serveur, qui écrasait la note.
#
# CE QUE CE BANC PROUVE, dans cet ordre :
#   1. ISC-1092 — le parcours ENTIER, au navigateur : j'écris avant la réunion,
#      je navigue par Turbo, je reviens, et mon texte est là ;
#   2. ISC-1093 — la cause, reproduite DÉTERMINISTEMENT : un éditeur dé-hydraté
#      (value vide, puis value absente) + un `disconnect()` réel n'écrivent RIEN ;
#   3. vider reste un geste HUMAIN : effacer au clavier s'enregistre bien ;
#   4. ISC-1094 — le bloc-notes de la barre du bas, où le patron est copié, tient
#      la même promesse.
class AutosaveNeVideJamaisTest < ApplicationSystemTestCase
  # Combien de temps on laisse une écriture fautive arriver avant de déclarer
  # qu'elle n'est pas partie. Le PATCH fautif part dans le `disconnect()`, donc
  # immédiatement : trois secondes sont un aller-retour serveur très large.
  FENETRE_ECRITURE = 3.0

  setup do
    @orga = users(:one)
    @hub = hubs(:wallonie)
    # Le hub COURANT d'une session est la première appartenance (parade reprise
    # de meeting_notes_test / meeting_mode_test).
    @orga.memberships.find_by(hub: @hub).update!(created_at: 10.years.ago)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                               creator: @orga, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @orga).root_recording
    # NON DÉMARRÉE, et c'est le point d'ISC-1092 : les notes perdues avaient été
    # prises AVANT la réunion.
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
                                    recordable: ScheduleEntry.new(starts_at: 2.hours.from_now),
                                    title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @orga.id ])
    @entry.designate_participants!([ @orga.id ])
    sign_in_as @orga
  end

  teardown do
    Current.user = nil
    Current.hub = nil
  end

  # ── ISC-1092 — LA REPRODUCTION, au navigateur et de bout en bout ────────────

  test "ISC-1092 — j'écris mes notes AVANT la réunion, je navigue par Turbo, je reviens : elles sont là" do
    visit schedule_entry_path(@recording)
    ouvrir_mes_notes!
    wait_for_stimulus("meeting-notes")

    ecrire_et_attendre!("Prévoir le second devis d'irrigation avant la séance.", "second devis d'irrigation")

    # JE NAVIGUE — une vraie visite Turbo, celle qui déclenche la mise en cache
    # de la page et la déconnexion des contrôleurs qu'elle portait.
    page.execute_script("Turbo.visit(#{project_path(@project).to_json})")
    assert_no_selector "[data-testid=meeting-notes]", wait: ATTENTE_SERVEUR

    # JE REVIENS — retour arrière, donc rendu du CLONE DE CACHE puis de la page
    # fraîche : le moment exact où le défaut frappait.
    page.go_back
    assert_selector "[data-testid=meeting-notes]", wait: ATTENTE_SERVEUR

    refuser_le_vidage!("mes notes ont été effacées en naviguant — le défaut de #1173 est là")

    # Et en rechargeant pour de bon : c'est le serveur qui fait foi.
    visit schedule_entry_path(@recording)
    ouvrir_mes_notes!
    assert_selector "[data-testid=meeting-note-mine] lexxy-editor", text: /second devis d'irrigation/,
                    wait: ATTENTE_SERVEUR
  end

  # ── ISC-1093 — LA CAUSE, reproduite sans dépendre du timing de Turbo ────────

  test "ISC-1093 — un éditeur dé-hydraté qui se déconnecte n'écrase pas ma note" do
    ecrire_ma_note!("Le protocole d'accueil est à relire.")
    visit schedule_entry_path(@recording)
    ouvrir_mes_notes!
    wait_for_stimulus("meeting-notes")
    assert_selector "[data-testid=meeting-note-mine] lexxy-editor", text: /protocole d'accueil/, wait: ATTENTE_SERVEUR

    deshydrater_et_deconnecter!("[data-testid=meeting-notes]", valeur: "")
    refuser_le_vidage!("le flush du clone de cache (value vide) a écrasé la note")
  end

  test "ISC-1093 — un éditeur PAS ENCORE hydraté (aucune value) ne vaut pas une note vide" do
    ecrire_ma_note!("La pépinière déménage en mars.")
    visit schedule_entry_path(@recording)
    ouvrir_mes_notes!
    wait_for_stimulus("meeting-notes")
    assert_selector "[data-testid=meeting-note-mine] lexxy-editor", text: /pépinière déménage/, wait: ATTENTE_SERVEUR

    deshydrater_et_deconnecter!("[data-testid=meeting-notes]", valeur: nil)
    refuser_le_vidage!("le flush d'un éditeur non hydraté (value absente) a écrasé la note")
  end

  test "ISC-1093 — vider reste un geste HUMAIN : effacer au clavier s'enregistre" do
    visit schedule_entry_path(@recording)
    ouvrir_mes_notes!
    wait_for_stimulus("meeting-notes")

    ecrire_et_attendre!("Brouillon à jeter.", "Brouillon")

    zone = find("[data-testid=meeting-note-mine] lexxy-editor [contenteditable]")
    zone.click
    zone.send_keys([ :backspace ] * 40)
    attendre_en_base!("l'effacement au clavier n'a pas été enregistré — vider doit rester possible") do
      note = MeetingNote.find_by(schedule_entry_id: @entry.id, user_id: @orga.id)
      note && note.body.to_plain_text.strip.empty?
    end
  end

  # ── ISC-1094 — LE MÊME GARDE-FOU SUR LE BLOC-NOTES DE LA BARRE DU BAS ───────

  test "ISC-1094 — le bloc-notes de la barre du bas ne se vide pas non plus" do
    Current.hub = @hub
    Current.user = @orga
    pad = Note.pad_for(@orga, @hub)
    pad.update!(body: "<div>Rappeler la coopérative de Ciney lundi.</div>")
    Current.user = nil
    Current.hub = nil

    visit root_path
    ouvrir_le_tiroir! "[data-testid=tray-notes]"
    assert_selector "[data-testid=notes-pad] lexxy-editor", text: /coopérative de Ciney/, wait: ATTENTE_SERVEUR
    wait_for_stimulus("notes-pad")
    attendre_lexxy!("[data-testid=notes-pad]")

    deshydrater_et_deconnecter!("[data-testid=notes-pad]", valeur: "")

    fin = Process.clock_gettime(Process::CLOCK_MONOTONIC) + FENETRE_ECRITURE
    while Process.clock_gettime(Process::CLOCK_MONOTONIC) < fin
      corps = pad.reload.body.to_plain_text.strip
      flunk("le flush du clone de cache a vidé le bloc-notes de la barre du bas") if corps.empty?
      sleep 0.1
    end
  end

  private

  # La section est DISCRÈTE tant que la réunion n'a pas commencé et que personne
  # n'a écrit (D1) : l'éditeur vit derrière le dépliant « Mes notes ».
  def ouvrir_mes_notes!
    assert_selector "[data-testid=meeting-notes]", wait: ATTENTE_SERVEUR
    js_click "[data-testid=meeting-notes-toggle]" if has_selector?("[data-testid=meeting-notes-toggle]", wait: 1)
    assert_selector "[data-testid=meeting-note-mine] lexxy-editor .lexxy-editor__content", wait: ATTENTE_SERVEUR
    attendre_lexxy!("[data-testid=meeting-note-mine]")
  end

  # ── LE PIÈGE, MESURÉ ICI MÊME (passe rouge du 2026-09-12) ───────────────────
  #
  # `lexxy-editor` est un custom element : son nœud entre dans le DOM bien avant
  # d'être HYDRATÉ. Taper dedans entre les deux écrit dans le `contenteditable`
  # brut — le texte s'AFFICHE, le banc le voit, puis Lexical se réconcilie et
  # l'efface, sans avoir jamais émis `lexxy:change`. Aucune sauvegarde ne part,
  # et le banc accuse l'autosave d'un défaut qui est le sien.
  #
  # `value` de type `string` est le signal d'hydratation — le MÊME que celui sur
  # lequel s'appuie le garde-fou d'`autosave_guard.js`, et ce n'est pas un
  # hasard : les deux posent la même question à l'élément.
  def attendre_lexxy!(racine, timeout: ATTENTE_SERVEUR)
    script = "(() => { const e = document.querySelector(#{racine.to_json} + ' lexxy-editor'); " \
             "return !!e && typeof e.value === 'string' })()"
    limite = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout
    until page.evaluate_script(script)
      flunk("l'éditeur Lexxy de #{racine} n'a jamais été hydraté") if
        Process.clock_gettime(Process::CLOCK_MONOTONIC) > limite
      sleep 0.1
    end
  end

  # ── ÉCRIRE DANS L'ÉDITEUR, PAR UN COLLAGE ───────────────────────────────────
  #
  # CAUSE NOMMÉE, mesurée sur ce banc les 2026-09-12 (passes rouge puis verte) :
  # le clavier synthétique de Chrome headless ne porte PAS dans cet éditeur-ci —
  # celui d'un événement NON DÉMARRÉ, révélé par le dépliant « Mes notes ». Le
  # texte s'affichait dans le `contenteditable` puis disparaissait à la
  # réconciliation de Lexical, sans qu'aucun `lexxy:change` soit parti.
  #
  # On écrit donc par un COLLAGE, comme `builder_test` (#1073) : un événement
  # `paste` que Lexical traite par son propre chemin d'entrée, sans dépendre d'un
  # geste clavier qui se perd. Le geste est rejoué tant que la base n'a rien vu —
  # et le banc DIT ce qui a manqué plutôt que de continuer sur un éditeur vide.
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

  def ecrire_et_attendre!(texte, extrait, essais: 3)
    selecteur = "[data-testid=meeting-note-mine] lexxy-editor [contenteditable]"
    essais.times do
      page.evaluate_script("(#{COLLER_JS})(#{selecteur.to_json}, #{texte.to_json})")
      next unless has_selector?(selecteur, text: extrait, wait: 5)

      limite = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
      loop do
        return true if ma_note_dit?(extrait)
        break if Process.clock_gettime(Process::CLOCK_MONOTONIC) > limite

        sleep 0.1
      end
    end
    flunk("l'autosave de ma note n'a jamais atterri après #{essais} collages (#{extrait.inspect})")
  end

  def ecrire_ma_note!(texte)
    Current.user = @orga
    @entry.meeting_notes.create!(user: @orga, body: "<div>#{texte}</div>")
  ensure
    Current.user = nil
  end

  def ma_note_dit?(extrait)
    note = MeetingNote.find_by(schedule_entry_id: @entry.id, user_id: @orga.id)
    note && note.body.to_plain_text.include?(extrait)
  end

  # LE CLONE DE CACHE, REJOUÉ À LA MAIN. Deux gestes, dans l'ordre où Turbo les
  # fait subir au contrôleur : l'éditeur cesse de dire quoi que ce soit (il n'est
  # pas hydraté), puis l'élément quitte le document — ce qui appelle
  # `disconnect()`, donc le flush. `valeur: nil` = la `value` n'existe même pas.
  def deshydrater_et_deconnecter!(selecteur, valeur:)
    page.execute_script(<<~JS, selecteur, valeur)
      const [ selecteur, valeur ] = [ arguments[0], arguments[1] ]
      const section = document.querySelector(selecteur)
      const editor = section.querySelector("lexxy-editor")
      Object.defineProperty(editor, "value", { get: () => (valeur === null ? undefined : valeur), configurable: true })
      section.remove()
    JS
  end

  # Pendant TOUTE la fenêtre, la note garde son texte. Une assertion négative ne
  # peut pas « attendre » : on surveille, et le premier vide fait tomber le banc.
  def refuser_le_vidage!(message)
    fin = Process.clock_gettime(Process::CLOCK_MONOTONIC) + FENETRE_ECRITURE
    while Process.clock_gettime(Process::CLOCK_MONOTONIC) < fin
      note = MeetingNote.find_by(schedule_entry_id: @entry.id, user_id: @orga.id)
      flunk("#{message} — la note n'existe plus en base") if note.nil?
      flunk(message) if note.body.to_plain_text.strip.empty?
      sleep 0.1
    end
  end
end
