require "test_helper"

# ISC-933→935 (#1052) — LA PORTE DES ÉCRANS PAR DESIGN.
#
# Mohammad, membre du projet design « Beauvechain », ouvrait la page de l'outil
# « Conception » et se faisait refouler au seuil de l'éditeur : « Tu n'as pas
# accès à cette application ». La phase 1 de l'epic #1014 avait fait passer la
# PAGE DE L'OUTIL à l'appartenance au projet, mais tout ce qui vit sous
# `conceptio/designs/:design_id/…` héritait encore du grant de la lentille.
#
# Ce banc tient les trois moitiés de la décision du 2026-09-02, et il ne vaut que
# parce qu'il tient les trois ensemble :
#   ISC-933 — ce qui est PAR DESIGN s'ouvre à un membre du projet sans grant ;
#   ISC-934 — ce qui est TRANSVERSAL (Demandes, Projets, Réglages) garde le
#             grant : la lentille reste le tableau de bord des designers ;
#   ISC-935 — l'ouverture n'élargit rien : un non-membre SANS grant reçoit 404
#             (jamais 403 — un refus dirait que le design existe), un autre hub
#             reçoit 404, et le rôle Lecteur refuse comme avant.
#
# ISC-935 A ÉTÉ AMENDÉ le 2026-09-03 par #1059 sur sa clause « le grant ne fait
# entrer personne dans un `invite_only` » : le grant `conceptio` est devenu le
# droit de coordination de l'équipe design, et il ouvre EN LECTURE les chantiers
# du hub. Le renversement est argumenté au-dessus du test concerné, plus bas ;
# le contrat complet vit dans `conceptio_coordination_test.rb`.
#
# Deux cliquets STRUCTURELS doublent les probes HTTP : ils itèrent les routes de
# la lentille plutôt que de faire confiance à une liste recopiée à la main. Un
# 14e écran par design ajouté sans la garde de projet, ou un écran transversal
# qui perdrait la sienne, rougit ici — il ne se découvre pas en production.
class ConceptioProjectGovernedTest < ActionDispatch::IntegrationTest
  # Le projet est `invite_only` À DESSEIN : c'est le seul régime où appartenance
  # et grant se distinguent vraiment. Sur un `all_access`, tout membre du hub
  # entre — un test y prouverait la mauvaise chose.
  setup do
    @hub = hubs(:wallonie)
    @designer = users(:one) # admin du hub, porteur du grant : il monte le décor
    @membre = users(:two)   # membre du hub et DU PROJET, sans aucun grant

    Membership.find_or_create_by!(user: @designer, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @designer, hub: @hub, interface: "conceptio")
    Membership.find_or_create_by!(user: @membre, hub: @hub).update_column(:role, "member")
    InterfaceGrant.where(user: @membre, hub: @hub).destroy_all

    @design = Project.create!(hub: @hub, name: "Beauvechain", kind: "design",
                              creator: @designer, access: "invite_only")
    @design.project_memberships.find_or_create_by!(user: @membre)

    # La scène de l'outil `plan`, calée : sans dimensions le PDF se refuse
    # (« un plan dont l'échelle serait inventée ne vaut rien sur un chantier »)
    # et la probe ne dirait plus rien de la PORTE.
    @concept_recording = @design.install_tool!(kind: "plan", creator: @designer).root_recording
    @concept_recording.recordable.update!(width_m: 40, height_m: 25)
  end

  # ── ISC-933 — les écrans par design s'ouvrent à un membre sans grant ───────

  test "un membre du projet sans grant lit tous les écrans par design" do
    connecter(@membre)
    assert_nil InterfaceGrant.find_by(user: @membre, hub: @hub, interface: "conceptio"),
      "la probe ne vaut que si ce membre n'a AUCUN grant"

    get project_conception_editor_path(@design)
    assert_response :success
    assert_select "[data-testid=editor-project]", text: "Beauvechain"

    get project_analysis_path(@design)
    assert_response :success

    get project_follow_up_path(@design)
    assert_response :success

    get project_worksite_photos_path(@design)
    assert_response :success

    get project_quotes_path(@design)
    assert_response :success

    get new_project_quote_path(@design)
    assert_response :success

    get project_plan_pdf_path(@design)
    assert_response :success
    assert_equal "application/pdf", response.media_type

    get project_palette_export_path(@design, format: :csv)
    assert_response :success

    get project_planting_export_path(@design, format: :csv)
    assert_response :success
  end

  # Epic #1014, Phase 2 — l'amont est passé sous `/projects/:project_id/…`. Le
  # banc reste ici : il éprouve la MÊME promesse d'ISC-933 (un membre sans grant
  # écrit tout), et c'est justement quand la route change qu'il faut la reprouver.
  test "un membre du projet sans grant écrit les cinq registres de l'amont" do
    connecter(@membre)
    get project_analysis_path(@design)                     # pose l'analyse de site
    get project_analysis_path(@design, tab: "interview")   # pose l'entrevue

    patch project_site_analysis_path(@design),
          params: { section: "climate", field: "rain", value: "800 mm/an" }, as: :json
    assert_response :success
    analyse = @design.recordings.active.where(recordable_type: "SiteAnalysis").first.recordable
    assert_equal "800 mm/an", analyse.field("climate", "rain")

    patch project_interview_path(@design),
          params: { notes: "Le porteur veut des petits fruits." }, as: :json
    assert_response :success
    assert_equal "Le porteur veut des petits fruits.",
                 @design.recordings.active.where(recordable_type: "Interview").first.recordable.notes

    assert_difference -> { MethodologyItem.count }, 1 do
      post project_methodology_items_path(@design),
           params: { node_key: DesignMethodology.flat_node_keys.first }
    end
    assert_response :see_other

    assert_difference -> { ObservationNote.count }, 1 do
      post project_observation_notes_path(@design), params: { body: "Sol tassé au nord." }
    end
    assert_response :see_other

    assert_difference -> { SoilSample.count }, 1 do
      post project_soil_samples_path(@design),
           params: { location_label: "Haut du pré", depth_cm: "30" }
    end
    assert_response :see_other
  end

  test "un membre du projet sans grant tient le suivi du jardin" do
    connecter(@membre)

    patch project_follow_up_path(@design), params: { design_planted_on: "2026-03-01" }
    assert_response :see_other
    assert_equal Date.new(2026, 3, 1), @design.reload.design_planted_on

    assert_difference -> { Intervention.count }, 1 do
      post project_follow_up_entries_path(@design),
           params: { entry: "intervention", kind: "mulching", notes: "Paillage des fruitiers" }
    end
    assert_response :see_other
  end

  test "un membre du projet sans grant mène un devis de bout en bout" do
    connecter(@membre)

    assert_difference -> { Quote.count }, 1 do
      post project_quotes_path(@design), params: { title: "Devis Beauvechain", vat_rate: "21" }
    end
    devis = @design.recordings.active.where(recordable_type: "Quote").order(:id).last
    assert_response :see_other

    get project_quote_path(@design, devis)
    assert_response :success

    assert_difference -> { QuoteLine.count }, 1 do
      post project_quote_lines_path(@design, devis),
           params: { description: "Plantation", quantity: "3", unit_price: "120" }
    end
    assert_response :see_other

    assert_difference -> { Quote.count }, 1 do
      post new_version_project_quote_path(@design, devis)
    end
    assert_response :see_other
  end

  test "un membre du projet sans grant rattache l'album de chantier" do
    connecter(@membre)

    patch project_worksite_photos_path(@design), params: {}
    assert_response :see_other
    assert_redirected_to project_worksite_photos_path(@design)
  end

  # LE CLIQUET S'EST RENVERSÉ, ET C'EST LA FIN DE L'EPIC #1014. Il comptait
  # combien d'écrans par design restaient dans la lentille et exigeait qu'ils y
  # portent la garde de projet ; le plancher est descendu phase après phase —
  # 13 (#1052) → 7 (Phase 2) → 1 (Phase 3) → 0 ici. Il ne reste plus rien à
  # garder dans la lentille : la question n'est plus « la garde est-elle
  # posée ? » mais « un écran par design a-t-il repoussé ici ? ».
  test "la lentille ne sert plus aucune route par design" do
    assert_empty controleurs_par_design.map(&:name),
      "ces contrôleurs servent encore une route `/conceptio/designs/:design_id/…` : " \
      "tout ce qui est par design vit dans le projet depuis la Phase 4 (ISC-848/849)"

    chemins = Rails.application.routes.routes.map { |r| r.path.spec.to_s }
                   .select { |c| c.start_with?("/conceptio/designs/:design_id/") }
    assert_empty chemins, "aucune route de la lentille ne porte plus `:design_id`"
  end

  # ── ISC-934 — la lentille reste le tableau de bord des designers ───────────

  test "les trois écrans transversaux restent refusés à un membre sans grant" do
    connecter(@membre)

    [ conceptio_requests_path, conceptio_designs_path, conceptio_settings_path ].each do |chemin|
      get chemin
      assert_redirected_to root_path, "#{chemin} est transversal : il garde le grant (ISC-934)"
      assert_equal I18n.t("flash.tenancy.interface_denied"), flash[:alert],
        "le message de refus reste celui d'aujourd'hui"
    end
  end

  test "les contrôleurs transversaux exigent toujours le grant" do
    [ Conceptio::HomeController, Conceptio::RequestsController,
      Conceptio::DesignsController, Conceptio::SettingsController ].each do |klass|
      assert_operator klass, :<, InterfaceController,
        "#{klass.name} sert un écran transversal : il passe par la garde de lentille (ISC-934)"
      assert_equal "conceptio", klass.interface_key,
        "#{klass.name} demande le grant `conceptio`, et c'est ce que la lentille est devenue"
    end
  end

  # ── ISC-935 — l'ouverture ne fabrique aucune fuite ────────────────────────

  # ── ISC-935 AMENDÉ le 2026-09-03 par #1059 (ISC-948→952) ──────────────────
  #
  # CE TEST DISAIT L'INVERSE, ET IL AVAIT RAISON DE LE DIRE. Sa version du
  # 2026-09-03 (« un porteur du grant non-membre d'un `invite_only` n'entre pas
  # davantage ») tenait la clause d'ISC-935, elle-même héritée d'ISC-236 : « la
  # lentille n'est pas une porte dérobée ». Cette règle protégeait les ÉTUDIANTS
  # du cursus, qui portaient alors le même grant `conceptio` que les designers —
  # leur ouvrir les trente-sept chantiers clients (devis, prix, coordonnées)
  # n'avait jamais été l'intention.
  #
  # Le terrain a changé sous la règle. #1052 (ce banc) a fait passer les écrans
  # PAR DESIGN à l'appartenance au projet : un étudiant entre dans son exercice
  # sans aucun grant. Le grant `conceptio` n'a donc plus qu'un rôle, et la
  # décision de Michael du 2026-09-02 l'inscrit : c'est le DROIT DE COORDINATION
  # de l'équipe design. Ce n'est pas une contradiction, c'est la même décision
  # qui se poursuit — #1052 sépare ce qui est par projet de ce qui est
  # transversal, #1059 dit ce que le transversal donne.
  #
  # Le contrat complet vit dans `conceptio_coordination_test.rb`. Ici on garde ce
  # que ce banc-ci doit continuer de dire : la porte s'ouvre EN LECTURE, et pas
  # d'un millimètre de plus.
  test "un porteur du grant non-membre COORDONNE : il lit le chantier, il ne l'écrit pas" do
    porteur = User.create!(email_address: "porteuse@exemple.be", password: "password", full_name: "Perrine Porteuse")
    Membership.create!(user: porteur, hub: @hub, role: "member")
    InterfaceGrant.create!(user: porteur, hub: @hub, interface: "conceptio")
    connecter(porteur)

    # Le grant ouvre la LENTILLE — et, depuis #1059, les chantiers qu'elle liste.
    get conceptio_designs_path
    assert_response :success
    # « Beauvechain » naît en Réception : c'est une DEMANDE, elle se lit sur
    # l'écran du triage — c'est là que la coordination doit la trouver.
    get conceptio_requests_path
    assert_response :success
    assert_select "[data-testid=request-name]", text: "Beauvechain"

    lectures, ecritures = surfaces_par_design.partition { |nom, _| LECTURES.include?(nom) }

    lectures.each do |nom, requete|
      requete.call
      assert_response :success, "#{nom} : la coordination ouvre ce chantier en lecture (ISC-949)"
    end

    ecritures.each do |nom, requete|
      requete.call
      assert_not response.successful?, "#{nom} : la coordination ne donne aucune écriture (ISC-950)"
    end
  end

  # Les surfaces d'`surfaces_par_design` qui sont des LECTURES : le reste écrit.
  LECTURES = [ "éditeur", "plan PDF", "analyse", "suivi", "photos de chantier", "devis", "export palette" ].freeze

  test "un non-membre sans grant reçoit 404, jamais un refus" do
    etranger = User.create!(email_address: "etranger@exemple.be", password: "password", full_name: "Éric Étranger")
    Membership.create!(user: etranger, hub: @hub, role: "member")
    connecter(etranger)

    surfaces_par_design.each do |nom, requete|
      requete.call
      assert_response :not_found,
        "#{nom} : un non-membre d'un `invite_only` ne doit pas apprendre que le design existe"
    end
  end

  test "un utilisateur d'un autre hub reçoit 404" do
    connecter(@designer, hub: hubs(:catalunya)) # admin des DEUX hubs, actif sur l'autre

    surfaces_par_design.each do |nom, requete|
      requete.call
      assert_response :not_found, "#{nom} : aucune fuite inter-hubs, même pour un admin"
    end
  end

  test "le rôle Lecteur refuse toujours les écritures des écrans par design" do
    connecter(@designer)
    patch conception_role_path, params: { design_id: @design.id, role: "reader" }
    get project_analysis_path(@design)

    assert_no_difference -> { ObservationNote.count } do
      post project_observation_notes_path(@design), params: { body: "Un lecteur n'écrit pas." }
    end
    assert_response :see_other
    assert_equal I18n.t("conceptio.editor.roles.read_only"), flash[:alert]

    assert_no_difference -> { Quote.count } do
      post project_quotes_path(@design), params: { title: "Devis interdit" }
    end
  end

  # ── ISC-970 — LES GESTES DU CANVAS SUIVENT LE PROJET (#1067) ──────────────
  #
  # #1052 a levé la porte des ÉCRANS ; les gestes, eux, sont montés à plat
  # (`/conceptio/patches`, `/conceptio/annotations`, …) et reçoivent leur design
  # par paramètre. Ils étaient donc restés hors du module, et Mohammad ouvrait
  # l'éditeur sans pouvoir rien y tracer : la porte levée, la table fermée.

  # Le relevé de l'issue, rejoué à l'identique. Les quatre `302 vers /` mesurés
  # le 2026-09-03 doivent être quatre succès — c'est la preuve directe que le
  # geste passe, pas une inférence sur la présence d'un module.
  test "un membre du projet sans grant pose un patch, un élément, une annotation et un croquis" do
    connecter(@membre)
    assert_nil InterfaceGrant.find_by(user: @membre, hub: @hub, interface: "conceptio"),
      "la probe ne vaut que si ce membre n'a AUCUN grant"

    get project_conception_editor_path(@design)
    assert_response :success # acquis de #1052 — la porte de l'éditeur

    assert_difference -> { Patch.count }, 1 do
      post conception_patches_path, params: {
        concept_id: @concept_recording.id,
        patch: { vertices: [ [ 0.1, 0.1 ], [ 0.4, 0.1 ], [ 0.4, 0.4 ] ].to_json }
      }
    end
    pose = Recording.where(recordable_type: "Patch").order(:id).last
    assert_redirected_to project_conception_editor_path(@design, selected: pose.id)

    assert_difference -> { CanvasFeature.count }, 1 do
      post conception_canvas_features_path, params: {
        concept_id: @concept_recording.id,
        canvas_feature: { kind: "animal", points: [ [ 0.5, 0.5 ] ].to_json }
      }
    end
    element = Recording.where(recordable_type: "CanvasFeature").order(:id).last
    assert_redirected_to project_conception_editor_path(@design, feature: element.id)

    assert_difference -> { Annotation.count }, 1 do
      post conception_annotations_path, params: {
        concept_id: @concept_recording.id,
        annotation: { body: "Le châtaignier ira là ?", x: "0.42", y: "0.31" }
      }
    end
    fil = Recording.where(recordable_type: "Annotation").order(:id).last
    assert_redirected_to project_conception_editor_path(@design, annotation: fil.id)

    assert_difference -> { SketchLayer.count }, 1 do
      post conception_sketch_layers_path,
           params: { concept_id: @concept_recording.id }.to_json,
           headers: { "Content-Type" => "application/json", "Accept" => "application/json" }
    end
    assert_response :created
    assert_equal Recording.where(recordable_type: "SketchLayer").order(:id).last.id,
                 JSON.parse(response.body)["id"]
  end

  # Le reste du groupe — composer, placer, préciser, caler, versionner, puiser
  # dans la pépinière. La liste des gestes se relève, elle ne se recopie pas :
  # ce test est l'exercice HTTP du cliquet structurel qui suit.
  test "un membre du projet sans grant compose, place, cale et versionne" do
    meubler_la_scene!
    connecter(@membre)

    # Composition : une ligne {quantité × specimen} dans le patch.
    assert_difference -> { PatchItem.count }, 1 do
      post conception_patch_items_path,
           params: { patch_recording_id: @patch.id, palette_item_id: @specimen.recordable.id }
    end
    assert_redirected_to conception_patch_path(@patch)

    # Le panneau du patch — la réponse canonique de toutes les mutations.
    get conception_patch_path(@patch)
    assert_response :success

    # Le specimen se précise (tableur vivant).
    patch conception_palette_item_path(@specimen), params: { palette_item: { common_name: "Cassis" } }
    assert_response :redirect
    assert_equal "Cassis", @specimen.recordable.reload.common_name

    # Un sujet isolé posé à la main sur la scène.
    assert_difference -> { PlantMarker.count }, 1 do
      post conception_plant_markers_path, params: {
        concept_id: @concept_recording.id, palette_item_id: @specimen.recordable.id, x: "0.6", y: "0.6"
      }
    end

    # Le calage géographique (WalOnMap stubé — aucune sortie réseau en test).
    avec_grille_stubee(->(**) { GRILLE_MNT }) do
      patch conception_data_layers_path, params: {
        concept_id: @concept_recording.id, data_layers: { lambert_x: "185000", lambert_y: "128000" }
      }
    end
    assert_redirected_to project_conception_editor_path(@design)
    assert @concept_recording.recordable.reload.geo_anchored?

    # La timeline des versions, et une version nommée.
    get conception_versions_path(design_id: @design.id)
    assert_response :success
    assert_difference -> { DesignVersion.count }, 1 do
      post conception_versions_path, params: { design_id: @design.id, design_version: { name: "Avant plantation" } }
    end

    # Le drawer « Ajouter depuis la pépinière ».
    get conception_nursery_path(design_id: @design.id, q: "ribes")
    assert_response :success
  end

  # ISC-972 — la bascule de rôle ENTRE dans ce lot. Elle résout son design par
  # paramètre comme les autres gestes (`hub_design_projects.find`), et elle
  # n'ouvre aucune donnée : elle n'écrit qu'une clé de SESSION. La laisser au
  # grant fabriquait un piège à sens unique — un membre sans grant peut tracer
  # mais ne peut ni se mettre en Lecteur, ni en revenir.
  test "un membre du projet sans grant bascule en Lecteur et en revient" do
    connecter(@membre)

    patch conception_role_path, params: { design_id: @design.id, role: "reader" }
    assert_redirected_to project_conception_editor_path(@design)
    assert_equal I18n.t("conceptio.editor.roles.now_reader"), flash[:notice]

    patch conception_role_path, params: { design_id: @design.id, role: "editor" }
    assert_equal I18n.t("conceptio.editor.roles.now_editor"), flash[:notice]
  end

  # ── ISC-971 — LE CLIQUET DU GROUPE CANVAS, ET IL EST STRUCTUREL ───────────

  # Premier cliquet, retourné lui aussi (ISC-848) : plus AUCUN contrôleur de la
  # lentille ne résout un design depuis un paramètre. La liste se lit dans le
  # code, jamais dans un tableau recopié — #1052 avait payé le prix d'une liste
  # tenue à la main, qui oubliait `palette_exports`.
  test "aucun contrôleur de la lentille ne résout plus un design par paramètre" do
    assert_empty controleurs_par_parametre.map(&:name),
      "ces contrôleurs de la lentille résolvent encore un design : les gestes du " \
      "canvas vivent sous `/conception/…` et la fiche sous `/projects/…` (ISC-848)"
  end

  # Second cliquet, lu dans les ROUTES : la lentille EST ses quatre écrans
  # transversaux, et rien de plus. Un cinquième contrôleur monté sous
  # `/conceptio/…` rougit ici — il ne se découvre pas en production.
  test "la lentille se réduit à ses quatre écrans transversaux" do
    # 2026-10-27 (Michael) — « Stagiaires » : transversal lui aussi (les
    # contacts invités du hub), aucun design n'y est résolu. 2026-10-28 —
    # « Reporting » (le portefeuille du Design Lab) : transversal aussi.
    transversaux = [ Conceptio::HomeController, Conceptio::RequestsController,
                     Conceptio::DesignsController, Conceptio::SettingsController,
                     Conceptio::InternsController, Conceptio::ReportingController ]

    assert_equal transversaux.map(&:name).sort, controleurs_de_la_lentille.map(&:name).sort,
      "Conceptio est une LENTILLE DE COORDINATION : Demandes, Projets, Réglages, " \
      "et la racine (ISC-849). Tout le reste vit dans le projet."
  end

  # ── ISC-848 — LE NOUVEAU DOMICILE DU CANVAS, ET SA GARDE ───────────────

  # Le cliquet du déménagement : tout contrôleur servant `/conception/…` est un
  # geste de l'outil, donc gardé par « recording + projet » et JAMAIS par un
  # grant d'interface. Remonter l'un d'eux sous `InterfaceController` ferait
  # revenir exactement le défaut de #1052 — un membre du projet refoulé au seuil
  # de son propre plan —, et le refus tomberait AVANT le scoping projet.
  test "tout contrôleur du canvas est gardé par le projet, jamais par un grant" do
    canvas = Rails.application.routes.routes.filter_map { |route|
      chemin = route.path.spec.to_s
      next unless chemin.start_with?("/conception/")
      "#{route.defaults[:controller]}_controller".camelize.constantize
    }.uniq

    assert_operator canvas.size, :>=, 12, "le groupe canvas ne se vide pas en silence"

    canvas.each do |klass|
      assert_operator klass, :<, Conception::BaseController,
        "#{klass.name} sert `/conception/…` : son socle est celui du canvas (ISC-848)"
      assert_not klass < InterfaceController,
        "#{klass.name} redemanderait un grant d'interface par-dessus la garde de projet"
    end
  end

  # L'éditeur, lui, est un ÉCRAN du projet : même socle que l'analyse (Phase 2),
  # les devis et le suivi (Phase 3). La garde est structurelle — il n'y a plus de
  # module à poser, c'est l'héritage qui la porte.
  test "l'éditeur est un écran du projet, gardé comme les autres" do
    assert_operator Projects::ConceptionEditorsController, :<, Projects::DesignBaseController
    assert_not Projects::ConceptionEditorsController < InterfaceController
    assert_equal "editor", Projects::ConceptionEditorsController._layout,
      "il reste plein écran par nature (ISC-848)"
  end

  # ── ISC-972 — L'OUVERTURE NE FABRIQUE AUCUNE FUITE SUR LE CANVAS ──────────

  # ── ISC-972 AMENDÉ le 2026-09-04 par #1059 (ISC-948→952) ─────────────────
  #
  # CE TEST DISAIT « un porteur du grant non-membre n'atteint aucun geste du
  # canvas → 404 », ET IL AVAIT RAISON LE JOUR OÙ IL A ÉTÉ ÉCRIT : le grant ne
  # devait rien ouvrir de plus que l'appartenance. La décision de Michael du
  # 2026-09-02 en a fait le DROIT DE COORDINATION de l'équipe design — il fait
  # voir, en lecture, les 37 chantiers du hub.
  #
  # Le 404 ne peut donc plus être la réponse pour ce porteur-là : ce chantier
  # existe pour lui, il le voit listé dans Design Labs et le plan se rend à son
  # écran. Le refus se déplace d'un cran — de « ça n'existe pas » à « tu ne
  # l'écris pas », c'est-à-dire sur le rôle Lecteur d'ISC-503, dont il ne peut
  # pas sortir. La règle entière et son motif sont en tête de
  # `ConceptionEditorRole` : 404 répond à l'EXISTENCE, le refus Lecteur répond au
  # DROIT D'ÉCRIRE, dans cet ordre.
  #
  # CE QUE #1067 PROTÉGEAIT RESTE PROTÉGÉ, et c'est le cœur de ce test : rien
  # n'est écrit. Le 404 le prouvait implicitement ; ici on l'affirme, recordable
  # par recordable. Les trois autres bancs d'ISC-972 — sans grant, autre hub,
  # hub voisin — ne bougent pas d'une ligne.
  test "un porteur du grant non-membre LIT le canvas et n'y écrit rien" do
    meubler_la_scene!
    porteur = User.create!(email_address: "porteur-canvas@exemple.be", password: "password",
                           full_name: "Pauline Porteuse")
    Membership.create!(user: porteur, hub: @hub, role: "member")
    InterfaceGrant.create!(user: porteur, hub: @hub, interface: "conceptio")
    connecter(porteur)

    get conceptio_designs_path
    assert_response :success, "le grant ouvre la lentille — et, depuis #1059, les chantiers qu'elle liste"

    lectures, ecritures = gestes_du_canvas.partition { |nom, _| LECTURES_DU_CANVAS.include?(nom) }

    lectures.each do |nom, requete|
      requete.call
      assert_response :success, "#{nom} : la coordination lit le canvas (ISC-949)"
    end

    assert_no_difference [ -> { Patch.count }, -> { CanvasFeature.count }, -> { Annotation.count },
                           -> { SketchLayer.count }, -> { PatchItem.count }, -> { PlantMarker.count },
                           -> { DesignVersion.count } ] do
      ecritures.each do |nom, requete|
        requete.call
        assert_not response.successful?, "#{nom} : la coordination n'écrit pas (ISC-950)"
        assert_not_equal 404, response.status,
          "#{nom} : le refus dit « tu ne l'écris pas », pas « ça n'existe pas » — " \
          "règle en tête de `ConceptionEditorRole`"
      end
    end
    assert_equal "Verger", @patch.recordable.reload.name, "et rien n'a été modifié en place"
  end

  # Les entrées de `gestes_du_canvas` qui sont des LECTURES : le reste écrit.
  LECTURES_DU_CANVAS = [ "panneau d'un patch", "liste des commentaires",
                         "timeline des versions", "pépinière" ].freeze

  test "un non-membre sans grant reçoit 404 sur les gestes du canvas, jamais un refus" do
    meubler_la_scene!
    etranger = User.create!(email_address: "etranger-canvas@exemple.be", password: "password",
                            full_name: "Édouard Étranger")
    Membership.create!(user: etranger, hub: @hub, role: "member")
    connecter(etranger)

    gestes_du_canvas.each do |nom, requete|
      requete.call
      assert_response :not_found,
        "#{nom} : un non-membre d'un `invite_only` ne doit pas apprendre que le design existe"
    end
  end

  test "un utilisateur d'un autre hub reçoit 404 sur les gestes du canvas" do
    meubler_la_scene!
    connecter(@designer, hub: hubs(:catalunya)) # admin des DEUX hubs, actif sur l'autre

    gestes_du_canvas.each do |nom, requete|
      requete.call
      assert_response :not_found, "#{nom} : aucune fuite inter-hubs, même pour un admin"
    end
  end

  test "aucun geste du canvas n'écrit dans un projet du hub voisin" do
    meubler_la_scene!
    connecter(@designer, hub: hubs(:catalunya))

    assert_no_difference [ -> { Patch.count }, -> { CanvasFeature.count }, -> { Annotation.count },
                           -> { SketchLayer.count }, -> { PatchItem.count }, -> { PlantMarker.count },
                           -> { DesignVersion.count } ] do
      gestes_du_canvas.each_value(&:call)
    end
  end

  # Le rôle Lecteur borne l'écriture DANS l'éditeur — c'est lui, et non le
  # grant. Il doit refuser un membre sans grant exactement comme il refuse un
  # designer : sinon l'ouverture aurait déplacé la frontière au lieu de la
  # laisser où elle est.
  test "le rôle Lecteur refuse toujours les gestes du canvas d'un membre sans grant" do
    meubler_la_scene!
    connecter(@membre)
    patch conception_role_path, params: { design_id: @design.id, role: "reader" }

    assert_no_difference -> { Patch.count } do
      post conception_patches_path, params: {
        concept_id: @concept_recording.id,
        patch: { vertices: [ [ 0.1, 0.1 ], [ 0.4, 0.1 ], [ 0.4, 0.4 ] ].to_json }
      }
    end
    assert_equal I18n.t("conceptio.editor.roles.read_only"), flash[:alert]

    # L'autosave d'un trait répond 403, silencieux — le geste JSON du canvas.
    patch conception_sketch_layer_path(@croquis),
          params: { sketch_layer: { strokes: [ { "tool" => "pen", "points" => [ [ 0.1, 0.2, 0.5 ] ] } ] } }.to_json,
          headers: { "Content-Type" => "application/json", "Accept" => "application/json" }
    assert_response :forbidden
    assert_empty @croquis.recordable.reload.strokes

    assert_no_difference -> { PatchItem.count } do
      post conception_patch_items_path,
           params: { patch_recording_id: @patch.id, palette_item_id: @specimen.recordable.id }
    end

    # …et il commente toujours (ISC-501) : le Lecteur n'est pas un muet.
    assert_difference -> { Annotation.count }, 1 do
      post conception_annotations_path, params: {
        concept_id: @concept_recording.id, annotation: { body: "Question de lecteur", x: "0.5", y: "0.5" }
      }
    end
  end

  private

  # Une grille MNT plausible, pour caler la scène sans sortie réseau.
  GRILLE_MNT = Array.new(6) { (0..7).map { |c| 100.0 + c * 3 } }.freeze

  # Minitest 6 n'embarque plus minitest/mock : stub manuel, restauré en ensure.
  def avec_grille_stubee(callable)
    singleton = WalOnMapClient.singleton_class
    original = WalOnMapClient.method(:fetch_grid)
    singleton.send(:define_method, :fetch_grid) { |**kw| callable.call(**kw) }
    yield
  ensure
    singleton.send(:define_method, :fetch_grid, original)
  end

  # La scène meublée : un patch, un specimen de palette, un calque de croquis,
  # un élément posé et un fil ancré. Composés au MODÈLE (le décor n'a pas à
  # passer par les portes qu'on éprouve).
  def meubler_la_scene!
    @patch = Recording.compose!(bucket: @design, creator: @designer, parent: @concept_recording,
                                recordable: Patch.new(name: "Verger", vertices: [ [ 0, 0 ], [ 1, 0 ], [ 1, 1 ] ]),
                                title: "Verger")
    @specimen = Recording.compose!(bucket: @design, creator: @designer,
                                   recordable: PaletteItem.new(name: "Ribes nigrum", strata: "shrub"),
                                   title: "Ribes nigrum")
    @croquis = Recording.compose!(bucket: @design, creator: @designer, parent: @concept_recording,
                                  recordable: SketchLayer.new(name: "Croquis du 3 septembre"),
                                  title: "Croquis du 3 septembre")
  end

  # Un geste par contrôleur du groupe canvas — ceux montés à plat, qui reçoivent
  # leur design par paramètre. C'est sur ceux-là que les refus d'ISC-972
  # tombent en 404, jamais en 403 : un refus dirait que le design existe.
  # Demande `meubler_la_scene!` d'abord.
  def gestes_du_canvas
    {
      "poser un patch" => -> {
        post conception_patches_path, params: {
          concept_id: @concept_recording.id,
          patch: { vertices: [ [ 0.1, 0.1 ], [ 0.4, 0.1 ], [ 0.4, 0.4 ] ].to_json }
        }
      },
      "panneau d'un patch" => -> { get conception_patch_path(@patch) },
      "poser un élément" => -> {
        post conception_canvas_features_path, params: {
          concept_id: @concept_recording.id,
          canvas_feature: { kind: "animal", points: [ [ 0.5, 0.5 ] ].to_json }
        }
      },
      "annoter" => -> {
        post conception_annotations_path, params: {
          concept_id: @concept_recording.id, annotation: { body: "x", x: "0.4", y: "0.3" }
        }
      },
      "liste des commentaires" => -> { get conception_annotations_path(design_id: @design.id) },
      "croquis" => -> {
        post conception_sketch_layers_path,
             params: { concept_id: @concept_recording.id }.to_json,
             headers: { "Content-Type" => "application/json", "Accept" => "application/json" }
      },
      "composition d'un patch" => -> {
        post conception_patch_items_path,
             params: { patch_recording_id: @patch.id, palette_item_id: @specimen.recordable.id }
      },
      "specimen de palette" => -> {
        patch conception_palette_item_path(@specimen), params: { palette_item: { common_name: "x" } }
      },
      "placer un sujet isolé" => -> {
        post conception_plant_markers_path, params: {
          concept_id: @concept_recording.id, palette_item_id: @specimen.recordable.id, x: "0.6", y: "0.6"
        }
      },
      "calage WalOnMap" => -> {
        patch conception_data_layers_path, params: {
          concept_id: @concept_recording.id, data_layers: { lambert_x: "185000", lambert_y: "128000" }
        }
      },
      "timeline des versions" => -> { get conception_versions_path(design_id: @design.id) },
      "enregistrer une version" => -> {
        post conception_versions_path, params: { design_id: @design.id, design_version: { name: "x" } }
      },
      "pépinière" => -> { get conception_nursery_path(design_id: @design.id, q: "ribes") },
      "bascule de rôle" => -> { patch conception_role_path, params: { design_id: @design.id, role: "reader" } }
    }
  end

  # Tous les contrôleurs servant au moins une route `/conceptio/…`, lus dans la
  # table de routage — la seule liste qui ne peut pas mentir.
  def controleurs_de_la_lentille
    Rails.application.routes.routes.filter_map { |route|
      chemin = route.path.spec.to_s
      next unless chemin == "/conceptio(.:format)" || chemin.start_with?("/conceptio/")
      "#{route.defaults[:controller]}_controller".camelize.constantize
    }.uniq
  end

  # Ceux d'entre eux qui RÉSOLVENT UN DESIGN DEPUIS UN PARAMÈTRE : la lecture se
  # fait dans leur source, jamais dans un tableau tenu à la main. Les deux
  # helpers du socle sont les seuls chemins vers un design précis, et ils
  # portent tous deux la vérification d'appartenance au projet.
  RESOLUTION_PAR_PARAMETRE = /design_recording!\(|hub_design_projects\.find\(/
  def controleurs_par_parametre
    controleurs_de_la_lentille.select do |klass|
      fichier = Object.const_source_location(klass.name)&.first
      fichier.present? && File.read(fichier).match?(RESOLUTION_PAR_PARAMETRE)
    end
  end

  def connecter(user, hub: @hub)
    sign_in_as user
    post switch_hub_path(hub)
  end

  # Un échantillon des surfaces par design, une par contrôleur : c'est sur
  # celles-là que les trois refus d'ISC-935 doivent tomber en 404.
  #
  # Epic #1014, Phase 2 (2026-09-08) — les six premières ont déménagé sous
  # `/projects/:project_id/…` et sont servies par des contrôleurs Projecto. Elles
  # RESTENT dans cette table, et c'est le point : ISC-935 dit que le refus est le
  # même 404 partout, et le déménagement ne doit rien y changer. Une surface
  # retirée d'ici parce qu'elle a changé d'URL, c'est la garantie qu'on cesse de
  # vérifier au moment précis où elle bouge.
  def surfaces_par_design
    devis = @design.recordings.active.where(recordable_type: "Quote").order(:id).last
    {
      "éditeur" => -> { get project_conception_editor_path(@design) },
      "plan PDF" => -> { get project_plan_pdf_path(@design) },
      "analyse" => -> { get project_analysis_path(@design) },
      "analyse de site" => -> { patch project_site_analysis_path(@design), params: { section: "climate", field: "rain", value: "x" } },
      "entrevue" => -> { patch project_interview_path(@design), params: { notes: "x" } },
      "trame méthodologique" => -> { post project_methodology_items_path(@design), params: { node_key: "x" } },
      "notes de terrain" => -> { post project_observation_notes_path(@design), params: { body: "x" } },
      "échantillons de sol" => -> { post project_soil_samples_path(@design), params: { location_label: "x" } },
      "suivi" => -> { get project_follow_up_path(@design) },
      "écriture du suivi" => -> { post project_follow_up_entries_path(@design), params: { entry: "visit", kind: "seasonal" } },
      "photos de chantier" => -> { get project_worksite_photos_path(@design) },
      "devis" => -> { get project_quotes_path(@design) },
      "ligne de devis" => -> { post project_quote_lines_path(@design, devis || 0), params: { description: "x" } },
      "export palette" => -> { get project_palette_export_path(@design, format: :csv) }
    }
  end

  # Les contrôleurs qui servent au moins une route `/conceptio/designs/:design_id/…`,
  # lus dans la table de routage — la seule liste qui ne peut pas mentir.
  def controleurs_par_design
    Rails.application.routes.routes.filter_map { |route|
      chemin = route.path.spec.to_s
      next unless chemin.start_with?("/conceptio/designs/:design_id/")
      "#{route.defaults[:controller]}_controller".camelize.constantize
    }.uniq
  end
end
