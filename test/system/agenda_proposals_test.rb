require "application_system_test_case"

# ISC-1576→1582 — LES PROPOSITIONS, AU NAVIGATEUR. Le parcours de Michael :
# un participant propose un point, À PART de l'ordre du jour ; l'organisateur
# l'ajoute à l'ordre du jour, en supprime un autre, et en reporte un troisième
# à la prochaine réunion du même type — après avoir été PRÉVENU qu'il n'y en
# avait pas encore.
#
# Sert aussi de banc de captures pour la PR (desktop 1440 · mobile 390).
class AgendaProposalsTest < ApplicationSystemTestCase
  setup do
    @orga = users(:one)
    @participant = users(:two)
    @hub = hubs(:wallonie)
    @orga.memberships.find_by(hub: @hub).update!(created_at: 10.years.ago)
    @participant.memberships.find_by(hub: @hub)&.update!(created_at: 10.years.ago)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga)
    [ @orga, @participant ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga).root_recording
    @type = @hub.meeting_types.create!(name: "Semisto Day")
    @entry = reunion!("Semisto Day — automne", 3.days.from_now.change(hour: 9, min: 30))
    @recording = @entry.recording
    @entry.designate_organizers!([ @orga.id ])
    @entry.designate_participants!([ @orga.id, @participant.id ])

    Current.user = @orga
    @entry.agenda_items.create!(kind: "point", title: "Météo et tour d'ouverture", duration_minutes: 15, position: 0)
    @entry.agenda_items.create!(kind: "point", title: "Bilan du cursus", duration_minutes: 30, position: 1)
    Current.user = nil
  end

  teardown { Current.user = nil }

  def reunion!(titre, quand)
    Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: quand, ends_at: quand + 3.hours, meeting_type: @type),
      title: titre).recordable
  end

  # Le clic qui se perd avant la connexion de `disclosure`, puis la frappe qui
  # tombe dans un panneau encore `inert` (mesuré : le titre restait vide et le
  # descriptif perdait son premier mot). On attend un panneau RÉELLEMENT ouvert —
  # ni inert, ni caché — avant de taper, et on vérifie ce qui a été tapé.
  PANNEAU_OUVERT_JS = <<~JS.freeze
    (() => {
      const p = document.querySelector("[data-testid=proposals-section] [data-disclosure-target=panel]")
      return !!p && !p.inert && getComputedStyle(p).visibility === "visible" && p.getBoundingClientRect().height > 40
    })()
  JS

  def ouvrir_le_formulaire!
    wait_for_stimulus("disclosure", scope: "[data-testid=proposals-section] [data-controller~=disclosure]")
    3.times do
      js_click "[data-testid=proposal-add-toggle]"
      20.times do
        return true if page.evaluate_script(PANNEAU_OUVERT_JS)
        sleep 0.1
      end
    end
    flunk("le dépliant « Proposer un point » ne s'est jamais ouvert")
  end

  # La VALEUR posée par `js_fill` (le helper du socle, reprise sur nœud périmé
  # comprise), et c'est une parade assumée. Mesuré le 2026-09-29 sur ce banc :
  # pour un compte NON administrateur (users(:two), et un compte créé de zéro),
  # AUCUNE touche envoyée par WebDriver n'atteint la page — pas un `keydown`,
  # même en capture sur `window`, focus pourtant posé — et c'est vrai SANS cette
  # section rendue, et sur l'accueil aussi. users(:one) tape normalement.
  # L'anomalie est celle du banc, pas de la fonctionnalité ; le formulaire réel,
  # soumis au bouton et rejoué par le serveur, reste entièrement exercé.
  def saisir!(champ, texte) = js_fill(champ, texte)

  def proposition!(titre, description = nil)
    Current.user = @participant
    @entry.agenda_proposals.create!(author: @participant, title: titre, description: description)
  ensure
    Current.user = nil
  end


  test "le participant propose un point, à part de l'ordre du jour, et peut le retirer — sans gestes d'organisateur" do
    sign_in_as @participant
    visit schedule_entry_path(@recording)
    assert_selector "[data-testid=proposals-section]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=proposals-empty]"

    ouvrir_le_formulaire!
    saisir! "agenda_proposal[title]", "Budget de la pépinière 2027"
    saisir! "agenda_proposal[description]", "Deux devis à comparer avant fin octobre."
    js_click "[data-testid=proposal-submit]"

    within "[data-testid=proposals-section]" do
      assert_selector "[data-testid=proposal-title]", text: "Budget de la pépinière 2027"
      assert_selector "[data-testid=proposal-author]", text: @participant.display_name
      assert_selector "[data-testid=proposals-count]", text: "1 en attente"
      # L'AUTEUR retire la sienne ; il ne valide, ne reporte ni ne supprime.
      assert_selector "[data-testid=proposal-withdraw]", visible: true
      assert_no_selector "[data-testid=proposal-accept]", visible: true
      assert_no_selector "[data-testid=proposal-postpone]", visible: true
    end
    # À PART : l'ordre du jour n'a pas bougé.
    assert_selector "[data-testid=agenda-point]", count: 2
    assert_equal 1, @entry.agenda_proposals.count

    capturer("propositions-participant")
  end

  test "l'organisateur ajoute à l'ODJ, est prévenu qu'il n'y a pas de prochaine réunion, reporte une fois planifiée, et supprime" do
    budget = proposition!("Budget de la pépinière 2027", "Deux devis à comparer avant fin octobre.")
    serre = proposition!("Réparer la serre")
    doublon = proposition!("Tour météo (doublon)")

    sign_in_as @orga
    visit schedule_entry_path(@recording)
    assert_selector "[data-testid=proposals-section][data-proposals-organizer=true]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=proposal]", count: 3
    # L'organisateur n'est pas l'auteur : « Retirer » s'efface devant « Supprimer ».
    assert_no_selector "[data-testid=proposal-withdraw]", visible: true
    capturer("propositions-organisateur")

    # ── VALIDER → le point arrive en FIN d'ordre du jour, porté par l'auteur.
    js_click "#row_agenda_proposal_#{budget.id} [data-testid=proposal-accept]"
    assert_no_selector "#row_agenda_proposal_#{budget.id}", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=agenda-point]", count: 3
    assert_selector "[data-testid=agenda-point]:last-child [data-testid=agenda-item-title]", text: "Budget de la pépinière 2027"
    assert_selector "[data-testid=agenda-point]:last-child [data-testid=agenda-item-description]", text: "Deux devis à comparer"
    assert_equal @participant.id, @entry.agenda_items.reload.last.owner_id

    # ── REPORTER sans prochaine réunion → PRÉVENU, aucun bouton qui échouerait.
    js_click "#row_agenda_proposal_#{serre.id} [data-testid=proposal-postpone]"
    assert_selector "[data-testid=proposal-postpone-modal]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=proposal-postpone-impossible]",
                    text: "Aucune prochaine réunion « Semisto Day » n'est planifiée : planifie-la d'abord pour y reporter ce point."
    assert_no_selector "[data-testid=proposal-postpone-confirm]"
    capturer("propositions-report-impossible")
    js_click "[data-testid=proposal-postpone-close]"
    assert_no_selector "[data-testid=proposal-postpone-modal]", wait: ATTENTE_SERVEUR
    assert_selector "#row_agenda_proposal_#{serre.id}"

    # ── On planifie la suivante, et le report NOMME sa destination.
    suivante = reunion!("Semisto Day — hiver", 30.days.from_now.change(hour: 9))
    js_click "#row_agenda_proposal_#{serre.id} [data-testid=proposal-postpone]"
    assert_selector "[data-testid=proposal-postpone-target]", text: "Semisto Day — hiver", wait: ATTENTE_SERVEUR
    capturer("propositions-report-cible")
    js_click "[data-testid=proposal-postpone-confirm]"
    assert_selector "[data-testid=proposal-notice]", text: "Reporté à « Semisto Day — hiver »", wait: ATTENTE_SERVEUR
    assert_no_selector "#row_agenda_proposal_#{serre.id}"
    assert_equal suivante.id, serre.reload.schedule_entry_id

    # ── SUPPRIMER, confirmé dans une modale qui nomme ce qui part.
    js_click "#row_agenda_proposal_#{doublon.id} [data-testid=proposal-delete]"
    assert_selector "[data-testid=proposal-delete-modal] [data-testid=proposal-delete-subject]", text: "Tour météo (doublon)", wait: ATTENTE_SERVEUR
    js_click "[data-testid=proposal-delete-confirm]"
    assert_no_selector "#row_agenda_proposal_#{doublon.id}", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=proposals-empty]"
    assert_empty @entry.agenda_proposals.reload

    # ── Là-bas, la proposition reportée reste une PROPOSITION, et le dit.
    visit schedule_entry_path(suivante.recording)
    assert_selector "[data-testid=proposal-title]", text: "Réparer la serre", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=proposal-postponed-from]", text: "reporté du"
    assert_no_selector "[data-testid=agenda-point]"
    capturer("propositions-reportee-arrivee")
  end

  # Décision Michael 29/09 — une réunion TERMINÉE ne reçoit plus de proposition ;
  # celles qui restent se reportent encore.
  test "réunion terminée : plus de formulaire, la fiche le dit, l'organisateur reporte encore" do
    serre = proposition!("Réparer la serre")
    @entry.start_meeting!(@orga)
    @entry.end_meeting!(@orga)
    suivante = reunion!("Semisto Day — hiver", 30.days.from_now.change(hour: 9))

    sign_in_as @participant
    visit schedule_entry_path(@recording)
    assert_selector "[data-testid=proposals-closed]", text: "Réunion terminée", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=proposal-add-toggle]"
    assert_selector "[data-testid=proposal-title]", text: "Réparer la serre"
    capturer("propositions-reunion-terminee-participant")

    sign_in_as @orga
    visit schedule_entry_path(@recording)
    assert_selector "[data-testid=proposals-closed]", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=proposal-add-toggle]"
    capturer("propositions-reunion-terminee-organisateur")
    js_click "#row_agenda_proposal_#{serre.id} [data-testid=proposal-postpone]"
    assert_selector "[data-testid=proposal-postpone-target]", text: "Semisto Day — hiver", wait: ATTENTE_SERVEUR
    js_click "[data-testid=proposal-postpone-confirm]"
    assert_selector "[data-testid=proposal-notice]", text: "Reporté à « Semisto Day — hiver »", wait: ATTENTE_SERVEUR
    assert_equal suivante.id, serre.reload.schedule_entry_id
  end

  TAIRE_LES_BARRES_JS = <<~JS.freeze
    const taire = arguments[0]
      document.querySelectorAll("body *").forEach((el) => {
        if (taire) {
          const pos = getComputedStyle(el).position
          if ((pos === "fixed" || pos === "sticky") && !el.closest("dialog")) {
            el.dataset.captureTu = el.style.visibility || "-"
            el.style.visibility = "hidden"
          }
        } else if (el.dataset.captureTu) {
          el.style.visibility = el.dataset.captureTu === "-" ? "" : el.dataset.captureTu
          delete el.dataset.captureTu
        }
      })
  JS

  # Captures desktop et mobile (390) par le chemin sanctionné du socle
  # (`emuler_viewport!` + `capturer_cadre!`) : le cadre va de l'ordre du jour
  # au bas des propositions — la sœur et sa section, l'une sous l'autre — ou,
  # quand une modale est ouverte, c'est l'écran visible. À 390 px, rien ne doit
  # déborder latéralement.
  def capturer(nom)
    dir = Rails.root.join("tmp", "screenshots")
    FileUtils.mkdir_p(dir)
    VUES_CAPTURE.each do |label, (largeur, hauteur), dpr, mobile|
      emuler_viewport!(largeur, hauteur, dpr: dpr, mobile: mobile)
      if mobile
        deborde = page.evaluate_script("document.documentElement.scrollWidth").to_i
        assert deborde <= largeur, "#{nom} : la page déborde à #{largeur} px (#{deborde} px)"
      end
      cadre = page.evaluate_script(<<~JS)
        (() => {
          const modale = document.querySelector("dialog[open]")
          if (modale) return { x: 0, y: window.scrollY, width: #{largeur}, height: window.innerHeight }
          const haut = document.querySelector("[data-testid=agenda-section]") || document.getElementById("propositions")
          const bas = document.getElementById("propositions")
          const y = Math.max(0, haut.getBoundingClientRect().top + window.scrollY - 24)
          const fin = bas.getBoundingClientRect().bottom + window.scrollY + 24
          return { x: 0, y: y, width: #{largeur}, height: Math.round(fin - y) }
        })()
      JS
      # Les barres FIXES (en-tête, My Bar) se composent à leur place dans le
      # viewport, donc au milieu d'un cadre plus haut que lui : on les tait le
      # temps de la photo, jamais pendant les assertions.
      page.execute_script(TAIRE_LES_BARRES_JS, true)
      capturer_cadre!(dir.join("#{nom}-#{label}.png").to_s, cadre)
      page.execute_script(TAIRE_LES_BARRES_JS, false)
    end
  ensure
    rendre_la_fenetre_au_desktop!
  end
end
