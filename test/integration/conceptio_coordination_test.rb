require "test_helper"

# ISC-948→952 (#1059) — LE GRANT `conceptio` EST LE DROIT DE COORDINATION.
#
# Design Labs est l'écran qu'on ouvre en réunion opérationnelle. Relevé en prod
# le 2026-09-02 : les 37 chantiers design du hub sont TOUS `invite_only`, onze
# personnes portent le grant — la réunion regardait donc trente-sept chantiers à
# travers onze fenêtres différentes, et seul un admin avait la vue d'ensemble.
#
# Ce banc tient les cinq moitiés de la décision de Michael, et il ne vaut que
# parce qu'il les tient ENSEMBLE :
#   ISC-948 — les deux listes montrent tous les chantiers, CHIFFRES COMPRIS ;
#   ISC-949 — un chantier s'ouvre en lecture, dans des bornes prouvées une par une ;
#   ISC-950 — l'écriture reste aux membres, sauf les deux gestes de réunion ;
#   ISC-951 — l'écran qui attribue le grant dit ce que le grant donne ;
#   ISC-952 — rien d'autre ne s'ouvre : la spine rend EXACTEMENT ce qu'elle rendait.
#
# La mesure d'ISC-948 est une COMPARAISON À DOUBLE SOURCE et pas une liste de
# nombres recopiés : l'écran rendu à la coordinatrice doit être identique à
# l'écran rendu à l'admin, qui, lui, a toujours tout vu. Une liste élargie dont
# les chiffres retomberaient à zéro passerait n'importe quelle assertion
# « ça s'affiche » — et trente lignes à zéro se lisent comme trente chantiers
# vides, ce qui est pire que trente lignes absentes.
class ConceptioCoordinationTest < ActionDispatch::IntegrationTest
  # Tous les projets sont `invite_only` À DESSEIN : c'est le seul régime où
  # coordination et appartenance se distinguent. Sur un `all_access`, tout membre
  # du hub entre déjà — un test y prouverait la mauvaise chose.
  setup do
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    @admin = users(:one) # admin du hub : il monte le décor et sert de source de comparaison

    Membership.find_or_create_by!(user: @admin, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @admin, hub: @hub, interface: "conceptio")

    # La coordinatrice : porteuse du grant, membre d'AUCUN projet design.
    @coordinator = User.create!(email_address: "coordination@exemple.be", password: "password",
                                  first_name: "Colette", last_name: "Coordination")
    Membership.create!(user: @coordinator, hub: @hub, role: "member")
    @grant = InterfaceGrant.create!(user: @coordinator, hub: @hub, interface: "conceptio")

    @worksite = create_design("Beauvechain", phase: "detailed_design")
    @pending_request = create_design("Genappe", phase: "offer")
    fill_in_data!(@worksite)
    Recording.compose!(bucket: @pending_request, creator: @admin,
                       recordable: Quote.new(vat_rate: "21"), title: "Devis Genappe")
             .recordable.send!(on: Date.new(2026, 8, 10))

    # Les trois exclusions d'ISC-949, montées ici pour que chaque borne ait un
    # sujet réel plutôt qu'un id inventé.
    @trash = create_design("Chantier jeté", phase: "detailed_design")
    @trash.update!(status: "trashed")
    @not_design = Project.create!(hub: @hub, name: "Cercle confidentiel", kind: "circle",
                                  creator: @admin, access: "invite_only")
    @elsewhere = Project.create!(hub: @other_hub, name: "Chantier catalan", kind: "design",
                                creator: @admin, access: "invite_only")
  end

  # ── ISC-948 — les deux listes, chiffres compris ────────────────────────────

  test "ISC-948 : l'écran Projets rend à la coordinatrice EXACTEMENT ce qu'il rend à l'admin" do
    reference = screen(@admin, conceptio_designs_path)
    view = screen(@coordinator, conceptio_designs_path)

    assert_includes view, "Beauvechain", "le chantier dont elle n'est pas membre doit être listé"
    assert_equal reference, view,
      "la coordinatrice doit voir la MÊME ligne que l'admin — libellés, compteurs et chiffres"
  end

  test "ISC-948 : les chiffres de la ligne ne retombent pas à zéro" do
    sign_in(@coordinator)
    get conceptio_designs_path
    assert_response :success

    # #1060 — l'écran est un tableau : les libellés vivent dans l'en-tête, une
    # seule fois, et chaque chiffre se lit dans SA cellule. C'est ce que la
    # cellule porte qui est vérifié ici, pas la phrase que la carte écrivait.
    assert_select "[data-testid=design-row]", count: 1
    assert_select "[data-testid=row-species]", text: "3"
    assert_select "[data-testid=row-catalogued]", text: "2/3"
    assert_select "[data-testid=row-hours]", text: "4,5 h"
    # Plants composés (`PlantedQuantities`, LA source) et prévu saisi en palette.
    assert_select "[data-testid=row-plants]", text: "12"
    assert_select "[data-testid=row-planned]", text: "30 prévus"
  end

  test "ISC-948 : l'écran Demandes montre toutes les demandes et le dernier devis de chacune" do
    reference = screen(@admin, conceptio_requests_path)
    view = screen(@coordinator, conceptio_requests_path)

    assert_includes view, "Genappe"
    assert_equal reference, view
    sign_in(@coordinator)
    get conceptio_requests_path
    # Le dernier devis passe par les recordings : sans le second geste d'ISC-948,
    # la pastille dirait « Aucun devis » sur une demande qui en porte un.
    assert_select "[data-testid=request-quote]", text: /Devis envoyé le/
  end

  test "ISC-948 : les compteurs des deux onglets comptent tous les chantiers du hub" do
    sign_in(@coordinator)
    get conceptio_requests_path
    assert_select "[data-testid=conceptio-tab-requests] span", text: "1"
    assert_select "[data-testid=conceptio-tab-projects] span", text: "1"
  end

  # ── ISC-949 — un chantier s'ouvre en lecture, et pas un de plus ────────────

  test "ISC-949 : chaque écran par design s'ouvre en lecture à la coordinatrice" do
    sign_in(@coordinator)

    reads_by_design.each do |name, query|
      query.call
      assert_response :success, "#{name} : un porteur du grant coordonne ce chantier, il doit l'ouvrir"
    end
  end

  test "ISC-949 : la page de l'outil « Conception » s'ouvre, et par sa porte stable" do
    sign_in(@coordinator)

    get project_conception_path(@worksite)
    assert_redirected_to concept_path(scene(@worksite))
    follow_redirect!
    assert_response :success
    assert_select "body", /Beauvechain/
  end

  test "ISC-949 borne : un projet à la corbeille reste invisible, même à un admin" do
    [ @coordinator, @admin ].each do |person|
      sign_in(person)
      get project_conception_editor_path(@trash)
      assert_response :not_found, "#807 — un projet jeté n'est accessible à PERSONNE"
      get conceptio_designs_path
      assert_no_match "Chantier jeté", response.body
    end
  end

  test "ISC-949 borne : un projet non-design invite_only reste 404" do
    sign_in(@coordinator)
    get project_conception_editor_path(@not_design)
    assert_response :not_found, "la coordination ne borde que le design"
    get project_conception_path(@not_design)
    assert_response :not_found
  end

  test "ISC-949 borne : le grant d'un hub n'ouvre rien dans un autre" do
    sign_in(@coordinator)
    get project_conception_editor_path(@elsewhere)
    assert_response :not_found, "aucune fuite inter-hubs — le grant est porté PAR hub"

    # Et l'inverse : porteuse du grant dans l'autre hub, elle n'y voit toujours
    # rien du hub d'ici. Le scope est ancré sur le hub COURANT.
    Membership.create!(user: @coordinator, hub: @other_hub, role: "member")
    InterfaceGrant.create!(user: @coordinator, hub: @other_hub, interface: "conceptio")
    sign_in(@coordinator, hub: @other_hub)
    get conceptio_designs_path
    assert_response :success
    assert_no_match "Beauvechain", response.body
    get project_conception_editor_path(@worksite)
    assert_response :not_found
  end

  test "ISC-949 : sans grant, rien ne change — un non-membre reste devant un 404" do
    without_grant = User.create!(email_address: "sans.grant@exemple.be", password: "password",
                              first_name: "Sacha", last_name: "Sansgrant")
    Membership.create!(user: without_grant, hub: @hub, role: "member")
    sign_in(without_grant)

    get project_conception_path(@worksite)
    assert_response :not_found
    get conceptio_designs_path
    assert_redirected_to root_path, "sans grant, la lentille reste fermée (ISC-934)"
  end

  # ── ISC-950 — les deux gestes de coordination, et rien d'autre ─────────────

  test "ISC-950 : la coordinatrice note la prochaine étape depuis la liste" do
    sign_in(@coordinator)

    patch project_design_path(@worksite, return_to: "designs"),
          params: { project: { design_next_step: "Julie rappelle pour caler la visite" } }
    assert_redirected_to conceptio_designs_path
    assert_equal "Julie rappelle pour caler la visite", @worksite.reload.design_next_step
  end

  test "ISC-950 : la coordinatrice fait passer une phase" do
    sign_in(@coordinator)

    assert_difference -> { PhaseTransition.count }, 1 do
      post project_phase_transitions_path(@worksite, return_to: "designs"),
           params: { phase_transition: { to_phase: "implementation" } }
    end
    assert_equal "implementation", @worksite.reload.design_phase
  end

  test "ISC-950 : les deux gestes ne sont PAS un passe-droit sur les autres champs du design" do
    sign_in(@coordinator)

    patch project_design_path(@worksite), params: { project: { design_area_m2: "9999" } }
    assert_equal I18n.t("conceptio.editor.roles.coordination_read_only"), flash[:alert]
    assert_nil @worksite.reload.design_area_m2, "la surface du terrain n'est pas une décision de réunion"

    # Et le refus ne se contourne pas en glissant le champ interdit à côté du permis.
    patch project_design_path(@worksite),
          params: { project: { design_next_step: "…", design_received_on: "2020-01-01" } }
    assert_nil @worksite.reload.design_received_on
  end

  test "ISC-950 : CHAQUE écriture interdite est refusée, une assertion par contrôleur" do
    hub_contact # monté AVANT le relevé : sa création est une écriture du CRM, pas du design
    sign_in(@coordinator)

    forbidden_writes.each do |name, query|
      before = Recording.count
      query.call
      assert_not response.successful?, "#{name} : une écriture de non-membre ne réussit pas"
      assert_equal before, Recording.count, "#{name} : aucun recording n'a été composé"
      # LA FORME DU REFUS EST LA RÈGLE, pas un détail : le chantier EXISTE pour
      # cette personne (elle le voit dans Design Labs), donc le refus dit « tu ne
      # l'écris pas » et jamais « ça n'existe pas ». Un contrôleur qui repartirait
      # en 404 rendrait la réponse dépendante de la route qu'on interroge —
      # exactement ce que la réconciliation du 2026-09-04 a supprimé.
      assert_not_equal 404, response.status,
        "#{name} : refus du rôle Lecteur attendu, pas un 404 — voir la règle en tête " \
        "de `ConceptionEditorRole` (404 = existence, refus = droit d'écrire)"
    end
  end

  test "ISC-950 : les mutations refusées laissent l'objet intact et le disent" do
    sign_in(@coordinator)

    post conception_patches_path,
         params: { concept_id: scene(@worksite).id,
                   patch: { vertices: [ [ 0.1, 0.1 ], [ 0.4, 0.1 ], [ 0.4, 0.4 ] ].to_json } }
    assert_equal I18n.t("conceptio.editor.roles.coordination_read_only"), flash[:alert],
      "le message nomme la coordination, pas une bascule de rôle qu'elle ne peut pas faire"

    patch concept_path(scene(@worksite)),
          params: { concept: { calibrate: { ax: "0", ay: "0", bx: "1", by: "0", distance_m: "10" } } }
    assert_equal 40.0, scene(@worksite).recordable.reload.width_m.to_f, "l'échelle n'a pas bougé"
  end

  test "ISC-950 : la coordinatrice est Lectrice d'office et ne peut pas basculer en Éditrice" do
    sign_in(@coordinator)

    patch conception_role_path, params: { design_id: @worksite.id, role: "editor" }
    assert_equal I18n.t("conceptio.editor.roles.coordination_read_only"), flash[:alert]

    # La bascule refusée, le canvas reste fermé — c'est TOUT le lot qui tiendrait
    # sur ce seul verrou si on l'oubliait.
    assert_no_difference -> { Patch.count } do
      post conception_patches_path,
           params: { concept_id: scene(@worksite).id,
                     patch: { vertices: [ [ 0.1, 0.1 ], [ 0.4, 0.1 ], [ 0.4, 0.4 ] ].to_json } }
    end
  end

  test "ISC-950 : un designer membre du projet garde tous ses gestes — rien ne lui a été retiré" do
    # Le cas ordinaire de l'équipe : membre du chantier ET porteur du grant. Sans
    # cette probe, on aurait pu fermer l'écriture à tout le monde et croire la
    # porte tenue.
    member = users(:two)
    Membership.find_or_create_by!(user: member, hub: @hub).update_column(:role, "member")
    InterfaceGrant.find_or_create_by!(user: member, hub: @hub, interface: "conceptio")
    @worksite.project_memberships.find_or_create_by!(user: member)
    sign_in(member)

    assert_difference -> { Patch.count }, 1 do
      post conception_patches_path,
           params: { concept_id: scene(@worksite).id,
                     patch: { vertices: [ [ 0.1, 0.1 ], [ 0.4, 0.1 ], [ 0.4, 0.4 ] ].to_json } }
    end
    patch project_design_path(@worksite), params: { project: { design_area_m2: "420" } }
    assert_equal 420, @worksite.reload.design_area_m2.to_i
  end

  # La seule écriture qu'un coordinateur déclenche, MESURÉE plutôt que supposée :
  # `plan` n'est pas un outil par défaut, donc ouvrir la Conception d'un chantier
  # neuf en pose la racine. On accepte (refuser rendrait 404 exactement les
  # chantiers dont on parle en réunion : les nouveaux), et on borne — ce qui naît
  # est le contenant vide, jamais du contenu de conception.
  test "ISC-950 écart assumé : ouvrir un chantier sans scène en pose la racine, et rien d'autre" do
    new = create_design("Chantier tout neuf", phase: "reception")
    assert_nil new.tools.find_by(kind: "plan"), "la probe ne vaut que si le chantier n'a pas de scène"
    sign_in(@coordinator)

    assert_difference -> { Concept.count }, 1 do
      get project_conception_path(new)
    end
    assert_response :redirect
    scene = new.reload.tools.find_by(kind: "plan").root_recording
    assert_equal @coordinator, scene.creator, "l'attribution est vraie : c'est elle qui a ouvert"
    assert_empty scene.children.active, "la racine naît vide — aucun contenu de conception"

    # Et la seconde ouverture n'écrit rien : le geste est idempotent.
    assert_no_difference -> { Concept.count } do
      get project_conception_path(new)
    end
  end

  # ── ISC-952 — rien d'autre ne s'ouvre ──────────────────────────────────────

  test "ISC-952 : la spine rend EXACTEMENT la même chose avec et sans le grant" do
    with = raised_spine(@coordinator)
    @grant.destroy!
    without = raised_spine(@coordinator)

    assert_equal without, with, <<~MSG
      le grant de coordination a débordé hors de la lentille : Projecto, la recherche,
      La totale, le calendrier et l'API doivent rendre les MÊMES ids qu'avant (ISC-952).
      Diff : #{(with.to_a - without.to_a).inspect}
    MSG
    assert_not_includes with[:projecto], @worksite.id,
      "la contre-épreuve ne vaut que si le chantier coordonné n'est PAS dans Projecto"
  end

  # #1170 (2026-09-11) — CE BANC SE DÉDOUBLE. Ce qu'ISC-952 protégeait est la
  # LISTE : un grant de lentille n'élargit jamais `GET /projects` ni l'index de la
  # spine, et ça reste vrai mot pour mot. Le DÉTAIL, lui, répond 200 depuis la
  # décision du 2026-09-09 — non pas parce que le grant l'ouvre, mais parce que
  # tout membre du hub lit tout projet de son hub (« pas de projet secret »).
  test "ISC-952 : l'API ne connaît pas la coordination — la LISTE ne bouge pas" do
    token = ApiToken.create!(user: @coordinator, hub: @hub, name: "coord", scopes: %w[projecto])
    auth = { "Authorization" => "Bearer #{token.raw_token}" }

    get "/api/v1/projects", headers: auth
    assert_response :success
    ids = JSON.parse(response.body)["projects"].map { |p| p["id"] }
    assert_not_includes ids, @worksite.id, "un grant de lentille n'élargit jamais l'API de la spine"

    # #1170 — le détail se lit, et l'API le dit : `writable: false`.
    get "/api/v1/projects/#{@worksite.id}", headers: auth
    assert_response :success
    assert_equal false, JSON.parse(response.body).dig("project", "writable")

    get "/api/v1/recordings/#{scene(@worksite).id}", headers: auth
    assert_response :success
  end

  test "ISC-952 : Recording.visible_to et Project.accessible_to ne changent pas de sens" do
    assert_not_includes Project.accessible_to(@coordinator, @hub).pluck(:id), @worksite.id
    assert_not_includes Recording.visible_to(@coordinator, @hub).pluck(:id), scene(@worksite).id

    # …et le scope de coordination, lui, les voit — c'est bien deux règles, à côté.
    assert_includes Project.design_coordination_for(@coordinator, @hub).pluck(:id), @worksite.id
    assert_includes Recording.readable_with_design_coordination(@coordinator, @hub).pluck(:id),
                    scene(@worksite).id
  end

  # ── Le cliquet : aucun écran d'écriture sans garde ─────────────────────────
  #
  # La liste des contrôleurs se LIT dans le dossier, pas dans un tableau recopié
  # qui vieillirait en silence. Un 26e écran d'écriture né sans garde rougit ici
  # plutôt que de s'ouvrir en production au premier porteur du grant.
  GUARDS = /ensure_editor!|ensure_project_member!|ensure_coordination_editor!|require_admin/
  WRITE_ACTIONS = /^\s*def (create|update|destroy|destroy_all|new_version|restore|toggle)\b/

  # ── #1192 (ISC-1215) — L'EXCEPTION, NOMMÉE, MOTIVÉE ET BORNÉE À UNE ────────
  #
  # `Conceptio::LayerPreferencesController#update` n'écrit RIEN du design : il
  # range, sur `Current.user`, ce que CETTE personne veut avoir sous les yeux
  # (œil d'un calque, cadenas, opacité). Le rôle Lecteur borne l'écriture de
  # CONCEPTION — tracer, composer, caler ; masquer un calque pour soi n'en est
  # pas une, et Michael a explicitement demandé (2026-09-10) qu'un lecteur ait
  # ses préférences comme un éditeur. Une garde posée ici par réflexe lui
  # laisserait un éditeur dont les yeux sautent à chaque rechargement — c'était
  # le piège de l'issue, écrit noir sur blanc dans son critère ISC-1215.
  #
  # CE QUI REND L'EXCEPTION SÛRE, et pourquoi elle ne s'étend à rien d'autre :
  # la porte `design_recording!` reste entière (404 pour un autre hub, 404 pour
  # un non-membre sans grant — la question 1 de `ConceptionEditorRole` ne
  # s'attendrit pas), et il n'existe AUCUN paramètre pour désigner un autre
  # utilisateur : A ne peut pas changer la vue de B, même en forgeant la
  # requête. Les deux sont prouvés dans `conceptio_layer_preferences_test.rb`.
  #
  # La liste est une liste de FICHIERS, pas un motif : y ajouter un contrôleur
  # demande de l'écrire ici, avec sa raison. C'est exactement ce qu'un cliquet
  # doit coûter.
  WITHOUT_ROLE_GUARD = %w[layer_preferences_controller.rb].freeze

  test "cliquet : tout contrôleur d'écriture du design porte une garde" do
    writers = design_controller_files.select do |path|
      without_comments(path).match?(WRITE_ACTIONS)
    end
    offenders = writers
                  .reject { |path| WITHOUT_ROLE_GUARD.include?(Pathname(path).basename.to_s) }
                  .reject { |path| without_comments(path).match?(GUARDS) }

    assert_empty offenders.map { |c| Pathname(c).basename.to_s }, <<~MSG
      ces contrôleurs du design écrivent SANS garde de rôle : depuis #1059 un porteur
      du grant `conceptio` atteint tous les chantiers du hub, et une action non gardée
      lui donne l'écriture sur un projet dont il n'est pas membre (ISC-950).
    MSG
    # Le plancher MONTE avec la surface : 26 → 28 depuis #1061 (veille et
    # classement sans suite). C'est un plancher de COUVERTURE, pas un plafond
    # d'infractions — le laisser à 26 laisserait deux contrôleurs d'écriture
    # sortir du cliquet sans que rien ne rougisse.
    assert_operator writers.size, :>=, 28,
      "le cliquet doit couvrir tous les écrans d'écriture du design — une liste qui rétrécit est suspecte"
  end

  private

  def without_comments(path)
    File.read(path).lines.reject { |l| l.strip.start_with?("#") }.join
  end

  def sign_in(user, hub: @hub)
    sign_in_as user
    post switch_hub_path(hub)
  end

  # Le corps rendu d'un écran, vu par quelqu'un — débarrassé de ce qui change
  # d'une personne à l'autre par nature (jeton CSRF, avatar, nom dans la barre).
  def screen(user, path)
    sign_in(user)
    get path
    assert_response :success, "#{path} doit s'ouvrir à #{user.email_address}"
    css_select("[data-testid=designs-table], [data-testid=requests-list], main").first&.text.to_s.gsub(/\s+/, " ").strip
  end

  def create_design(name, phase:)
    Project.create!(hub: @hub, name: name, kind: "design", creator: @admin,
                    access: "invite_only", design_phase: phase)
  end

  def scene(design)
    design.tools.find_by(kind: "plan")&.root_recording ||
      design.install_tool!(kind: "plan", creator: @admin).root_recording
  end

  # Un chantier avec de VRAIS chiffres : trois espèces dont deux rattachées au
  # catalogue, douze plants composés, trente prévus, quatre heures et demie
  # pointées. Sans eux, « la liste s'affiche » ne prouverait rien : c'est
  # justement le passage des chiffres par `visible_recordings` qui rendait
  # trente lignes à zéro.
  def fill_in_data!(design)
    concept = scene(design)
    concept.recordable.update!(width_m: 40, height_m: 25)

    species = Plant::Species.create!(latin_name: "Ribes nigrum #{design.id}", plant_type: "shrub")
    items = [
      PaletteItem.new(name: "Cassissier", strata: "shrub", species_id: species.id, quantity: 10),
      PaletteItem.new(name: "Pommier", strata: "canopy", species_id: species.id, quantity: 12),
      PaletteItem.new(name: "Consoude", strata: "herbaceous", quantity: 8) # non rattachée : 2/3
    ].map { |item| Recording.compose!(bucket: design, creator: @admin, recordable: item, title: item.name) }

    patch = Recording.compose!(bucket: design, creator: @admin, parent: concept,
                               recordable: Patch.new(name: "Verger", vertices: [ [ 0.1, 0.1 ], [ 0.6, 0.1 ], [ 0.6, 0.6 ], [ 0.1, 0.6 ] ]),
                               title: "Verger")
    Recording.compose!(bucket: design, creator: @admin, parent: patch,
                       recordable: PatchItem.new(palette_item: items.first.recordable, quantity: 12),
                       title: nil)

    Recording.compose!(bucket: design, creator: @admin,
                       recordable: Timesheet.new(user: @admin, worked_on: Date.new(2026, 8, 1), hours: 4.5),
                       title: "Relevé")
    Recording.compose!(bucket: design, creator: @admin,
                       recordable: Quote.new(vat_rate: "21"), title: "Devis Beauvechain")
  end

  # Une lecture par écran servi sous `/conceptio/designs/:design_id/…` (plus les
  # deux frames montées à plat), pour que chaque surface réponde pour elle-même.
  def reads_by_design
    quote = @worksite.recordings.active.where(recordable_type: "Quote").order(:id).last
    {
      "éditeur" => -> { get project_conception_editor_path(@worksite) },
      "plan PDF" => -> { get project_plan_pdf_path(@worksite) },
      "analyse" => -> { get project_analysis_path(@worksite) },
      "analyse — onglet entrevue" => -> { get project_analysis_path(@worksite, tab: "interview") },
      "tracked" => -> { get project_follow_up_path(@worksite) },
      "photos de chantier" => -> { get project_worksite_photos_path(@worksite) },
      "devis (liste)" => -> { get project_quotes_path(@worksite) },
      "devis (fiche)" => -> { get project_quote_path(@worksite, quote) },
      "nouveau devis" => -> { get new_project_quote_path(@worksite) },
      "export palette" => -> { get project_palette_export_path(@worksite, format: :csv) },
      "export plantation" => -> { get project_planting_export_path(@worksite, format: :csv) },
      "page de l'outil Conception" => -> { get concept_path(scene(@worksite)) },
      "timeline des versions" => -> { get conception_versions_path(design_id: @worksite.id) },
      "commentaires du plan" => -> { get conception_annotations_path(design_id: @worksite.id) },
      "pépinière" => -> { get conception_nursery_path(design_id: @worksite.id, q: "cassis") }
    }
  end

  # Une écriture par contrôleur : c'est la granularité qui compte, une assertion
  # globale ne dirait pas LEQUEL est ouvert.
  def forbidden_writes
    concept = scene(@worksite)
    patch_rec = @worksite.recordings.active.where(recordable_type: "Patch").first
    item_rec = @worksite.recordings.active.where(recordable_type: "PaletteItem").first
    quote = @worksite.recordings.active.where(recordable_type: "Quote").order(:id).last
    {
      "Conceptio::PatchesController" => -> {
        post conception_patches_path, params: { concept_id: concept.id, patch: { vertices: [ [ 0, 0 ], [ 1, 0 ], [ 1, 1 ] ].to_json } }
      },
      "Conceptio::CanvasFeaturesController" => -> {
        post conception_canvas_features_path, params: { concept_id: concept.id, canvas_feature: { kind: "structure", x: "1", y: "1" } }
      },
      "Conceptio::SketchLayersController" => -> {
        post conception_sketch_layers_path, params: { concept_id: concept.id }
      },
      "Conceptio::PlantMarkersController" => -> {
        post conception_plant_markers_path, params: { concept_id: concept.id, x: "1", y: "1" }
      },
      "Conceptio::PatchItemsController" => -> {
        post conception_patch_items_path, params: { patch_recording_id: patch_rec.id, palette_item_id: item_rec.recordable_id }
      },
      "Conceptio::PaletteItemsController" => -> {
        patch conception_palette_item_path(item_rec), params: { palette_item: { name: "Piraté" } }
      },
      "Conceptio::DataLayersController" => -> {
        patch conception_data_layers_path, params: { concept_id: concept.id, lat: "50.3", lng: "4.8" }
      },
      "Conceptio::VersionsController" => -> {
        post conception_versions_path, params: { design_id: @worksite.id, name: "Version pirate" }
      },
      "Conceptio::AnnotationsController" => -> {
        post conception_annotations_path, params: { concept_id: concept.id, annotation: { body: "Pirate", x: "0.5", y: "0.5" } }
      },
      "Conceptio::RolesController" => -> {
        patch conception_role_path, params: { design_id: @worksite.id, role: "editor" }
      },
      "Projects::SiteAnalysesController" => -> {
        patch project_site_analysis_path(@worksite), params: { section: "climate", field: "rain", value: "pirate" }
      },
      "Projects::InterviewsController" => -> {
        patch project_interview_path(@worksite), params: { notes: "pirate" }
      },
      "Projects::MethodologyItemsController" => -> {
        post project_methodology_items_path(@worksite), params: { node_key: DesignMethodology.flat_node_keys.first }
      },
      "Projects::ObservationNotesController" => -> {
        post project_observation_notes_path(@worksite), params: { body: "pirate" }
      },
      "Projects::SoilSamplesController" => -> {
        post project_soil_samples_path(@worksite), params: { location_label: "pirate", depth_cm: "30" }
      },
      "Projects::FollowUpsController" => -> {
        patch project_follow_up_path(@worksite), params: { design_planted_on: "2026-03-01" }
      },
      "Projects::FollowUpEntriesController" => -> {
        post project_follow_up_entries_path(@worksite), params: { entry: "intervention", kind: "mulching", notes: "pirate" }
      },
      "Projects::WorksitePhotosController" => -> {
        patch project_worksite_photos_path(@worksite), params: {}
      },
      "Projects::QuotesController" => -> {
        post project_quotes_path(@worksite), params: { title: "Devis pirate", vat_rate: "21" }
      },
      "Projects::QuoteLinesController" => -> {
        post project_quote_lines_path(@worksite, quote), params: { description: "pirate", quantity: "1", unit_price: "10" }
      },
      "Conceptio::NurseryController" => -> {
        post conception_nursery_path, params: { design_id: @worksite.id, species_id: Plant::Species.first&.id }
      },
      "ConceptsController" => -> {
        patch concept_path(concept), params: { concept: { scene_width_m: "999" } }
      },
      "Projects::HoldersController" => -> {
        post project_holders_path(@worksite), params: { contact_id: hub_contact.id }
      },
      "Projects::DesignsController (champ hors coordination)" => -> {
        patch project_design_path(@worksite), params: { project: { design_area_m2: "9999" } }
      }
    }
  end

  def hub_contact
    @hub_contact ||= Contact.create!(hub: @hub, first_name: "Cliente", last_name: "Test", kind: "person")
  end

  # Le relevé de la spine, hors lentille : ce qui ne doit PAS bouger.
  def raised_spine(user)
    sign_in(user)
    token = ApiToken.create!(user: user, hub: @hub, name: "spine-#{SecureRandom.hex(4)}", scopes: %w[projecto])
    auth = { "Authorization" => "Bearer #{token.raw_token}" }

    get projects_path(ancienne: 1)
    projecto = css_select("[data-testid=project-card], [data-testid=project-row]").map { |n| n["data-project-id"] }.compact
    get search_path(ancienne: 1, q: "Beauvechain")
    search = response.body.scan(/Beauvechain/).size
    get everything_path(ancienne: 1)
    totale = response.body.scan(/Beauvechain/).size
    get calendar_path(ancienne: 1)
    calendar = [ response.status, response.body.scan(/Beauvechain/).size ]
    get reports_path(ancienne: 1)
    reports = [ response.status, response.body.scan(/Beauvechain/).size ]
    get panneau_notifications_path
    notifications = [ response.status, response.body.scan(/Beauvechain/).size ]
    get "/api/v1/projects", headers: auth
    api = JSON.parse(response.body)["projects"].map { |p| p["id"] }.sort
    get "/api/v1/recordings", headers: auth, params: { project_id: @worksite.id }
    api_recordings = response.status

    {
      projecto: Project.accessible_to(user, @hub).pluck(:id).sort,
      projecto_rendu: projecto.sort,
      search_query: search,
      totale: totale,
      calendar: calendar,
      rapports: reports,
      notifications: notifications,
      api: api,
      api_recordings: api_recordings,
      recordings: Recording.visible_to(user, @hub).count
    }
  end

  # Les contrôleurs du design : la lentille entière, plus les gestes de projet
  # qui touchent un design.
  def design_controller_files
    Dir.glob(Rails.root.join("app/controllers/conceptio/**/*.rb")).sort +
      # Epic #1014, Phase 4 (ISC-848), le 2026-09-12 : les douze contrôleurs du
      # CANVAS ont quitté la lentille pour `app/controllers/conception/`. Ils
      # écrivent tous sur un projet design — sans ce glob, le cliquet perdrait
      # douze contrôleurs d'un coup et cesserait de dire quoi que ce soit.
      Dir.glob(Rails.root.join("app/controllers/conception/**/*.rb")).sort +
      # #1061 — les deux gestes de CYCLE DE VIE rejoignent la liste : mettre en
      # veille / réveiller, classer sans suite / reprendre. Ils écrivent sur un
      # projet design, donc le cliquet doit les couvrir comme les autres.
      # Epic #1014, Phase 2 (ISC-846) — les cinq registres de l'amont ont quitté
      # la lentille pour le projet le 2026-09-08. Ils restent des écrans
      # d'écriture DU DESIGN : sans eux dans cette liste, le cliquet perdrait
      # cinq contrôleurs d'un coup et cesserait de dire quoi que ce soit.
      # Phase 3 (ISC-847), le 2026-09-11 : l'aval a fait le même chemin — devis,
      # lignes, photos de chantier, suivi, écritures du suivi et exports. Même
      # raison de les nommer ici : ce sont toujours les écrans d'écriture d'un
      # projet design, et le cliquet doit continuer de les voir.
      %w[projects/designs_controller.rb projects/phase_transitions_controller.rb
         projects/holders_controller.rb projects/design_holds_controller.rb
         projects/design_outcomes_controller.rb concepts_controller.rb
         projects/site_analyses_controller.rb projects/interviews_controller.rb
         projects/methodology_items_controller.rb projects/observation_notes_controller.rb
         projects/soil_samples_controller.rb
         projects/quotes_controller.rb projects/quote_lines_controller.rb
         projects/worksite_photos_controller.rb projects/follow_ups_controller.rb
         projects/follow_up_entries_controller.rb projects/palette_exports_controller.rb
         projects/conception_editors_controller.rb]
        .map { |f| Rails.root.join("app/controllers", f).to_s }
  end
end
