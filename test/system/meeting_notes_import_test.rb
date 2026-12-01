require "application_system_test_case"

# ISC-1047→1051 (#1162) — IMPORTER SES NOTES DEPUIS WORD, AU NAVIGATEUR.
#
# La boucle entière, sur le fichier DORÉ (`notes-reunion-word.docx`, les formes
# que Word écrit : styles de titre, numbering.xml, rels de lien, tableau,
# image) : j'ouvre la modale, je joins le fichier, j'importe — et le contenu
# APPARAÎT DANS L'ÉDITEUR LEXXY, titres et listes compris, sans que la page
# soit quittée (D14). Puis je tape un mot, l'autosave repart, je RECHARGE : le
# contenu importé ET le mot sont là. Sert aussi de banc de captures pour la PR.
class MeetingNotesImportSystemTest < ApplicationSystemTestCase
  DORE = "test/fixtures/files/notes-reunion-word.docx".freeze

  setup do
    @orga = users(:one)
    @hub = hubs(:wallonie)
    @orga.memberships.find_by(hub: @hub).update!(created_at: 10.years.ago)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                               creator: @orga, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @orga).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
                                    recordable: ScheduleEntry.new(starts_at: 1.hour.from_now),
                                    title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @orga.id ])
    @entry.designate_participants!([ @orga.id ])
    @entry.start_meeting!(@orga)
    sign_in_as @orga
  end

  teardown { Current.user = nil }

  def valeur_de_lediteur
    page.evaluate_script("document.querySelector('[data-testid=meeting-note-mine] lexxy-editor')?.value")
  end

  # `frapper_dans_lediteur!` VIDE l'éditeur avant de taper — c'est ce qu'il faut
  # partout ailleurs, et exactement ce qu'il ne faut pas ici : on veut écrire À
  # LA SUITE du contenu importé, pour prouver que l'autosave repart dessus sans
  # le perdre. Le curseur est donc posé à la fin par une vraie sélection DOM,
  # puis la frappe part comme d'habitude (de vrais événements d'entrée —
  # l'autosave écoute `lexxy:change`).
  def taper_a_la_suite!(selecteur, texte, extrait: texte, timeout: ATTENTE_SERVEUR)
    limite = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout
    loop do
      # #1350 — la capture, le clic de mise au point et la pose du curseur sont un
      # TOUT : l'éditeur riche se re-rend (import, hydratation Lexical), et le nœud
      # trouvé à la ligne d'avant peut être mort à la ligne d'après. Le geste
      # rejoué ne fait que replacer un curseur — rien ne part deux fois. La boucle
      # qui l'entoure, elle, ne surveille QUE l'atterrissage de la frappe.
      zone = sur_le_noeud_vivant!("curseur en fin de #{selecteur}") do
        cible = find(selecteur)
        cible.click
        page.execute_script(<<~JS, cible)
          const el = arguments[0]
          el.focus()
          const range = document.createRange()
          range.selectNodeContents(el)
          range.collapse(false)
          const selection = window.getSelection()
          selection.removeAllRanges()
          selection.addRange(range)
        JS
        cible
      end
      zone.send_keys(texte)
      return zone if has_selector?(selecteur, text: extrait, wait: 5)
      flunk("la frappe à la suite n'a jamais atterri (#{extrait.inspect})") if
        Process.clock_gettime(Process::CLOCK_MONOTONIC) > limite
    end
  end

  test "j'importe un .docx : l'éditeur se remplit, ça se réédite, et l'autosave continue" do
    visit schedule_entry_path(@recording)
    assert_selector "[data-testid=meeting-note-mine] lexxy-editor .lexxy-editor__content", wait: 10
    wait_for_stimulus("meeting-notes")
    wait_for_stimulus("modal")

    # LE GESTE — sous « Mes notes », sur la ligne d'état.
    js_click "[data-testid=meeting-note-import]"
    assert_selector "dialog[data-testid=meeting-note-import-modal][open]", wait: 10
    within "dialog[data-testid=meeting-note-import-modal][open]" do
      assert_text "Importer mes notes depuis Word"
      assert_text "images et tableaux ne le sont pas"
      # Note vide : aucun choix ajouter/remplacer à poser.
      assert_no_selector "[data-testid=meeting-note-import-mode-replace]"
    end
    screenshot_fullpage("reunions-import-word-modale")

    attach_file "file", Rails.root.join(DORE).to_s, make_visible: true
    js_click "dialog[data-testid=meeting-note-import-modal][open] [data-testid=meeting-note-import-submit]"

    # LA MODALE SE FERME (elle est remplacée avec le wrapper) et l'ÉDITEUR se
    # remplit — titres et listes, dans le Lexxy lui-même.
    assert_no_selector "dialog[data-testid=meeting-note-import-modal][open]", wait: 15
    assert_selector "[data-testid=meeting-note-mine] lexxy-editor h2", text: "Réunion du 8 septembre", wait: 15
    assert_selector "[data-testid=meeting-note-mine] lexxy-editor h4", text: "Décisions"
    assert_selector "[data-testid=meeting-note-mine] lexxy-editor ul li", text: "Relancer la coopérative"
    assert_selector "[data-testid=meeting-note-mine] lexxy-editor ol li", text: "On signe chez eux"
    assert_selector "[data-testid=meeting-note-mine] lexxy-editor a", text: "cooperative-ciney.be"
    assert_selector "[data-testid=meeting-note-status]", text: "Importé depuis notes-reunion-word.docx"
    assert_selector "[data-testid=meeting-note-import-warning]", text: "1 image ignorée"
    screenshot_fullpage("reunions-import-word-editeur")

    # ÇA SE RÉÉDITE SANS SURPRISE : ce que Lexxy resauvegarderait porte les
    # mêmes balises, et AUCUN <div> d'emballage.
    relu = valeur_de_lediteur
    assert_includes relu, "<h2>"
    assert_includes relu, "<ul>"
    assert_includes relu, "<strong>"
    assert_not_includes relu, "<div"

    # L'AUTOSAVE CONTINUE : je tape à la suite, ça part tout seul.
    taper_a_la_suite!("[data-testid=meeting-note-mine] lexxy-editor [contenteditable]",
                      "Ajout après import : commander la bâche.", extrait: "commander la bâche")
    attendre_en_base!("l'autosave après import n'a pas atterri") do
      note = MeetingNote.find_by(schedule_entry_id: @entry.id, user_id: @orga.id)
      note if note && note.body.to_plain_text.include?("commander la bâche")
    end

    # ET APRÈS RECHARGEMENT, LES DEUX SONT LÀ : l'importé et le tapé.
    visit schedule_entry_path(@recording)
    assert_selector "[data-testid=meeting-note-mine] lexxy-editor h2", text: "Réunion du 8 septembre", wait: 15
    assert_selector "[data-testid=meeting-note-mine] lexxy-editor", text: "commander la bâche"

    # UN REFUS répond DANS la modale, sans quitter la page ni toucher la note.
    js_click "[data-testid=meeting-note-import]"
    assert_selector "dialog[data-testid=meeting-note-import-modal][open]", wait: 10
    # La note dit désormais quelque chose : le choix ajouter/remplacer est là.
    assert_selector "[data-testid=meeting-note-import-mode-append]"
    assert_selector "[data-testid=meeting-note-import-mode-replace]"
    js_click "dialog[data-testid=meeting-note-import-modal][open] [data-testid=meeting-note-import-submit]"
    assert_selector "[data-testid=meeting-note-import-error]", text: "Choisis un fichier Word", wait: 15
    assert_selector "dialog[data-testid=meeting-note-import-modal][open]"
    screenshot_fullpage("reunions-import-word-refus")
    assert_selector "[data-testid=meeting-note-mine] lexxy-editor h2", text: "Réunion du 8 septembre"
  end
end
