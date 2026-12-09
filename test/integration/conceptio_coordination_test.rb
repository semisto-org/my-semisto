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
    @autre_hub = hubs(:catalunya)
    @admin = users(:one) # admin du hub : il monte le décor et sert de source de comparaison

    Membership.find_or_create_by!(user: @admin, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @admin, hub: @hub, interface: "conceptio")

    # La coordinatrice : porteuse du grant, membre d'AUCUN projet design.
    @coordinatrice = User.create!(email_address: "coordination@exemple.be", password: "password",
                                  first_name: "Colette", last_name: "Coordination")
    Membership.create!(user: @coordinatrice, hub: @hub, role: "member")
    @grant = InterfaceGrant.create!(user: @coordinatrice, hub: @hub, interface: "conceptio")

    @chantier = creer_design("Beauvechain", phase: "detailed_design")
    @demande = creer_design("Genappe", phase: "offer")
    garnir!(@chantier)
    Recording.compose!(bucket: @demande, creator: @admin,
                       recordable: Quote.new(vat_rate: "21"), title: "Devis Genappe")
             .recordable.send!(on: Date.new(2026, 8, 10))

    # Les trois exclusions d'ISC-949, montées ici pour que chaque borne ait un
    # sujet réel plutôt qu'un id inventé.
    @corbeille = creer_design("Chantier jeté", phase: "detailed_design")
    @corbeille.update!(status: "trashed")
    @non_design = Project.create!(hub: @hub, name: "Cercle confidentiel", kind: "circle",
                                  creator: @admin, access: "invite_only")
    @ailleurs = Project.create!(hub: @autre_hub, name: "Chantier catalan", kind: "design",
                                creator: @admin, access: "invite_only")
  end

  # ── ISC-948 — les deux listes, chiffres compris ────────────────────────────

  test "ISC-948 : l'écran Projets rend à la coordinatrice EXACTEMENT ce qu'il rend à l'admin" do
    reference = ecran(@admin, conceptio_designs_path)
    vue = ecran(@coordinatrice, conceptio_designs_path)

    assert_includes vue, "Beauvechain", "le chantier dont elle n'est pas membre doit être listé"
    assert_equal reference, vue,
      "la coordinatrice doit voir la MÊME ligne que l'admin — libellés, compteurs et chiffres"
  end

  test "ISC-948 : les chiffres de la ligne ne retombent pas à zéro" do
    connecter(@coordinatrice)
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
    reference = ecran(@admin, conceptio_requests_path)
    vue = ecran(@coordinatrice, conceptio_requests_path)

    assert_includes vue, "Genappe"
    assert_equal reference, vue
    connecter(@coordinatrice)
    get conceptio_requests_path
    # Le dernier devis passe par les recordings : sans le second geste d'ISC-948,
    # la pastille dirait « Aucun devis » sur une demande qui en porte un.
    assert_select "[data-testid=request-quote]", text: /Devis envoyé le/
  end

  test "ISC-948 : les compteurs des deux onglets comptent tous les chantiers du hub" do
    connecter(@coordinatrice)
    get conceptio_requests_path
    assert_select "[data-testid=conceptio-tab-requests] span", text: "1"
    assert_select "[data-testid=conceptio-tab-projects] span", text: "1"
  end

  # ── ISC-949 — un chantier s'ouvre en lecture, et pas un de plus ────────────

  test "ISC-949 : chaque écran par design s'ouvre en lecture à la coordinatrice" do
    connecter(@coordinatrice)

    lectures_par_design.each do |nom, requete|
      requete.call
      assert_response :success, "#{nom} : un porteur du grant coordonne ce chantier, il doit l'ouvrir"
    end
  end

  test "ISC-949 : la page de l'outil « Conception » s'ouvre, et par sa porte stable" do
    connecter(@coordinatrice)

    get project_conception_path(@chantier)
    assert_redirected_to concept_path(scene(@chantier))
    follow_redirect!
    assert_response :success
    assert_select "body", /Beauvechain/
  end

  test "ISC-949 borne : un projet à la corbeille reste invisible, même à un admin" do
    [ @coordinatrice, @admin ].each do |personne|
      connecter(personne)
      get project_conception_editor_path(@corbeille)
      assert_response :not_found, "#807 — un projet jeté n'est accessible à PERSONNE"
      get conceptio_designs_path
      assert_no_match "Chantier jeté", response.body
    end
  end

  test "ISC-949 borne : un projet non-design invite_only reste 404" do
    connecter(@coordinatrice)
    get project_conception_editor_path(@non_design)
    assert_response :not_found, "la coordination ne borde que le design"
    get project_conception_path(@non_design)
    assert_response :not_found
  end

  test "ISC-949 borne : le grant d'un hub n'ouvre rien dans un autre" do
    connecter(@coordinatrice)
    get project_conception_editor_path(@ailleurs)
    assert_response :not_found, "aucune fuite inter-hubs — le grant est porté PAR hub"

    # Et l'inverse : porteuse du grant dans l'autre hub, elle n'y voit toujours
    # rien du hub d'ici. Le scope est ancré sur le hub COURANT.
    Membership.create!(user: @coordinatrice, hub: @autre_hub, role: "member")
    InterfaceGrant.create!(user: @coordinatrice, hub: @autre_hub, interface: "conceptio")
    connecter(@coordinatrice, hub: @autre_hub)
    get conceptio_designs_path
    assert_response :success
    assert_no_match "Beauvechain", response.body
    get project_conception_editor_path(@chantier)
    assert_response :not_found
  end

  test "ISC-949 : sans grant, rien ne change — un non-membre reste devant un 404" do
    sans_grant = User.create!(email_address: "sans.grant@exemple.be", password: "password",
                              first_name: "Sacha", last_name: "Sansgrant")
    Membership.create!(user: sans_grant, hub: @hub, role: "member")
    connecter(sans_grant)

    get project_conception_path(@chantier)
    assert_response :not_found
    get conceptio_designs_path
    assert_redirected_to root_path, "sans grant, la lentille reste fermée (ISC-934)"
  end

  # ── ISC-950 — les deux gestes de coordination, et rien d'autre ─────────────

  test "ISC-950 : la coordinatrice note la prochaine étape depuis la liste" do
    connecter(@coordinatrice)

    patch project_design_path(@chantier, return_to: "designs"),
          params: { project: { design_next_step: "Julie rappelle pour caler la visite" } }
    assert_redirected_to conceptio_designs_path
    assert_equal "Julie rappelle pour caler la visite", @chantier.reload.design_next_step
  end

  test "ISC-950 : la coordinatrice fait passer une phase" do
    connecter(@coordinatrice)

    assert_difference -> { PhaseTransition.count }, 1 do
      post project_phase_transitions_path(@chantier, return_to: "designs"),
           params: { phase_transition: { to_phase: "implementation" } }
    end
    assert_equal "implementation", @chantier.reload.design_phase
  end

  test "ISC-950 : les deux gestes ne sont PAS un passe-droit sur les autres champs du design" do
    connecter(@coordinatrice)

    patch project_design_path(@chantier), params: { project: { design_area_m2: "9999" } }
    assert_equal I18n.t("conceptio.editor.roles.coordination_read_only"), flash[:alert]
    assert_nil @chantier.reload.design_area_m2, "la surface du terrain n'est pas une décision de réunion"

    # Et le refus ne se contourne pas en glissant le champ interdit à côté du permis.
    patch project_design_path(@chantier),
          params: { project: { design_next_step: "…", design_received_on: "2020-01-01" } }
    assert_nil @chantier.reload.design_received_on
  end

  test "ISC-950 : CHAQUE écriture interdite est refusée, une assertion par contrôleur" do
    contact_du_hub # monté AVANT le relevé : sa création est une écriture du CRM, pas du design
    connecter(@coordinatrice)

    ecritures_interdites.each do |nom, requete|
      avant = Recording.count
      requete.call
      assert_not response.successful?, "#{nom} : une écriture de non-membre ne réussit pas"
      assert_equal avant, Recording.count, "#{nom} : aucun recording n'a été composé"
      # LA FORME DU REFUS EST LA RÈGLE, pas un détail : le chantier EXISTE pour
      # cette personne (elle le voit dans Design Labs), donc le refus dit « tu ne
      # l'écris pas » et jamais « ça n'existe pas ». Un contrôleur qui repartirait
      # en 404 rendrait la réponse dépendante de la route qu'on interroge —
      # exactement ce que la réconciliation du 2026-09-04 a supprimé.
      assert_not_equal 404, response.status,
        "#{nom} : refus du rôle Lecteur attendu, pas un 404 — voir la règle en tête " \
        "de `ConceptionEditorRole` (404 = existence, refus = droit d'écrire)"
    end
  end

  test "ISC-950 : les mutations refusées laissent l'objet intact et le disent" do
    connecter(@coordinatrice)

    post conception_patches_path,
         params: { concept_id: scene(@chantier).id,
                   patch: { vertices: [ [ 0.1, 0.1 ], [ 0.4, 0.1 ], [ 0.4, 0.4 ] ].to_json } }
    assert_equal I18n.t("conceptio.editor.roles.coordination_read_only"), flash[:alert],
      "le message nomme la coordination, pas une bascule de rôle qu'elle ne peut pas faire"

    patch concept_path(scene(@chantier)),
          params: { concept: { calibrate: { ax: "0", ay: "0", bx: "1", by: "0", distance_m: "10" } } }
    assert_equal 40.0, scene(@chantier).recordable.reload.width_m.to_f, "l'échelle n'a pas bougé"
  end

  test "ISC-950 : la coordinatrice est Lectrice d'office et ne peut pas basculer en Éditrice" do
    connecter(@coordinatrice)

    patch conception_role_path, params: { design_id: @chantier.id, role: "editor" }
    assert_equal I18n.t("conceptio.editor.roles.coordination_read_only"), flash[:alert]

    # La bascule refusée, le canvas reste fermé — c'est TOUT le lot qui tiendrait
    # sur ce seul verrou si on l'oubliait.
    assert_no_difference -> { Patch.count } do
      post conception_patches_path,
           params: { concept_id: scene(@chantier).id,
                     patch: { vertices: [ [ 0.1, 0.1 ], [ 0.4, 0.1 ], [ 0.4, 0.4 ] ].to_json } }
    end
  end

  test "ISC-950 : un designer membre du projet garde tous ses gestes — rien ne lui a été retiré" do
    # Le cas ordinaire de l'équipe : membre du chantier ET porteur du grant. Sans
    # cette probe, on aurait pu fermer l'écriture à tout le monde et croire la
    # porte tenue.
    membre = users(:two)
    Membership.find_or_create_by!(user: membre, hub: @hub).update_column(:role, "member")
    InterfaceGrant.find_or_create_by!(user: membre, hub: @hub, interface: "conceptio")
    @chantier.project_memberships.find_or_create_by!(user: membre)
    connecter(membre)

    assert_difference -> { Patch.count }, 1 do
      post conception_patches_path,
           params: { concept_id: scene(@chantier).id,
                     patch: { vertices: [ [ 0.1, 0.1 ], [ 0.4, 0.1 ], [ 0.4, 0.4 ] ].to_json } }
    end
    patch project_design_path(@chantier), params: { project: { design_area_m2: "420" } }
    assert_equal 420, @chantier.reload.design_area_m2.to_i
  end

  # La seule écriture qu'un coordinateur déclenche, MESURÉE plutôt que supposée :
  # `plan` n'est pas un outil par défaut, donc ouvrir la Conception d'un chantier
  # neuf en pose la racine. On accepte (refuser rendrait 404 exactement les
  # chantiers dont on parle en réunion : les nouveaux), et on borne — ce qui naît
  # est le contenant vide, jamais du contenu de conception.
  test "ISC-950 écart assumé : ouvrir un chantier sans scène en pose la racine, et rien d'autre" do
    neuf = creer_design("Chantier tout neuf", phase: "reception")
    assert_nil neuf.tools.find_by(kind: "plan"), "la probe ne vaut que si le chantier n'a pas de scène"
    connecter(@coordinatrice)

    assert_difference -> { Concept.count }, 1 do
      get project_conception_path(neuf)
    end
    assert_response :redirect
    scene = neuf.reload.tools.find_by(kind: "plan").root_recording
    assert_equal @coordinatrice, scene.creator, "l'attribution est vraie : c'est elle qui a ouvert"
    assert_empty scene.children.active, "la racine naît vide — aucun contenu de conception"

    # Et la seconde ouverture n'écrit rien : le geste est idempotent.
    assert_no_difference -> { Concept.count } do
      get project_conception_path(neuf)
    end
  end

  # ── ISC-951 — l'écran qui attribue le grant dit ce qu'il donne ─────────────

  test "ISC-951 : Adminland → Personnes porte la phrase qui dit la vérité du droit" do
    connecter(@admin)
    get hub_settings_people_path
    assert_response :success

    note = css_select("[data-testid=grant-conceptio-note]").first
    assert note, "l'écran d'attribution doit porter la portée du grant"
    assert_match I18n.t("interface.conceptio"), note.text
    assert_match(/coordination/i, note.text)
    assert_match(/tous les chantiers design/i, note.text)
    assert_match(/étudiant/i, note.text, "et dire qu'un étudiant du cursus n'en a plus besoin")
  end

  # ── ISC-952 — rien d'autre ne s'ouvre ──────────────────────────────────────

  test "ISC-952 : la spine rend EXACTEMENT la même chose avec et sans le grant" do
    avec = releve_spine(@coordinatrice)
    @grant.destroy!
    sans = releve_spine(@coordinatrice)

    assert_equal sans, avec, <<~MSG
      le grant de coordination a débordé hors de la lentille : Projecto, la recherche,
      La totale, le calendrier et l'API doivent rendre les MÊMES ids qu'avant (ISC-952).
      Diff : #{(avec.to_a - sans.to_a).inspect}
    MSG
    assert_not_includes avec[:projecto], @chantier.id,
      "la contre-épreuve ne vaut que si le chantier coordonné n'est PAS dans Projecto"
  end

  # #1170 (2026-09-11) — CE BANC SE DÉDOUBLE. Ce qu'ISC-952 protégeait est la
  # LISTE : un grant de lentille n'élargit jamais `GET /projects` ni l'index de la
  # spine, et ça reste vrai mot pour mot. Le DÉTAIL, lui, répond 200 depuis la
  # décision du 2026-09-09 — non pas parce que le grant l'ouvre, mais parce que
  # tout membre du hub lit tout projet de son hub (« pas de projet secret »).
  test "ISC-952 : l'API ne connaît pas la coordination — la LISTE ne bouge pas" do
    jeton = ApiToken.create!(user: @coordinatrice, hub: @hub, name: "coord", scopes: %w[projecto])
    auth = { "Authorization" => "Bearer #{jeton.raw_token}" }

    get "/api/v1/projects", headers: auth
    assert_response :success
    ids = JSON.parse(response.body)["projects"].map { |p| p["id"] }
    assert_not_includes ids, @chantier.id, "un grant de lentille n'élargit jamais l'API de la spine"

    # #1170 — le détail se lit, et l'API le dit : `writable: false`.
    get "/api/v1/projects/#{@chantier.id}", headers: auth
    assert_response :success
    assert_equal false, JSON.parse(response.body).dig("project", "writable")

    get "/api/v1/recordings/#{scene(@chantier).id}", headers: auth
    assert_response :success
  end

  test "ISC-952 : Recording.visible_to et Project.accessible_to ne changent pas de sens" do
    assert_not_includes Project.accessible_to(@coordinatrice, @hub).pluck(:id), @chantier.id
    assert_not_includes Recording.visible_to(@coordinatrice, @hub).pluck(:id), scene(@chantier).id

    # …et le scope de coordination, lui, les voit — c'est bien deux règles, à côté.
    assert_includes Project.design_coordination_for(@coordinatrice, @hub).pluck(:id), @chantier.id
    assert_includes Recording.readable_with_design_coordination(@coordinatrice, @hub).pluck(:id),
                    scene(@chantier).id
  end

  # ── Le cliquet : aucun écran d'écriture sans garde ─────────────────────────
  #
  # La liste des contrôleurs se LIT dans le dossier, pas dans un tableau recopié
  # qui vieillirait en silence. Un 26e écran d'écriture né sans garde rougit ici
  # plutôt que de s'ouvrir en production au premier porteur du grant.
  GARDES = /ensure_editor!|ensure_project_member!|ensure_coordination_editor!|require_admin/
  ACTIONS_ECRITURE = /^\s*def (create|update|destroy|destroy_all|new_version|restore|toggle)\b/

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
  SANS_GARDE_DE_ROLE = %w[layer_preferences_controller.rb].freeze

  test "cliquet : tout contrôleur d'écriture du design porte une garde" do
    ecrivains = fichiers_controleurs_design.select do |chemin|
      sans_commentaires(chemin).match?(ACTIONS_ECRITURE)
    end
    coupables = ecrivains
                  .reject { |chemin| SANS_GARDE_DE_ROLE.include?(Pathname(chemin).basename.to_s) }
                  .reject { |chemin| sans_commentaires(chemin).match?(GARDES) }

    assert_empty coupables.map { |c| Pathname(c).basename.to_s }, <<~MSG
      ces contrôleurs du design écrivent SANS garde de rôle : depuis #1059 un porteur
      du grant `conceptio` atteint tous les chantiers du hub, et une action non gardée
      lui donne l'écriture sur un projet dont il n'est pas membre (ISC-950).
    MSG
    # Le plancher MONTE avec la surface : 26 → 28 depuis #1061 (veille et
    # classement sans suite). C'est un plancher de COUVERTURE, pas un plafond
    # d'infractions — le laisser à 26 laisserait deux contrôleurs d'écriture
    # sortir du cliquet sans que rien ne rougisse.
    assert_operator ecrivains.size, :>=, 28,
      "le cliquet doit couvrir tous les écrans d'écriture du design — une liste qui rétrécit est suspecte"
  end

  private

  def sans_commentaires(chemin)
    File.read(chemin).lines.reject { |l| l.strip.start_with?("#") }.join
  end

  def connecter(user, hub: @hub)
    sign_in_as user
    post switch_hub_path(hub)
  end

  # Le corps rendu d'un écran, vu par quelqu'un — débarrassé de ce qui change
  # d'une personne à l'autre par nature (jeton CSRF, avatar, nom dans la barre).
  def ecran(user, chemin)
    connecter(user)
    get chemin
    assert_response :success, "#{chemin} doit s'ouvrir à #{user.email_address}"
    css_select("[data-testid=designs-table], [data-testid=requests-list], main").first&.text.to_s.gsub(/\s+/, " ").strip
  end

  def creer_design(nom, phase:)
    Project.create!(hub: @hub, name: nom, kind: "design", creator: @admin,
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
  def garnir!(design)
    concept = scene(design)
    concept.recordable.update!(width_m: 40, height_m: 25)

    espece = Plant::Species.create!(latin_name: "Ribes nigrum #{design.id}", plant_type: "shrub")
    items = [
      PaletteItem.new(name: "Cassissier", strata: "shrub", species_id: espece.id, quantity: 10),
      PaletteItem.new(name: "Pommier", strata: "canopy", species_id: espece.id, quantity: 12),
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
  def lectures_par_design
    devis = @chantier.recordings.active.where(recordable_type: "Quote").order(:id).last
    {
      "éditeur" => -> { get project_conception_editor_path(@chantier) },
      "plan PDF" => -> { get project_plan_pdf_path(@chantier) },
      "analyse" => -> { get project_analysis_path(@chantier) },
      "analyse — onglet entrevue" => -> { get project_analysis_path(@chantier, tab: "interview") },
      "suivi" => -> { get project_follow_up_path(@chantier) },
      "photos de chantier" => -> { get project_worksite_photos_path(@chantier) },
      "devis (liste)" => -> { get project_quotes_path(@chantier) },
      "devis (fiche)" => -> { get project_quote_path(@chantier, devis) },
      "nouveau devis" => -> { get new_project_quote_path(@chantier) },
      "export palette" => -> { get project_palette_export_path(@chantier, format: :csv) },
      "export plantation" => -> { get project_planting_export_path(@chantier, format: :csv) },
      "page de l'outil Conception" => -> { get concept_path(scene(@chantier)) },
      "timeline des versions" => -> { get conception_versions_path(design_id: @chantier.id) },
      "commentaires du plan" => -> { get conception_annotations_path(design_id: @chantier.id) },
      "pépinière" => -> { get conception_nursery_path(design_id: @chantier.id, q: "cassis") }
    }
  end

  # Une écriture par contrôleur : c'est la granularité qui compte, une assertion
  # globale ne dirait pas LEQUEL est ouvert.
  def ecritures_interdites
    concept = scene(@chantier)
    patch_rec = @chantier.recordings.active.where(recordable_type: "Patch").first
    item_rec = @chantier.recordings.active.where(recordable_type: "PaletteItem").first
    devis = @chantier.recordings.active.where(recordable_type: "Quote").order(:id).last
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
        post conception_versions_path, params: { design_id: @chantier.id, name: "Version pirate" }
      },
      "Conceptio::AnnotationsController" => -> {
        post conception_annotations_path, params: { concept_id: concept.id, annotation: { body: "Pirate", x: "0.5", y: "0.5" } }
      },
      "Conceptio::RolesController" => -> {
        patch conception_role_path, params: { design_id: @chantier.id, role: "editor" }
      },
      "Projects::SiteAnalysesController" => -> {
        patch project_site_analysis_path(@chantier), params: { section: "climate", field: "rain", value: "pirate" }
      },
      "Projects::InterviewsController" => -> {
        patch project_interview_path(@chantier), params: { notes: "pirate" }
      },
      "Projects::MethodologyItemsController" => -> {
        post project_methodology_items_path(@chantier), params: { node_key: DesignMethodology.flat_node_keys.first }
      },
      "Projects::ObservationNotesController" => -> {
        post project_observation_notes_path(@chantier), params: { body: "pirate" }
      },
      "Projects::SoilSamplesController" => -> {
        post project_soil_samples_path(@chantier), params: { location_label: "pirate", depth_cm: "30" }
      },
      "Projects::FollowUpsController" => -> {
        patch project_follow_up_path(@chantier), params: { design_planted_on: "2026-03-01" }
      },
      "Projects::FollowUpEntriesController" => -> {
        post project_follow_up_entries_path(@chantier), params: { entry: "intervention", kind: "mulching", notes: "pirate" }
      },
      "Projects::WorksitePhotosController" => -> {
        patch project_worksite_photos_path(@chantier), params: {}
      },
      "Projects::QuotesController" => -> {
        post project_quotes_path(@chantier), params: { title: "Devis pirate", vat_rate: "21" }
      },
      "Projects::QuoteLinesController" => -> {
        post project_quote_lines_path(@chantier, devis), params: { description: "pirate", quantity: "1", unit_price: "10" }
      },
      "Conceptio::NurseryController" => -> {
        post conception_nursery_path, params: { design_id: @chantier.id, species_id: Plant::Species.first&.id }
      },
      "ConceptsController" => -> {
        patch concept_path(concept), params: { concept: { scene_width_m: "999" } }
      },
      "Projects::HoldersController" => -> {
        post project_holders_path(@chantier), params: { contact_id: contact_du_hub.id }
      },
      "Projects::DesignsController (champ hors coordination)" => -> {
        patch project_design_path(@chantier), params: { project: { design_area_m2: "9999" } }
      }
    }
  end

  def contact_du_hub
    @contact_du_hub ||= Contact.create!(hub: @hub, first_name: "Cliente", last_name: "Test", kind: "person")
  end

  # Le relevé de la spine, hors lentille : ce qui ne doit PAS bouger.
  def releve_spine(user)
    connecter(user)
    jeton = ApiToken.create!(user: user, hub: @hub, name: "spine-#{SecureRandom.hex(4)}", scopes: %w[projecto])
    auth = { "Authorization" => "Bearer #{jeton.raw_token}" }

    get projects_path
    projecto = css_select("[data-testid=project-card], [data-testid=project-row]").map { |n| n["data-project-id"] }.compact
    get search_path(q: "Beauvechain")
    recherche = response.body.scan(/Beauvechain/).size
    get everything_path
    totale = response.body.scan(/Beauvechain/).size
    get calendar_path
    calendrier = [ response.status, response.body.scan(/Beauvechain/).size ]
    get reports_path
    rapports = [ response.status, response.body.scan(/Beauvechain/).size ]
    get panneau_notifications_path
    notifications = [ response.status, response.body.scan(/Beauvechain/).size ]
    get "/api/v1/projects", headers: auth
    api = JSON.parse(response.body)["projects"].map { |p| p["id"] }.sort
    get "/api/v1/recordings", headers: auth, params: { project_id: @chantier.id }
    api_recordings = response.status

    {
      projecto: Project.accessible_to(user, @hub).pluck(:id).sort,
      projecto_rendu: projecto.sort,
      recherche: recherche,
      totale: totale,
      calendrier: calendrier,
      rapports: rapports,
      notifications: notifications,
      api: api,
      api_recordings: api_recordings,
      recordings: Recording.visible_to(user, @hub).count
    }
  end

  # Les contrôleurs du design : la lentille entière, plus les gestes de projet
  # qui touchent un design.
  def fichiers_controleurs_design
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
