require "application_system_test_case"

# ISC-864/865 (#1024) — LA FIN DE RÉUNION PROPOSE, ELLE N'IMPOSE PAS.
#
# Le banc regarde la page d'un PARTICIPANT pendant que l'organisateur termine.
# Pas deux navigateurs : la diffusion est injectée depuis le process de test
# (`end_meeting!`), et l'adaptateur cable `async` la livre pour de vrai au
# navigateur ouvert — c'est exactement le chemin de production, sans le coût
# d'une seconde session.
#
# Ce qu'il prouve, et c'est le gate du Semisto Day du 04/09 : la bannière
# arrive, ce qu'on était en train d'ÉCRIRE ne bouge pas d'un caractère, « Plus
# tard » laisse une pastille qui recharge, et une page déjà à jour ne voit rien.
class MeetingEndedNoticeTest < ApplicationSystemTestCase
  setup do
    @orga = users(:one)
    @orga.update!(full_name: "Michael")
    @lecteur = users(:two)
    @hub = @lecteur.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                               creator: @orga, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @orga).root_recording
    type = @hub.meeting_types.create!(name: "Semisto Day", description: "un par trimestre")
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
                                    recordable: ScheduleEntry.new(starts_at: 1.hour.ago, ends_at: 3.hours.from_now,
                                                                  meeting_type: type),
                                    title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @orga.id ])
    sign_in_as @lecteur
  end

  test "la bannière arrive sans emporter la saisie, « Plus tard » laisse la pastille, « Recharger » recharge" do
    @entry.start_meeting!(@orga)
    visit schedule_entry_path(@recording)

    assert_selector "[data-testid=meeting-banner]"
    assert_no_selector "[data-testid=meeting-ended-notice]", visible: :all
    wait_for_stimulus("meeting-notes")
    wait_for_stimulus("disclosure")

    # DEUX saisies en cours, et le contraste est tout le sujet : le champ
    # d'action n'a AUCUN filet (un rechargement l'efface), la note en a un.
    js_click "[data-testid=meeting-actions-add-toggle]"
    action_en_cours = "Racheter des plants de cassis"
    js_fill_selector "[data-testid=meeting-action-body-field]", action_en_cours

    note_en_cours = "On a décidé de garder la haie côté prairie."
    # On attend la PROMOTION du custom element (l'import de Lexxy est
    # dynamique) avant de poser `.value` : sur un élément non promu, ça crée
    # une propriété propre qui masquerait l'accesseur à l'upgrade — patron
    # `fill_rich_editor` de docs_files_parity_test.
    assert_selector "[data-testid=meeting-note-mine] lexxy-editor .lexxy-editor__content", wait: 10
    # #1350 — la capture vit sous la reprise partagée : la promotion du custom
    # element REMPLACE le nœud, et c'est exactement la fenêtre visée ici.
    sur_le_noeud_vivant!("éditeur de ma note de réunion") do
      page.execute_script("arguments[0].value = arguments[1]",
                          find("[data-testid=meeting-note-mine] lexxy-editor"),
                          "<div>#{note_en_cours}</div>")
    end
    assert_selector "[data-testid=meeting-note-mine] lexxy-editor", text: note_en_cours, wait: ATTENTE_SERVEUR

    # L'ORGANISATEUR TERMINE — ailleurs. Rien n'est cliqué dans CE navigateur.
    @entry.end_meeting!(@orga)

    assert_selector "[data-testid=meeting-ended-banner]"
    assert_selector "[data-testid=meeting-ended-message]", text: "Michael a terminé la réunion"
    assert_selector "[data-testid=meeting-ended-reload]", text: "Recharger la page"
    assert_selector "[data-testid=meeting-ended-later]", text: "Plus tard"

    # RIEN N'A BOUGÉ : pas de rechargement, la page est toujours en réunion et
    # les deux saisies sont intactes.
    assert page.has_selector?("[data-testid=meeting-banner]"), "la page ne s'est pas rechargée toute seule"
    assert_equal action_en_cours, find("[data-testid=meeting-action-body-field]").value
    assert_selector "[data-testid=meeting-note-mine] lexxy-editor", text: note_en_cours
    # « La bannière ne recouvre pas les gestes de la page » — ça se MESURE. Les
    # deux gestes toujours à l'écran sont la barre permanente (collante en haut)
    # et My Bar (fixe en bas) : on demande au navigateur qui reçoit vraiment le
    # clic à leur aplomb, aux deux largeurs.
    assert_gestes_atteignables!
    captures("reunions-1024-banniere")

    # « PLUS TARD » — l'information se réduit, elle ne disparaît pas.
    js_click "[data-testid=meeting-ended-later]"
    assert_no_selector "[data-testid=meeting-ended-banner]"
    assert_selector "[data-testid=meeting-ended-pill]", text: "Réunion terminée"
    assert_equal action_en_cours, find("[data-testid=meeting-action-body-field]").value,
                 "« Plus tard » ne touche pas non plus à la saisie"
    assert_selector "[data-testid=meeting-banner]"
    captures("reunions-1024-pastille")

    # LA PASTILLE RECHARGE — et c'est le seul rechargement de tout le banc.
    js_click "[data-testid=meeting-ended-pill]"
    assert_selector "[data-testid=meeting-ended-badge]", text: "Terminée"
    assert_no_selector "[data-testid=meeting-banner]"
    assert_no_selector "[data-testid=meeting-ended-notice]", visible: :all
  end

  test "une page DÉJÀ à jour ne voit pas la bannière — la détection lit le DOM" do
    @entry.start_meeting!(@orga)
    @entry.end_meeting!(@orga)

    # La page post-réunion RESTE abonnée au flux (l'abonnement tient dès que la
    # réunion n'est plus à venir) : c'est exactement la situation de
    # l'organisateur redirigé par son propre POST.
    visit schedule_entry_path(@recording)
    assert_selector "[data-testid=meeting-ended-badge]"
    assert_no_selector "[data-testid=meeting-banner]"

    # Le piège d'un test comme celui-ci, c'est de prouver qu'on a regardé trop
    # tôt. On POSTE un guetteur AVANT la diffusion : il note qu'elle est bien
    # arrivée (sinon l'assertion serait creuse) et si la bannière a été visible
    # ne serait-ce qu'un instant — `hidden` de départ oblige, elle ne doit
    # jamais l'être.
    page.execute_script(<<~JS)
      window.__banniereRecue = false
      window.__banniereVue = false
      new MutationObserver((lots) => {
        for (const lot of lots) {
          for (const node of lot.addedNodes) {
            if (node.nodeType !== 1) continue
            const el = node.matches('[data-testid=meeting-ended-notice]')
              ? node : node.querySelector('[data-testid=meeting-ended-notice]')
            if (!el) continue
            window.__banniereRecue = true
            if (!el.hidden) window.__banniereVue = true
          }
        }
      }).observe(document.body, { childList: true, subtree: true })
    JS

    @entry.broadcast_meeting_ended!(@orga)

    assert_eventually(true) { page.evaluate_script("window.__banniereRecue") }
    assert_not page.evaluate_script("window.__banniereVue"),
               "la bannière ne doit pas apparaître sur une page déjà en mode post-réunion"
    assert_no_selector "[data-testid=meeting-ended-notice]", visible: :all
    assert_empty page.evaluate_script(
      "document.querySelector('[data-testid=meeting-ended-slot]').innerHTML.trim()"
    )
  end

  private
    # Aucun des gestes permanents de la page n'est sous la bannière — vérifié au
    # point de clic, pas à l'œil, et aux deux largeurs (la bannière traverse
    # l'écran sous 640 px, elle se range à droite au-dessus).
    def assert_gestes_atteignables!
      [ DESKTOP, [ 390, 844 ] ].each do |taille|
        page.driver.browser.manage.window.resize_to(*taille)
        # `footer.fixed` et pas `footer` : la barre latérale des notifications
        # en porte un second, présent dans le DOM même repliée.
        { "la barre permanente" => "[data-testid=event-edit]", "My Bar" => "footer.fixed" }.each do |quoi, selecteur|
          dessus = page.evaluate_script(<<~JS, find(selecteur, visible: :all))
            ((node) => {
              const r = node.getBoundingClientRect()
              const top = document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2)
              return top ? !!top.closest('[data-testid=meeting-ended-notice]') : false
            })(arguments[0])
          JS
          assert_not dessus, "#{quoi} est recouverte par la bannière en #{taille.first} px"
        end
      end
      page.driver.browser.manage.window.resize_to(*DESKTOP)
    end

    # `js_fill` du cas de base passe par `find_field` (label/name) ; ici on vise
    # un testid, et la frappe reste synthétique pour la même raison qu'ailleurs.
    # #1350 — MÊME ENVELOPPE QUE `js_fill` : capture, script et relecture forment
    # un tout, et `sur_le_noeud_vivant!` le rejoue entier, `find` compris.
    def js_fill_selector(selector, value)
      sur_le_noeud_vivant!("js_fill_selector #{selector}") do
        el = find(selector)
        page.execute_script(
          "arguments[0].value = arguments[1]; arguments[0].dispatchEvent(new Event('input', {bubbles: true}))",
          el, value.to_s
        )
        assert_equal value.to_s, el.value
      end
    end

    # Captures À LA TAILLE DU VIEWPORT (pas `screenshot_fullpage`) : la bannière
    # est en position FIXE, une fenêtre étirée à la hauteur du document la
    # montrerait flottant au pied d'une page de trois écrans, ce qui n'est pas
    # ce qu'une personne voit. Mobile à 390 px comme demandé — depuis #1215,
    # `MOBILE` vaut 390 lui aussi. Le débordement horizontal est MESURÉ au passage :
    # une bannière fixe qui pousse la page hors de l'écran ne se voit pas sur
    # une capture (mémoire « resize_window ment » — on interroge le document).
    def captures(nom)
      dir = Rails.root.join("tmp", "screenshots")
      FileUtils.mkdir_p(dir)
      { desktop: DESKTOP, mobile: [ 390, 844 ] }.each do |label, taille|
        page.driver.browser.manage.window.resize_to(*taille)
        deborde = page.evaluate_script(
          "document.documentElement.scrollWidth > document.documentElement.clientWidth + 1"
        )
        assert_not deborde, "débordement horizontal en #{label} (#{taille.first} px)"
        page.save_screenshot(dir.join("#{nom}-#{label}.png").to_s)
      end
      page.driver.browser.manage.window.resize_to(*DESKTOP)
    end
end
