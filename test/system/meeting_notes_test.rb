require "application_system_test_case"

# Phase 12 T4 (ISC-812) — les notes au navigateur, la boucle ENTIÈRE : pendant
# la réunion, l'organisateur écrit SA note (autosave Lexxy → base), la note de
# l'autre s'affiche en lecture (« Autres prises de notes »), sa modale LARGE
# s'ouvre sans quitter la page (D14), et quand l'AUTEUR modifie sa note, la
# modale OUVERTE se met à jour chez le lecteur sans rechargement — le live se
# prouve depuis le document abonné (D6, record-level). Sert aussi de banc de
# captures pour la PR.
class MeetingNotesSystemTest < ApplicationSystemTestCase
  setup do
    @orga = users(:one)
    @hub = hubs(:wallonie)
    # Le hub COURANT d'une session est la première appartenance — on ancre
    # l'organisateur sur wallonie (même parade que meeting_mode_test).
    @orga.memberships.find_by(hub: @hub).update!(created_at: 10.years.ago)
    @lecteur = users(:two)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                               creator: @orga, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @orga).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
                                    recordable: ScheduleEntry.new(starts_at: 1.hour.from_now),
                                    title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @orga.id ])
    @entry.designate_participants!([ @orga.id, @lecteur.id ])
    @entry.start_meeting!(@orga)
    # La note de l'AUTRE, écrite par sa porte à lui (Current.user = auteur,
    # comme sa requête l'aurait fait) : c'est elle qu'on lira en modale.
    Current.user = @lecteur
    @note_lecteur = @entry.meeting_notes.create!(user: @lecteur,
      body: "<div>Irrigation : demander un second devis à la coopérative de Ciney avant de signer.</div>")
    Current.user = nil
    sign_in_as @orga
  end

  teardown { Current.user = nil }

  test "j'écris ma note (autosave), j'ouvre celle de l'autre en modale, elle vit sous mes yeux" do
    visit schedule_entry_path(@recording)

    # PENDANT la réunion : la section est pleine (D1) — mon éditeur est là.
    assert_selector "[data-testid=meeting-notes]"
    assert_selector "[data-testid=meeting-note-mine] lexxy-editor .lexxy-editor__content", wait: 10

    # La note de l'autre est listée (« Notes de … », prénom du mockup)…
    prenom = @lecteur.display_name.split(" ").first
    assert_selector "[data-testid=meeting-note-row][data-note-user='#{@lecteur.id}']", text: "Notes de #{prenom}"
    # … avec son extrait en clair.
    assert_selector "[data-testid=meeting-note-row]", text: /second devis/

    # J'ÉCRIS ma note — frappe réelle : lexxy:change → débounce → PATCH → base.
    # Le contrôleur porte l'écoute de l'autosave : taper avant qu'il soit
    # connecté, c'est taper dans le vide (l'eager Stimulus est asynchrone, et
    # sous charge il arrive APRÈS la frappe).
    wait_for_stimulus("meeting-notes")
    # #1042 — CAUSE NOMMÉE : frappe clavier headless perdue sous charge. La garde
    # de la ligne suivante a montré un éditeur resté vide (passe du 2026-09-02,
    # charge 42). `frapper_dans_lediteur!` rejoue la frappe — de VRAIS événements
    # d'entrée, puisque l'autosave écoute `lexxy:change` — en vidant d'abord.
    frapper_dans_lediteur!("[data-testid=meeting-note-mine] lexxy-editor [contenteditable]",
                           "Le devis irrigation est valide.", extrait: "irrigation est valide")
    # La frappe a bien atterri DANS l'éditeur avant qu'on attende la base :
    # sépare « je n'ai pas tapé » de « l'autosave n'est pas parti ».
    assert_selector "[data-testid=meeting-note-mine] lexxy-editor [contenteditable]", text: "irrigation est valide", wait: 10
    attendre_en_base!("l'autosave de ma note n'a pas atterri") do
      note = MeetingNote.find_by(schedule_entry_id: @entry.id, user_id: @orga.id)
      note if note && note.body.to_plain_text.include?("irrigation est valide")
    end
    # L'accusé du mockup : « Enregistré à l'instant ».
    assert_selector "[data-testid=meeting-note-status]", text: "Enregistré à l'instant"

    # Ma sauvegarde a rediffusé la liste : MA ligne y est arrivée chez tout le
    # monde — mais MOI je ne la vois pas (masquée par la règle CSS du wrapper).
    assert_selector "[data-testid=meeting-note-row][data-note-user='#{@orga.id}']", visible: :hidden, wait: 10
    assert_no_selector "[data-testid=meeting-note-row][data-note-user='#{@orga.id}']", visible: :visible
    screenshot_fullpage("reunions-t4-notes-pendant")

    # J'OUVRE la modale de l'autre — LARGE, une colonne, sans quitter la page.
    js_click "[data-testid=meeting-note-row][data-note-user='#{@lecteur.id}']"
    assert_selector "dialog[data-testid=meeting-note-modal][open]", wait: 10
    within "dialog[data-testid=meeting-note-modal][open]" do
      assert_selector "h3", text: "Notes de #{prenom}"
      assert_selector "[data-testid=meeting-note-modal-content]", text: /second devis à la coopérative de Ciney/
      assert_selector "[data-testid=meeting-note-live]", text: "en direct"
      assert_text "Lecture seule — #{prenom} écrit, tu lis"
    end
    screenshot_fullpage("reunions-t4-notes-modale")

    # L'AUTEUR modifie sa note — la modale OUVERTE se met à jour chez moi, sans
    # rechargement : c'est le remplacement record-level du corps (D6).
    Current.user = @lecteur
    @note_lecteur.update!(body: "<div>Ciney a répondu : 1 900 € posé — on signe chez eux.</div>")
    Current.user = nil
    within "dialog[data-testid=meeting-note-modal][open]" do
      assert_selector "[data-testid=meeting-note-modal-content]", text: /1 900 € posé — on signe chez eux/, wait: 10
      assert_no_text "second devis à la coopérative"
    end

    # FERMABLE (D14) — la croix rend la page telle quelle, réunion en cours.
    js_click "dialog[data-testid=meeting-note-modal][open] [data-testid=meeting-note-modal-close]"
    assert_no_selector "dialog[data-testid=meeting-note-modal][open]"
    assert_selector "[data-testid=meeting-banner]"
  end
end
