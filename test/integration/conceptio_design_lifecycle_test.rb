require "test_helper"

# ISC-956→959 (#1061) — LE CYCLE DE VIE D'UN DESIGN SAIT ENFIN DIRE TROIS CHOSES.
#
# Le cycle avait six phases et ne savait dire ni ce qui vient après le chantier,
# ni ce qui dort, ni ce qui n'a jamais abouti. Les trois trous se rebouchent au
# même endroit, et ce banc les tient ensemble parce qu'ils ne valent qu'ensemble :
#
#   ISC-956 — « Co-gestion » est une PHASE, insérée entre la mise en œuvre et la
#             fin. La preuve qui compte n'est pas qu'elle existe : c'est que tout
#             ce qui lit le cycle en DÉRIVE et n'a pas eu à être recodé — rail,
#             chips, badge, menu « passer à », `PhaseTransition`, scopes, OpenAPI,
#             et la phrase du portail.
#   ISC-957 — « En veille » est un DRAPEAU : il n'efface pas l'étape. Un test qui
#             se contenterait de lire le badge « En veille » passerait alors même
#             que la phase aurait été écrasée — on vérifie donc que `design_phase`
#             n'a PAS bougé, et qu'elle est toujours celle qu'affiche la ligne.
#   ISC-958 — « Sans suite » archive et conserve. La conséquence portail est
#             prouvée ici plutôt que découverte en prod, et le silence (aucun
#             email) est une assertion, pas une intention.
#   ISC-959 — ce qui est sorti des en-cours se retrouve, et rien ne fuit au porteur.
class ConceptioDesignLifecycleTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")

    @worksite = Project.create!(hub: @hub, name: "Beauvechain", kind: "design", creator: @user,
                                access: "all_access", design_phase: "detailed_design")
    @pending_request = Project.create!(hub: @hub, name: "Genappe", kind: "design", creator: @user,
                               access: "all_access", design_phase: "offer")

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  # ── ISC-956 — « Co-gestion » ───────────────────────────────────────────────

  test "ISC-956 : la phase s'insère entre la mise en œuvre et la fin, sans rien déplacer" do
    assert_equal %w[reception offer pre_design detailed_design implementation co_management completed],
                 Project::DESIGN_PHASES
    assert_equal "Co-gestion", Project.design_phase_label("co_management")
    # L'insertion ne renomme, ne supprime ni ne réordonne rien.
    assert_equal %w[reception offer], Project::DESIGN_REQUEST_PHASES
    assert_equal "completed", Project::DESIGN_PHASES.last
  end

  test "ISC-956 : un design y passe, l'historique l'enregistre et le scope l'inclut" do
    assert_difference -> { PhaseTransition.count }, 1 do
      post project_phase_transitions_path(@worksite, return_to: "designs"),
           params: { phase_transition: { to_phase: "co_management" } }
    end
    assert_equal "co_management", @worksite.reload.design_phase
    # Le scope des en-cours l'inclut d'office : il est le complément des phases
    # de demande, il ne liste pas les phases une à une.
    assert_includes Project.design_in_progress.pluck(:id), @worksite.id
    assert_not_includes Project.design_requests.pluck(:id), @worksite.id
  end

  test "ISC-956 : la validation d'inclusion l'accepte, et refuse toujours une phase inventée" do
    transition = PhaseTransition.new(from_phase: "implementation", to_phase: "co_management")
    assert transition.valid?, transition.errors.full_messages.join(", ")
    assert_not PhaseTransition.new(from_phase: nil, to_phase: "co-gestion").valid?
    assert_not @worksite.dup.tap { |p| p.design_phase = "cogestion" }.valid?
  end

  test "ISC-956 : le rail, les chips et le menu « passer à » la portent SANS avoir été recodés" do
    @worksite.update!(design_phase: "co_management")
    get conceptio_designs_path
    assert_response :success
    # Sept segments : le rail se dérive de la constante.
    assert_select "[data-testid=phase-rail] span", count: 7
    assert_select "[data-testid=phase-chip-co_management]", text: /Co-gestion 1/
    assert_select "[data-testid=row-phase]", text: "Co-gestion"

    get conception_tool_path(@worksite, creator: @user)
    assert_select "[data-testid=design-phase-badge]", text: "Co-gestion"
    # Le menu propose toutes les phases SAUF la courante — donc six, pas cinq.
    assert_select "[data-testid=phase-select] option", count: 6
    assert_select "[data-testid=phase-select] option[value=?]", "co_management", count: 0
  end

  # Le portail parle le cycle DANS SA VOIX : la phrase de Co-gestion s'adresse au
  # porteur, elle n'est pas la définition interne recopiée.
  test "ISC-956 : le portail a sa phrase pour Co-gestion, et elle n'est pas celle de l'interne" do
    sentence = I18n.t("my_semisto.designs.phase_help.co_management")
    assert sentence.present?, "chaque phase a sa phrase côté porteur"
    assert_not_equal Project.design_phase_label("co_management"), sentence
    Project::DESIGN_PHASES.each do |phase|
      assert I18n.t("my_semisto.designs.phase_help.#{phase}", default: "").present?,
        "le portail doit avoir une phrase pour #{phase}"
    end
  end

  # ── ISC-957 — « En veille » ────────────────────────────────────────────────

  test "ISC-957 : la mise en veille N'EFFACE PAS l'étape" do
    assert_difference -> { PhaseTransition.count }, 0 do
      post project_design_hold_path(@worksite, return_to: "designs"),
           params: { project: { design_on_hold_reason: "Permis en attente" } }
    end
    assert_redirected_to conceptio_designs_path

    @worksite.reload
    assert @worksite.design_on_hold?
    assert_equal Date.current, @worksite.design_on_hold_since
    assert_equal "Permis en attente", @worksite.design_on_hold_reason
    # LA question du lot : la phase n'a pas bougé d'un iota.
    assert_equal "detailed_design", @worksite.design_phase
  end

  test "ISC-957 : la ligne dit la veille SOUS la phase réelle — jamais à sa place" do
    @worksite.put_design_on_hold!(reason: "Permis en attente", since: Date.new(2026, 7, 3))
    get conceptio_designs_path

    assert_select "[data-testid=row-phase]", text: "Design détaillé"
    assert_select "[data-testid=row-hold]", text: /En veille/
    assert_select "[data-testid=row-hold]", text: /3 juil\. 2026/
    # ISC-556 — la fiche ne dit plus une chose sous un badge qui en dit une autre.
    get conception_tool_path(@worksite, creator: @user)
    assert_select "[data-testid=design-phase-badge]", text: "Design détaillé"
    assert_select "[data-testid=design-hold-badge]", text: /En veille/
  end

  test "ISC-957 : le chip « En veille » traverse toutes les phases" do
    @worksite.put_design_on_hold!
    sleeps_elsewhere = Project.create!(hub: @hub, name: "Andenne", kind: "design", creator: @user,
                                    access: "all_access", design_phase: "implementation")
    sleeps_elsewhere.put_design_on_hold!
    Project.create!(hub: @hub, name: "Chiny", kind: "design", creator: @user,
                    access: "all_access", design_phase: "pre_design")

    get conceptio_designs_path
    assert_select "[data-testid=hold-chip]", text: /En veille 2/
    assert_select "[data-testid=design-row]", count: 3

    get conceptio_designs_path(on_hold: 1)
    assert_select "[data-testid=design-row]", count: 2
    names = css_select("[data-testid=design-row-link]").map { |a| a.text.strip }
    assert_equal [ "Andenne", "Beauvechain" ], names,
      "deux phases différentes : le filtre traverse, il ne se pose pas phase par phase"
  end

  test "ISC-957 : les compteurs par phase comptent toujours les projets en veille" do
    get conceptio_designs_path
    before = css_select("[data-testid=phase-chip-detailed_design]").first.text

    @worksite.put_design_on_hold!
    get conceptio_designs_path
    assert_equal before, css_select("[data-testid=phase-chip-detailed_design]").first.text,
      "le total reste le total : la veille est un filtre transversal, pas une septième colonne du décompte"
    assert_select "[data-testid=phase-chip-all]", text: /1/
  end

  test "ISC-957 : réveiller efface les deux champs et rend la ligne à sa phase" do
    @worksite.put_design_on_hold!(reason: "Permis en attente")

    delete project_design_hold_path(@worksite, return_to: "designs")
    assert_redirected_to conceptio_designs_path

    @worksite.reload
    assert_not @worksite.design_on_hold?
    assert_nil @worksite.design_on_hold_since
    assert_nil @worksite.design_on_hold_reason
    assert_equal "detailed_design", @worksite.design_phase
  end

  test "ISC-957 : la veille se pose aussi depuis la fiche, avec sa date et sa raison" do
    post project_design_hold_path(@worksite),
         params: { project: { design_on_hold_since: "2026-07-03", design_on_hold_reason: "Le client se tait" } }
    assert_redirected_to project_conception_path(@worksite)

    @worksite.reload
    assert_equal Date.new(2026, 7, 3), @worksite.design_on_hold_since
    assert_equal "Le client se tait", @worksite.design_on_hold_reason
  end

  # ── ISC-958 — « Sans suite » ───────────────────────────────────────────────

  test "ISC-958 : classer sans suite archive, conserve, et sort des deux listes" do
    assert_no_emails do
      post project_design_outcome_path(@pending_request, return_to: "requests"),
           params: { project: { design_outcome: "declined", design_outcome_note: "Budget trop serré" } }
    end
    assert_redirected_to conceptio_requests_path

    @pending_request.reload
    assert_equal "archived", @pending_request.status
    assert_equal "declined", @pending_request.design_outcome
    assert_equal "Budget trop serré", @pending_request.design_outcome_note
    assert_equal Date.current, @pending_request.design_closed_on
    # La phase ne bouge pas : on la retrouvera telle quelle en reprenant.
    assert_equal "offer", @pending_request.design_phase

    # Sortie des deux listes en-cours, sans une ligne de filtre de plus.
    get conceptio_requests_path
    assert_select "[data-testid=request-name]", text: "Genappe", count: 0
    get conceptio_designs_path
    assert_select "[data-testid=design-row-link]", text: "Genappe", count: 0
  end

  test "ISC-958 : seule une DEMANDE se classe — un chantier commencé est refusé au modèle" do
    assert_raises(Project::DesignNotARequest) { @worksite.drop_design!(outcome: "declined") }

    # Et par la porte HTTP, qui n'est pas un second mécanisme mais la même règle.
    post project_design_outcome_path(@worksite, return_to: "designs"),
         params: { project: { design_outcome: "declined" } }
    assert_response :see_other
    assert_equal "active", @worksite.reload.status
    assert_nil @worksite.design_outcome
  end

  test "ISC-958 : un motif inventé est refusé" do
    assert_raises(ActiveRecord::RecordInvalid) { @pending_request.drop_design!(outcome: "peut-etre") }
    assert_equal "active", @pending_request.reload.status
  end

  test "ISC-958 : reprendre restaure le projet EXACTEMENT dans sa phase et efface l'issue" do
    @pending_request.drop_design!(outcome: "no_reply", note: "Trois relances sans retour")

    delete project_design_outcome_path(@pending_request)
    assert_redirected_to conceptio_requests_path

    @pending_request.reload
    assert_equal "active", @pending_request.status
    assert_nil @pending_request.design_outcome
    assert_nil @pending_request.design_outcome_note
    assert_nil @pending_request.design_closed_on
    assert_equal "offer", @pending_request.design_phase

    get conceptio_requests_path
    assert_select "[data-testid=request-name]", text: "Genappe"
  end

  # CONSÉQUENCE ASSUMÉE, prouvée plutôt que découverte en prod.
  test "ISC-958 : un design classé sans suite disparaît de « Mon jardin » et répond 404" do
    bearer = bearer_of!(@pending_request)
    sign_in_holder(bearer)

    get "/my/designs/#{@pending_request.id}"
    assert_response :success, "avant le classement, le porteur voit son jardin"

    @pending_request.drop_design!(outcome: "declined", note: "Budget trop serré")

    get "/my/designs/#{@pending_request.id}"
    assert_response :not_found, "un projet classé sans suite n'existe plus pour son porteur"
    get "/my/designs"
    assert_select "[data-testid=designs-empty]"
  end

  # ── ISC-959 — retrouver, et ne rien laisser fuir ───────────────────────────

  test "ISC-959 : les classées sans suite se retrouvent depuis le triage, avec tout ce qu'on garde" do
    @pending_request.drop_design!(outcome: "declined", note: "Budget trop serré", on: Date.new(2026, 8, 12))

    get conceptio_requests_path
    assert_response :success
    assert_select "[data-testid=dropped-section]"
    assert_select "[data-testid=dropped-count]", text: "1"
    assert_select "[data-testid=dropped-row]", count: 1
    assert_select "[data-testid=dropped-name]", text: "Genappe"
    assert_select "[data-testid=dropped-outcome]", text: "Offre refusée"
    assert_select "[data-testid=dropped-note]", text: /Budget trop serré/
    assert_select "[data-testid=dropped-date]", text: /12 août 2026/
    assert_select "[data-testid=resume-design]"
  end

  # La section ne ramasse pas tout ce qui est archivé : un projet rangé à la main
  # n'a pas été « classé sans suite », et la corbeille reste invisible (#807).
  test "ISC-959 : la section ne montre QUE les archivés porteurs d'un motif" do
    range = Project.create!(hub: @hub, name: "Rangé à la main", kind: "design", creator: @user,
                            access: "all_access", design_phase: "offer")
    range.archive!
    discarded = Project.create!(hub: @hub, name: "Jeté", kind: "design", creator: @user,
                           access: "all_access", design_phase: "offer")
    discarded.update!(design_outcome: "declined", design_closed_on: Date.current, status: "trashed")
    @pending_request.drop_design!(outcome: "no_reply")

    get conceptio_requests_path
    assert_select "[data-testid=dropped-row]", count: 1
    assert_select "[data-testid=dropped-name]", text: "Genappe"
    assert_select "[data-testid=dropped-name]", text: "Rangé à la main", count: 0
    assert_select "[data-testid=dropped-name]", text: "Jeté", count: 0
  end

  test "ISC-959 : ni la veille ni le classement ne fuient jamais au porteur" do
    @worksite.put_design_on_hold!(reason: "Permis bloqué à l'urbanisme", since: Date.new(2026, 7, 3))
    bearer = bearer_of!(@worksite)
    sign_in_holder(bearer)

    get "/my/designs/#{@worksite.id}"
    assert_response :success
    body = response.body
    [ "En veille", "Permis bloqué à l'urbanisme", "Offre refusée", "Restée sans réponse",
      "Classer sans suite", "3 juil. 2026" ].each do |leak|
      assert_no_match(/#{Regexp.escape(leak)}/, body,
        "« #{leak} » est une note d'équipe : elle n'a rien à faire sur Mon jardin")
    end
    # …et la page dit toujours ce qu'elle doit dire.
    assert_select "[data-testid=design-phase-help]", text: /plan détaillé/
  end

  private

  # Un porteur, son contact, son compte de portail — la chaîne réelle
  # (`contacts.member_id`), pas un raccourci qui prouverait autre chose.
  def bearer_of!(design)
    member = members(:one_member)
    contact = Contact.create!(hub: @hub, kind: "person", first_name: "Paul", last_name: "Porteur",
                              email: member.email, member: member)
    ProjectHolder.create!(project: design, contact: contact, primary: true)
    member
  end

  # Le portail se connecte par lien signé — patron des autres bancs My Semisto.
  def sign_in_holder(member)
    reset!
    MySemisto::AuthThrottle.reset!
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
  end
end
