require "application_system_test_case"

# Phase 12 T8 — le COMPTE RENDU au navigateur, de bout en bout.
#
# Le parcours prouvé est celui de Michael après une réunion : une réunion
# terminée avec ordre du jour, notes et actions → « Rédiger le compte rendu » →
# la carte badgée « Rédigé par Nova » apparaît → une action oubliée est
# suggérée → je l'accepte d'un clic et elle rejoint le relevé, SANS recharger.
#
# Nova est bouchonnée (`NovaBrain.respond` remplacé le temps du test) : aucune
# API d'inférence n'est appelée depuis un banc. Ce qu'on vérifie ici n'est pas
# le modèle, c'est la BOUCLE — geste → job → écriture → diffusion → DOM.
#
# Sert aussi de banc de captures pour la PR.
class MeetingMinutesTest < ApplicationSystemTestCase
  # Le banc système n'inclut pas les aides de file par défaut : on joue le job
  # nous-mêmes, comme le ferait le worker une seconde plus tard (patron
  # hub_export_test). C'est précisément ce qui rend la preuve du LIVE possible :
  # la page est déjà chargée quand le job écrit, donc la carte ne peut arriver
  # que par la diffusion Turbo.
  include ActiveJob::TestHelper

  REPONSE = <<~R.freeze
    === COMPTE RENDU ===
    ## L'essentiel
    - Le cursus tient sa promesse : 19 inscrits, deux abandons.
    - Le déménagement de la pépinière est calé sur octobre.

    ## Décisions
    - Un second devis d'irrigation sera demandé avant toute signature.

    ## Par sujet
    Parcelle sud — Mohammad : le devis de 2 400 € couvre le goutte-à-goutte des trois planches.

    === ACTIONS OUBLIÉES ===
    - Lancer l'appel aux membres pour les deux week-ends de déménagement | « il faut lancer l'appel aux membres maintenant »
  R

  setup do
    @orga = users(:one)
    @hub = hubs(:wallonie)
    # Le hub courant d'une session est la première appartenance — on ancre
    # l'organisateur sur wallonie (même parade que meeting_mode_test).
    @orga.memberships.find_by(hub: @hub).update!(created_at: 10.years.ago)
    @membre = users(:two)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                               creator: @orga, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @orga).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.days.ago.change(hour: 9), ends_at: 2.days.ago.change(hour: 17)),
      title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.update!(meeting_type: @hub.meeting_types.create!(name: "Semisto Day"))
    @entry.designate_organizers!([ @orga.id ])
    @entry.designate_participants!([ @orga.id, @membre.id ])
    # Le gabarit du hub, écrit en Adminland (D4) — son titre doit s'afficher.
    NovaSkill.create!(hub: @hub, title: "Compte rendu Semisto", kind: NovaSkill::MINUTES_TEMPLATE,
                      body: "## L'essentiel\n## Décisions\n## Par sujet")

    # La matière : un ordre du jour, la note de quelqu'un, une action relevée.
    @entry.agenda_items.create!(kind: "point", title: "Parcelle sud", owner: @membre,
                               duration_minutes: 45, position: 0)
    Current.user = @membre
    @entry.meeting_notes.create!(user: @membre,
      body: "<p>Irrigation : demander un second devis à la coopérative de Ciney.</p>")
    @entry.meeting_actions.create!(body: "Demander un second devis d'irrigation",
                                  created_by: @membre, owner: @orga)
    Current.user = nil
    @entry.start_meeting!(@orga)
    @entry.end_meeting!(@orga)
  end

  # Nova bouchonnée pour la durée du bloc — jamais d'appel réseau depuis un banc.
  def with_nova(reponse = REPONSE)
    original = NovaBrain.method(:respond)
    NovaBrain.define_singleton_method(:respond) { |**_kwargs| reponse }
    yield
  ensure
    NovaBrain.define_singleton_method(:respond, original)
  end

  test "je demande le compte rendu, il arrive badgé Nova, et j'accepte l'action oubliée" do
    sign_in_as @orga
    visit schedule_entry_path(@recording)

    # AVANT : la section existe, vide, et le geste est offert à l'organisateur.
    assert_selector "[data-testid=meeting-minutes-section]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=meeting-minutes-empty]", text: "Pas encore de compte rendu."
    # ISC-1033 (#1113) — le geste de Nova s'appelle désormais « Demander à
    # Nova », parce qu'un second geste de même rang (« Écrire le compte rendu »)
    # est né à côté de lui : deux boutons nommés « Rédiger… » et « Écrire… » ne
    # se distinguent pas.
    assert_selector "[data-testid=meeting-minutes-write]", text: "Demander à Nova"
    assert_selector "[data-testid=meeting-minutes-write-manual]", text: "Écrire le compte rendu"
    assert_no_selector "[data-testid=meeting-suggestions]"

    # LE GESTE. La réponse ne rend RIEN du compte rendu — juste le message « Nova
    # rédige… ». Le job tourne ensuite, hors requête ; si la carte apparaît sans
    # qu'on recharge, c'est que la boucle entière a tourné jusqu'à la diffusion.
    js_click "[data-testid=meeting-minutes-write]"
    assert_text "Nova rédige le compte rendu", wait: ATTENTE_SERVEUR
    with_nova { perform_enqueued_jobs(only: MeetingMinutesJob) }

    assert_selector "[data-testid=meeting-minutes-nova-badge]", text: "Rédigé par Nova", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=meeting-minutes-stamp]", text: /gabarit « Compte rendu Semisto »/
    assert_selector "[data-testid=meeting-minutes-body]", text: /Le cursus tient sa promesse/
    assert_selector "[data-testid=meeting-minutes-body] h2", text: "L'essentiel"
    screenshot_fullpage("reunions-t8-compte-rendu")

    # ISC-831 — l'action oubliée est SUGGÉRÉE, preuve à l'appui.
    assert_selector "[data-testid=meeting-suggestion-body]", text: /Lancer l'appel aux membres/
    assert_selector "[data-testid=meeting-suggestion-quote]", text: /lancer l'appel aux membres maintenant/
    assert_equal 1, @entry.meeting_actions.count, "rien ne rejoint le relevé tout seul"
    screenshot_fullpage("reunions-t8-actions-oubliees")

    # UN CLIC, et elle rejoint le relevé — fetch + jeton CSRF de la page → 204 →
    # diffusion → DOM. Rien ne revient par la réponse : la ligne à l'écran est
    # la preuve du tour complet.
    js_click "[data-testid=meeting-suggestion-accept]"
    assert_selector "[data-testid=meeting-action-body]", text: /Lancer l'appel aux membres/, wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=meeting-suggestions]"
    assert_eventually(2) { @entry.meeting_actions.count }
    assert_equal User.nova, @entry.meeting_actions.order(:id).last.created_by
    screenshot_fullpage("reunions-t8-action-acceptee")
  end

  test "un compte rendu écrit à la main n'est remplacé qu'après confirmation" do
    @entry.update!(minutes: "<p>Compte rendu tapé à la main par Michael.</p>")

    sign_in_as @orga
    visit schedule_entry_path(@recording)

    assert_selector "[data-testid=meeting-minutes-body]", text: /tapé à la main/, wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=meeting-minutes-nova-badge]"

    # Le geste ouvre une MODALE (dialog natif), il n'écrase rien tout seul.
    js_click "[data-testid=meeting-minutes-write]"
    assert_selector "dialog[data-testid=meeting-minutes-overwrite-modal][open]", wait: ATTENTE_SERVEUR
    screenshot_fullpage("reunions-t8-modale-protection")
    assert_includes @entry.reload.minutes.body.to_plain_text, "tapé à la main"

    js_click "[data-testid=meeting-minutes-write-confirm]"
    assert_text "Nova rédige le compte rendu", wait: ATTENTE_SERVEUR
    # `only:` — le serveur du banc peut encore déposer dans la file un job du
    # test PRÉCÉDENT (une diffusion visant un événement que son rollback a
    # effacé) : on ne joue que le job de CE geste (relevé sur PR #1516).
    with_nova { perform_enqueued_jobs(only: MeetingMinutesJob) }

    assert_selector "[data-testid=meeting-minutes-nova-badge]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=meeting-minutes-body]", text: /Le cursus tient sa promesse/
  end

  # ISC-1033/1034 (#1113) — ÉCRIRE SON COMPTE RENDU SOI-MÊME, sans passer par le
  # formulaire de tout l'événement. Le geste existait ; il se cachait derrière un
  # lien gris « Modifier ». Ce banc prouve les trois choses qui comptent : il se
  # VOIT, il ouvre un éditeur sur le compte rendu SEUL, et la garde qui protège
  # un texte humain contre Nova ne se perd pas dans le déplacement.
  test "j'écris le compte rendu moi-même, et Nova ne l'écrase plus sans confirmation" do
    sign_in_as @orga
    visit schedule_entry_path(@recording)

    # DEUX gestes, même bouton, même rang — aucun n'est le défaut par la taille.
    assert_selector "[data-testid=meeting-minutes-write-manual]", text: "Écrire le compte rendu",
                    wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=meeting-minutes-write]", text: "Demander à Nova"
    classes = %w[meeting-minutes-write-manual meeting-minutes-write].map do |t|
      page.evaluate_script("document.querySelector('[data-testid=#{t}]').className")
    end
    assert_equal classes.first, classes.last,
                 "les deux gestes doivent porter le même habit : « pas uniquement automatique », pas « l'inverse »"

    # L'éditeur est là, replié : la page ne s'alourdit pas d'un champ ouvert.
    assert_equal 0, page.evaluate_script(<<~JS)
      Math.round(document.querySelector('[data-testid=meeting-minutes-writer] > [data-disclosure-target="panel"]')
        .getBoundingClientRect().height)
    JS

    js_click "[data-testid=meeting-minutes-write-manual]"
    frapper_dans_lediteur!("[data-testid=meeting-minutes-editor] [contenteditable]",
                           "On a décidé de commander deux mille plants.",
                           extrait: "deux mille plants")
    js_submit "[data-testid=meeting-minutes-save]"

    assert_selector "[data-testid=meeting-minutes-body]", text: /deux mille plants/, wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=meeting-minutes-nova-badge]"
    assert_eventually(true) { @entry.reload.minutes_written_by_hand? }
    screenshot_fullpage("1113-compte-rendu-a-la-main")

    # LA GARDE, intacte : Nova demande confirmation avant de remplacer.
    js_click "[data-testid=meeting-minutes-write]"
    assert_selector "dialog[data-testid=meeting-minutes-overwrite-modal][open]", wait: ATTENTE_SERVEUR
    assert_includes @entry.reload.minutes.body.to_plain_text, "deux mille plants"
  end

  # Michael, 2026-10-26 — « les organisateurs doivent pouvoir éditer le compte
  # rendu de Nova, et il doit être noté sur base de quoi il a été rédigé ».
  test "le compte rendu de Nova dit ses sources, se modifie, et la retouche est signée" do
    with_nova { MeetingMinutesJob.perform_now(@entry.id, @orga.id) }
    sign_in_as @orga
    visit schedule_entry_path(@recording)

    # LES SOURCES : présentes ET absentes, puis le détail par point.
    within "[data-testid=meeting-minutes-sources]" do
      assert_selector "[data-testid=meeting-minutes-source-audio][data-present=false]", text: "Pas d'enregistrement audio"
      assert_selector "[data-testid=meeting-minutes-source-transcript][data-present=false]", text: "Pas de retranscription"
      assert_selector "[data-testid=meeting-minutes-source-notes]", text: @membre.display_name
      assert_selector "[data-testid=meeting-minutes-source-point]", text: /Parcelle sud/
    end
    screenshot_fullpage("compte-rendu-sources")

    # LE GESTE « Modifier », prérempli avec le texte de Nova.
    assert_selector "[data-testid=meeting-minutes-write-manual]", text: "Modifier le compte rendu"
    js_click "[data-testid=meeting-minutes-write-manual]"
    assert_selector "[data-testid=meeting-minutes-editor]", text: /Le cursus tient sa promesse/,
                    wait: ATTENTE_SERVEUR
    # On COMPLÈTE le texte de Nova (curseur en fin d'éditeur) plutôt que de le
    # remplacer : c'est le geste de la retouche.
    sur_le_noeud_vivant!("compléter le compte rendu en fin d'éditeur") do
      zone = find("[data-testid=meeting-minutes-editor] [contenteditable]", visible: :all)
      page.execute_script(<<~JS, zone)
        const zone = arguments[0]
        zone.focus()
        const plage = document.createRange()
        plage.selectNodeContents(zone.lastElementChild || zone)
        plage.collapse(false)
        const selection = window.getSelection()
        selection.removeAllRanges()
        selection.addRange(plage)
      JS
      zone.send_keys(" On commandera deux mille plants.")
    end
    assert_selector "[data-testid=meeting-minutes-editor]", text: /deux mille plants/, wait: ATTENTE_SERVEUR
    js_submit "[data-testid=meeting-minutes-save]"

    assert_selector "[data-testid=meeting-minutes-body]", text: /deux mille plants/, wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=meeting-minutes-nova-badge]", text: "Rédigé par Nova"
    assert_selector "[data-testid=meeting-minutes-retouche]", text: /Retouché par #{@orga.display_name}/
    assert_selector "[data-testid=meeting-minutes-body]", text: /Le cursus tient sa promesse/
    screenshot_fullpage("compte-rendu-retouche")
  end

  test "un simple membre lit le compte rendu mais ne le fait pas rédiger" do
    @entry.write_nova_minutes!("<p>Trois chiffres.</p>", template_title: "Compte rendu Semisto")

    sign_in_as @membre
    visit schedule_entry_path(@recording)

    assert_selector "[data-testid=meeting-minutes-nova-badge]", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=meeting-minutes-write]"
  end
end
