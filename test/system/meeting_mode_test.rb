require "application_system_test_case"

# Phase 12 T3 — le MODE RÉUNION au navigateur, de bout en bout : l'organisateur
# démarre → deux colonnes + bandeau + durée (ISC-819/823) → sa propre présence
# s'allume par le canal Cable (ISC-820 : abonnement → battement → diffusion →
# DOM, la boucle entière) → il passe au point 2 (marqué, temps affiché —
# ISC-828, transporté par la diffusion Turbo : la réponse du
# POST est un 204) → un commentaire posté PENDANT → fin en modale → séparateurs
# dans le fil (ISC-829) + Participants sous l'en-tête avec les présents réels.
# Sert aussi de banc de captures pour la PR.
class MeetingModeTest < ApplicationSystemTestCase
  setup do
    @orga = users(:one)
    @hub = hubs(:wallonie)
    # Le hub COURANT d'une session est la première appartenance — on ancre
    # l'organisateur sur wallonie (même parade que agenda_odj_test).
    @orga.memberships.find_by(hub: @hub).update!(created_at: 10.years.ago)
    @lecteur = users(:two)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                               creator: @orga, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @orga).root_recording
    type = @hub.meeting_types.create!(name: "Semisto Day", description: "un par trimestre")
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
                                    recordable: ScheduleEntry.new(starts_at: 1.hour.from_now, meeting_type: type),
                                    title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @orga.id ])
    @entry.designate_participants!([ @orga.id, @lecteur.id ])
    Current.user = @orga
    @meteo = @entry.agenda_items.create!(kind: "point", title: "Météo et tour d'ouverture", duration_minutes: 15, position: 0)
    @bilan = @entry.agenda_items.create!(kind: "point", title: "Bilan du cursus", duration_minutes: 30, position: 1)
    Current.user = nil
    # Un commentaire AVANT la réunion : c'est lui qui donne un « avant » aux
    # séparateurs (un séparateur ne se rend que s'il sépare).
    Recording.compose!(bucket: @project, creator: @lecteur, parent: @recording,
                       recordable: Comment.new(body: "Je voudrais qu'on parle du bar."), title: nil)
             .update_columns(created_at: 2.days.ago)
    sign_in_as @orga
  end

  # ── #1231 — POURQUOI L'ORACLE EST `comment-body` ET PAS `comment-thread` ─────
  #
  # Ce banc rougissait UNE PASSE SUR DEUX sur `main`, toujours au même endroit :
  # « expected to find css "dialog[data-testid=meeting-end-modal][open]" ».
  # Relevé du 2026-09-15, fichier ciblé sous verrou, dix passes : 5 rouges / 10.
  #
  # LA CAUSE, MESURÉE (sonde JS posée juste avant le clic, journal des
  # événements Turbo horodaté depuis le chargement de la page) :
  #
  #   1. `assert_selector "[data-testid=comment-thread]", text: texte` est un
  #      ORACLE FAUX. Le composeur (`[data-testid=comment-form]`, avec son
  #      `lexxy-editor`) vit À L'INTÉRIEUR de `section[data-testid=comment-thread]`
  #      (`shared/_comment_thread.html.erb`) : le texte qu'on vient d'écrire dans
  #      l'éditeur SATISFAIT l'assertion à l'instant même où on l'y pose, avant
  #      tout aller-retour serveur. Le helper rendait donc la main pendant que la
  #      requête était encore en vol — mesuré : sonde posée à t=2627 ms,
  #      `turbo:submit-end` à t=2729, `turbo:load` à t=2773.
  #   2. `CommentsController#create` répond par un `redirect_to` : Turbo Drive
  #      fait une VISITE PLEINE PAGE et remplace `<body>`.
  #   3. Le clic sur « Terminer la réunion » part à t=2645 et FONCTIONNE — la
  #      sonde relève `dialog_ouvert_juste_apres: true`, le contrôleur `modal`
  #      du bandeau était bien connecté (`bandeau_connecte: true`) et le clic a
  #      porté sur le bon nœud (`meme_noeud: true`).
  #   4. 128 ms plus tard, le rendu de la visite en vol emporte le bandeau, son
  #      bouton ET le `<dialog>` OUVERT ; la page fraîche en rend un neuf, FERMÉ
  #      (`bandeau_meme_noeud: false`, `dialog_open: false`). L'assertion attend
  #      alors 20 s un `[open]` qui ne peut plus arriver.
  #
  # Ce n'est donc NI un clic avalé, NI un contrôleur Stimulus en retard, NI une
  # diffusion Turbo — c'est une navigation que le banc n'avait pas attendue. Le
  # produit n'est pas en cause : la modale meurt avec la page que l'utilisateur
  # a lui-même fait recharger en postant son commentaire ; personne ne peut
  # cliquer « Terminer » 18 ms après « Commenter ».
  #
  # LA PARADE : attendre un état que SEUL l'aller-retour serveur peut produire —
  # le commentaire RENDU comme ligne du fil (`[data-testid=comment-body]`, dans
  # `shared/_comment_line`). Quand il est là, la visite Turbo est terminée, et
  # plus aucun rendu n'est en vol derrière le geste suivant.
  def poster_commentaire(texte)
    assert_selector "[data-testid=comment-form] lexxy-editor .lexxy-editor__content", wait: 10
    page.execute_script(%(document.querySelector("[data-testid=comment-form] lexxy-editor").value = "<div>#{texte}</div>"))
    page.execute_script(%(document.querySelector("[data-testid=comment-form]").requestSubmit()))
    assert_selector "[data-testid=comment-thread] [data-testid=comment-body]", text: texte
  end

  test "démarrer → deux colonnes + présence → point 2 marqué et minuté → commentaire pendant → fin → séparateurs + présents réels" do
    visit schedule_entry_path(@recording)

    # AVANT — l'agencement historique : ni grille, ni sidebar, ni Participants.
    assert_selector "[data-testid=agenda-section]", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=meeting-columns]"
    assert_no_selector "[data-testid=meeting-participants]"

    # DÉMARRER (D9) — la page passe en mode réunion.
    js_submit "[data-testid=meeting-start]"
    assert_selector "[data-testid=meeting-banner]"
    assert_selector "[data-testid=meeting-running-since]", text: /En réunion depuis/

    # ISC-819 — deux colonnes : colonne principale + sidebar. ISC-1052 (#1167) a
    # déplacé le relevé d'actions DANS la colonne principale — « l'objet central
    # d'une réunion, pas une annexe de marge » — et la sidebar ne garde que les
    # Participants. L'assertion suivait encore l'agencement d'avant, et main est
    # rouge ici depuis #1195 : elle dit maintenant les deux places, celle qu'on
    # veut et celle qu'on ne veut plus.
    assert_selector "[data-testid=meeting-columns]"
    assert_selector "[data-testid=meeting-columns] [data-testid=meeting-actions-slot]", visible: :all
    # ISC-1444 (2026-09-21) — plus de sidebar : la colonne de droite est la note
    # du point en cours, et la présence est un bandeau compact sous le titre.
    assert_no_selector "[data-testid=meeting-sidebar]"
    assert_selector "[data-testid=meeting-notes-column] [data-testid=agenda-note-panel]"
    assert_selector "[data-testid=meeting-columns] > div.lg\\:col-span-3 [data-testid=meeting-participants]"

    # ISC-820 — la boucle de présence ENTIÈRE : le canal s'abonne, bat, le
    # serveur rediffuse la section, le rond de l'organisateur passe au vert.
    assert_selector "[data-testid=meeting-participant][data-user-id='#{@orga.id}'][data-present='true']", wait: 10
    # Le lecteur, absent, reste gris.
    assert_selector "[data-testid=meeting-participant][data-user-id='#{@lecteur.id}'][data-present='false']"
    screenshot_fullpage("reunions-t3-pendant")

    # ISC-828 — passer au point 1, puis au point 2 : l'avancement est MANUEL,
    # la réponse un 204 — tout ce qui change à l'écran arrive par la diffusion.
    js_click "#row_agenda_item_#{@meteo.id} [data-testid=agenda-item-make-current]"
    assert_selector "[data-testid=agenda-point][data-agenda-current='true']", text: "Météo", wait: 10

    js_click "#row_agenda_item_#{@bilan.id} [data-testid=agenda-item-make-current]"
    assert_selector "[data-testid=agenda-point][data-agenda-current='true']", text: "Bilan du cursus", wait: 10
    # Le temps passé s'affiche (« 0 min / 30 min prévues »). ISC-1060 (#1168) :
    # le point ENJAMBÉ n'est plus coché d'office — sauter un point ne le traite
    # pas ; sa case reste offerte, vide.
    assert_selector "[data-testid=agenda-point][data-agenda-current='true'] [data-testid=agenda-item-duration][data-live='true']", text: %r{min / 30 min}
    assert_selector "#row_agenda_item_#{@meteo.id} [data-testid=agenda-item-cover][data-covered='false']"
    screenshot_fullpage("reunions-t3-point-courant")

    # D11 — le fil reste ouvert PENDANT : un commentaire se poste sans quitter la page.
    poster_commentaire "Le devis d'irrigation est dans Docs et Fichiers."

    # TERMINER — la modale de confirmation (D14), comme en T1. `scope:` vise le
    # BANDEAU : sans lui, la garde interroge le premier `[data-controller~=modal]`
    # du document, c'est-à-dire le lanceur de feedback de l'en-tête — elle
    # répondait « oui » sans rien dire du bouton qu'on s'apprête à cliquer (#1231).
    wait_for_stimulus("modal", scope: "[data-testid=meeting-banner]")
    js_click "[data-testid=meeting-end]"
    assert_selector "dialog[data-testid=meeting-end-modal][open]"
    js_submit "[data-testid=meeting-end-confirm]"

    # APRÈS — badge, plus de grille ni de sidebar, Participants sous l'en-tête
    # (D12) avec les présents réels : l'organisateur a été VU pendant.
    assert_selector "[data-testid=meeting-ended-badge]", text: "Terminée"
    assert_no_selector "[data-testid=meeting-banner]"
    assert_no_selector "[data-testid=meeting-sidebar]"
    assert_selector "[data-testid=meeting-participants]"
    assert_selector "[data-testid=meeting-participant][data-user-id='#{@orga.id}'] [data-testid=meeting-attended-mark]"

    # Un commentaire APRÈS donne son groupe au second séparateur.
    poster_commentaire "Merci pour la journée, je complète le compte rendu."

    # ISC-829/D15 — les DEUX séparateurs, dans l'ordre du déroulé.
    assert_selector "[data-testid=thread-separator]", count: 2
    # Capybara lit le texte RENDU — la CSS uppercase des séparateurs comprise.
    assert_selector "[data-testid=thread-separator]", text: "PENDANT LA RÉUNION"
    assert_selector "[data-testid=thread-separator]", text: "APRÈS LA RÉUNION"
    separateurs = all("[data-testid=thread-separator]").map(&:text)
    assert_equal [ "PENDANT LA RÉUNION", "APRÈS LA RÉUNION" ], separateurs
    screenshot_fullpage("reunions-t3-apres")
  end
end
