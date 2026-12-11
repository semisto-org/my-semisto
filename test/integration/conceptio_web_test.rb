require "test_helper"

# Phase 7b.1 — la lentille Conceptio (ISC-231/232). Un design EST un projet
# `kind: design` : Conceptio le regarde, il ne le duplique pas.
class ConceptioWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")

    @design = Project.create!(hub: @hub, name: "Jardin-forêt Dupont", kind: "design", creator: @user, access: "all_access")
    @autre = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user, access: "all_access")

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "the lens lists design projects only" do
    get conceptio_designs_path

    assert_response :success
    assert_match "Jardin-forêt Dupont", response.body
    # Sur le contenu (`main`) seulement : le menu de saut de l'en-tête liste les
    # projets du hub partout (2026-08-17) — navigation, pas fuite de lentille.
    assert_not_includes css_select("main").map(&:text).join, "Cercle IT"
  end

  test "the root lands on the design list" do
    get conceptio_root_path

    assert_redirected_to conceptio_designs_path
  end

  test "l'en-tête n'a plus de bouton de création ni de réglages ; le type arrive posé" do
    # 2026-10-28 (Michael) — « Nouveau jardin-forêt » et « Réglages de Design
    # Morning » retirés de l'en-tête de la lentille.
    [ conceptio_designs_path, conceptio_requests_path, conceptio_interns_path ].each do |chemin|
      get chemin
      assert_response :success
      assert_select "[data-testid=new-design]", count: 0
      assert_select "[data-testid=open-settings]", count: 0
    end

    # Le type arrive dans l'adresse : la page v1 redirige vers l'écran React, qui le lit (`?type=`) et
    # ne l'accepte que s'il figure dans la liste des types du formulaire (`NouveauProjet.test.tsx`,
    # « ?type= » : posé, et inconnu ou « academy » retombe sur le défaut). Un `kind` inventé voyage
    # tel quel : c'est l'écran qui le refuse, jamais un formulaire condamné à échouer.
    get new_project_path(kind: "design")
    assert_redirected_to "/app/projets/nouveau?hub=#{@hub.id}&type=design"
    get new_project_path(kind: "jardin-magique")
    assert_redirected_to "/app/projets/nouveau?hub=#{@hub.id}&type=jardin-magique"
  end

  test "un jardin créé DEPUIS Conceptio revient dans Conceptio" do
    # Le designer atterrissait sur la page Projecto du projet, au milieu du
    # Tableau de messages et du Tableau de cartes, sans rien qui le ramène à
    # l'outil qu'il venait de quitter.
    post projects_path(return_to: "conceptio"),
         params: { project: { name: "Jardin-forêt Renard", kind: "design" } }
    cree = Project.order(:id).last
    assert_redirected_to project_conception_path(cree)

    # La provenance ne détourne QUE ce qui la concerne : un cercle créé avec le
    # même paramètre reste sur sa page de projet.
    post projects_path(return_to: "conceptio"),
         params: { project: { name: "Cercle des mardis", kind: "circle" } }
    assert_redirected_to Project.order(:id).last

    # Et sans provenance déclarée, rien ne change.
    post projects_path, params: { project: { name: "Autre jardin", kind: "design" } }
    assert_redirected_to Project.order(:id).last
  end

  test "les tuiles d'outils d'un projet neuf sont en français" do
    # `tools.name` est nil sur un projet neuf : la tuile tombait sur des libellés
    # écrits à la main, à moitié en anglais (« Message Board », « Card Table »),
    # alors que la base porte les titres FR posés par `Hub#tool_name_for` et que
    # le formulaire de création les nomme en français juste avant.
    projet = Project.create!(hub: @hub, name: "Jardin neuf", kind: "design", creator: @user, access: "all_access")
    %w[message_board card_table todoset].each { |kind| projet.install_tool!(kind: kind, creator: @user) }
    assert projet.tools.all? { |t| t.name.blank? }, "le repli n'est éprouvé que si aucun outil n'a de nom propre"

    get project_path(projet, ancienne: 1)
    assert_response :success
    assert_no_match(/Message Board/, response.body)
    assert_no_match(/Card Table/, response.body)
    assert_match(/Tableau de messages/, response.body)
    assert_match(/Tableau de cartes/, response.body)
  end

  # ISC-231 — sans le grant conceptio, la lentille est refusée.
  test "a user without the conceptio grant is refused" do
    InterfaceGrant.where(user: @user, hub: @hub, interface: "conceptio").destroy_all
    Membership.find_or_create_by!(user: @user, hub: @hub).update_column(:role, "member")

    get conceptio_designs_path

    assert_response :redirect
  end

  # ISC-232/843 — la page de l'outil agrège les recordables EXISTANTS du projet et
  # renvoie vers eux ; elle ne réimplémente pas les écrans d'outil. La Palette
  # végétale n'ayant plus de tuile au dock, cette section est sa seule porte
  # depuis le projet.
  test "la page de l'outil agrège les recordables du projet et ouvre ses portes" do
    tool = @design.install_tool!(kind: "palette", name: "Palette", creator: @user).root_recording
    Recording.compose!(bucket: @design, creator: @user, parent: tool,
                       recordable: PaletteItem.new(name: "Malus domestica", strata: "canopy"), title: "Pommier")

    get conception_tool_path(@design, creator: @user)

    assert_response :success
    assert_select "[data-testid=design-palettes] a[href=?]", palette_path(tool)
    # ISC-843 — les six portes de la conception, toutes sur la page de l'outil.
    %w[open-editor open-analysis open-quotes open-photos open-followup open-plan-pdf].each do |porte|
      assert_select "[data-testid=#{porte}]", { count: 1 }, "la porte #{porte} manque"
    end
    # On EST dans Projecto : plus de « Ouvrir le projet ».
    assert_select "[data-testid=open-in-projecto]", count: 0
    # Fil d'Ariane du shell Projecto : « Projet › … ».
    assert_select "[data-testid=perma-toolbar] a[href=?]", project_path(@design), minimum: 1
  end

  # Un projet d'un autre hub n'existe pas pour cette lentille (ISC-204).
  test "a design from another hub is not reachable" do
    other = Project.create!(hub: hubs(:catalunya), name: "Secret", kind: "design",
                            creator: users(:two), access: "all_access")

    get project_conception_path(other)

    assert_response :not_found
  end

  test "the sheet counts hours from the project's timesheets" do
    tool = @design.install_tool!(kind: "reporting", name: "Reporting", creator: @user).root_recording
    Recording.compose!(bucket: @design, creator: @user, parent: tool,
                       recordable: Timesheet.new(user: @user, hours: 7.5, worked_on: Date.current), title: "Design")

    get conception_tool_path(@design, creator: @user)

    assert_select "[data-testid=hours-total]", text: /7,5|7.5/
  end

  # 2026-10-07 (Michael) — LA CONCEPTION QUITTE LE DOCK D'UN PROJET DESIGN. Le
  # dessin se fait désormais dans le Semisto Designer (outil `designer_map`) ;
  # l'ancien éditeur reste joignable pendant la transition, par le ··· du
  # projet. La Palette végétale reste masquée comme avant — elle vit dans
  # l'éditeur. Aucune donnée ne bouge : les deux routes répondent toujours.
  test "le dock design ne porte plus la Conception, mais le ··· y mène" do
    palette = @design.install_tool!(kind: "palette", name: "Palette végétale", creator: @user)
    plan = @design.install_tool!(kind: "plan", creator: @user)

    get project_path(@design, ancienne: 1)

    assert_response :success
    assert_select "[data-tool-kind=plan]", count: 0
    assert_select "a[href=?]", concept_path(plan.root_recording), count: 0
    assert_select "a[href=?]", palette_path(palette.root_recording), count: 0
    # La porte de transition, dans le menu des réglages du projet.
    assert_select "a[data-testid=project-conception-ancien][href=?]", project_conception_path(@design), count: 1

    # Zéro perte : les deux écrans restent joignables, par leur route comme par
    # la porte stable du ···.
    get project_conception_path(@design)
    assert_redirected_to concept_path(plan.root_recording)
    get palette_path(palette.root_recording)
    assert_response :success
  end

  # Refonte, étape 1 (Michael, 2026-10-14) — LES TÂCHES ET LES DOCUMENTS D'UN
  # DESIGN VIVENT DANS LE DESIGNER. Leurs outils quittent le dock design ; ce
  # qui y était déjà reste lisible depuis le ···, sous « (ancien) ». Confirmé
  # par Michael le 2026-10-27 : pas de To-dos sur un design.
  test "le dock design masque To-dos et Docs, le ··· y mène encore" do
    todos = @design.install_tool!(kind: "todoset", name: "To-dos", creator: @user)
    docs = @design.install_tool!(kind: "vault", name: "Docs et fichiers", creator: @user)
    @design.install_tool!(kind: "message_board", name: "Messages", creator: @user)

    get project_path(@design, ancienne: 1)

    assert_response :success
    assert_select "[data-tool-kind=todoset]", count: 0
    assert_select "[data-tool-kind=vault]", count: 0
    assert_select "[data-tool-kind=message_board]", count: 1
    assert_select "a[data-testid=project-todoset-ancien][href=?]", todoset_path(todos.root_recording),
                  text: /To-dos \(ancien\)/, count: 1
    assert_select "a[data-testid=project-vault-ancien][href=?]", vault_path(docs.root_recording),
                  text: /Docs et fichiers \(ancien\)/, count: 1

    get edit_project_path(@design, ancienne: 1)
    assert_select "[data-testid=tab-enabled-#{todos.id}]", count: 0
    assert_select "[data-testid=tab-enabled-#{docs.id}]", count: 0
    assert_select "select[name=kind] option[value=todoset]", count: 0

    get todoset_path(todos.root_recording, ancienne: 1)
    assert_response :success
    get vault_path(docs.root_recording, ancienne: 1)
    assert_response :success
  end

  # 2026-10-27 (projet 13) — « j'ajoute l'outil et ça ne l'ajoute pas ». Le menu
  # proposait un outil masqué du dock design : le POST le créait, la page ne le
  # montrait pas. Ce qu'on ne montre pas, on ne le propose ni ne l'installe.
  test "« Ajouter un outil » d'un design ne propose ni n'installe un outil masqué" do
    get edit_project_path(@design, ancienne: 1)

    assert_response :success
    Project::DESIGN_HIDDEN_DOCK_TOOLS.each do |kind|
      assert_select "select[name=kind] option[value=#{kind}]", count: 0
    end
    assert_select "select[name=kind] option[value=message_board]", count: 1

    assert_no_difference -> { @design.tools.where(kind: "vault").count } do
      post project_tools_path(@design), params: { kind: "vault" }
    end
    assert_redirected_to edit_project_path(@design, anchor: "project-tabs-settings")
  end

  test "un projet qui n'est pas un design garde ses To-dos et ses Docs au dock" do
    @autre.install_tool!(kind: "todoset", name: "To-dos", creator: @user)
    @autre.install_tool!(kind: "vault", name: "Docs et fichiers", creator: @user)

    get project_path(@autre, ancienne: 1)

    assert_response :success
    assert_select "[data-tool-kind=todoset]", count: 1
    assert_select "[data-tool-kind=vault]", count: 1
    assert_select "a[data-testid=project-todoset-ancien]", count: 0
  end

  # Et la bascule « affiché / retiré » du ··· ne propose plus la Conception : un
  # outil qui n'a plus de tuile n'a pas de bascule d'affichage.
  test "le ··· d'un projet design ne propose pas de bascule pour la Conception" do
    plan = @design.install_tool!(kind: "plan", creator: @user)

    get edit_project_path(@design, ancienne: 1)

    assert_response :success
    assert_select "[data-testid=tab-enabled-#{plan.id}]", count: 0
  end

  # Le masquage ne s'applique QU'AUX projets design : ailleurs, la palette reste
  # un outil normal du dock.
  test "a non-design project keeps its palette tile" do
    @autre.install_tool!(kind: "palette", name: "Palette végétale", creator: @user)

    get project_path(@autre, ancienne: 1)

    assert_response :success
    palette = @autre.tools.find_by(kind: "palette")
    assert_select "a[href=?]", palette_path(palette.root_recording)
  end

  # ISC-849 — la fiche design de la lentille n'existe plus, sans redirection : la
  # page d'un design, c'est celle de son outil « Conception », dans le projet.
  test "les routes de la fiche Conceptio ont disparu" do
    assert_route_absente("/conceptio/designs/#{@design.id}")
    assert_route_absente("/conceptio/designs/#{@design.id}", method: :patch)
    assert_route_absente("/conceptio/designs/#{@design.id}/phase_transitions", method: :post)
    assert_route_absente("/conceptio/designs/#{@design.id}/holders", method: :post)
  end

  # ISC-846 (epic #1014, Phase 2) — l'amont a quitté la lentille pour l'outil du
  # projet, sans redirection de compatibilité : la page d'analyse et ses cinq
  # registres d'écriture n'ont plus d'URL sous `/conceptio`.
  test "les routes de l'analyse Conceptio ont disparu" do
    assert_route_absente("/conceptio/designs/#{@design.id}/analysis")
    assert_route_absente("/conceptio/designs/#{@design.id}/site_analysis", method: :patch)
    assert_route_absente("/conceptio/designs/#{@design.id}/interview", method: :patch)
    assert_route_absente("/conceptio/designs/#{@design.id}/methodology_items", method: :post)
    assert_route_absente("/conceptio/designs/#{@design.id}/observation_notes", method: :post)
    assert_route_absente("/conceptio/designs/#{@design.id}/soil_samples", method: :post)

    %i[conceptio_design_analysis_path conceptio_design_site_analysis_path
       conceptio_design_interview_path conceptio_design_methodology_items_path
       conceptio_design_observation_notes_path conceptio_design_soil_samples_path].each do |helper|
      assert_not Rails.application.routes.url_helpers.respond_to?(helper),
        "#{helper} existe encore : une porte de la lentille survit au déménagement"
    end
  end

  # ISC-847 (epic #1014, Phase 3) — l'aval a quitté la lentille pour l'outil du
  # projet, sans redirection de compatibilité : le module devis, les photos de
  # chantier, le suivi de vie, le plan PDF et les exports tableur n'ont plus
  # d'URL sous `/conceptio`. Ce qui reste sous `/conceptio/designs/:id/` est
  # l'ÉDITEUR seul — il déménage en phase 4 (ISC-848), et le banc le dit ici
  # plutôt que de laisser croire que tout est parti.
  test "les routes des devis, photos, suivi, plan PDF et exports Conceptio ont disparu" do
    assert_route_absente("/conceptio/designs/#{@design.id}/quotes")
    assert_route_absente("/conceptio/designs/#{@design.id}/quotes", method: :post)
    assert_route_absente("/conceptio/designs/#{@design.id}/quotes/new")
    assert_route_absente("/conceptio/designs/#{@design.id}/quotes/1")
    assert_route_absente("/conceptio/designs/#{@design.id}/quotes/1/new_version", method: :post)
    assert_route_absente("/conceptio/designs/#{@design.id}/quotes/1/lines", method: :post)
    assert_route_absente("/conceptio/designs/#{@design.id}/worksite_photos")
    assert_route_absente("/conceptio/designs/#{@design.id}/worksite_photos", method: :patch)
    assert_route_absente("/conceptio/designs/#{@design.id}/worksite_photos/thumbnail/abc")
    assert_route_absente("/conceptio/designs/#{@design.id}/worksite_photos/video/abc")
    assert_route_absente("/conceptio/designs/#{@design.id}/follow_up")
    assert_route_absente("/conceptio/designs/#{@design.id}/follow_up", method: :patch)
    assert_route_absente("/conceptio/designs/#{@design.id}/follow_up_entries", method: :post)
    assert_route_absente("/conceptio/designs/#{@design.id}/plan.pdf")
    assert_route_absente("/conceptio/designs/#{@design.id}/palette_export")
    assert_route_absente("/conceptio/designs/#{@design.id}/planting_export")

    %i[conceptio_design_quotes_path conceptio_design_quote_path new_conceptio_design_quote_path
       new_version_conceptio_design_quote_path conceptio_design_quote_lines_path
       conceptio_design_quote_line_path conceptio_design_worksite_photos_path
       thumbnail_conceptio_design_worksite_photos_path video_conceptio_design_worksite_photos_path
       conceptio_design_follow_up_path conceptio_design_follow_up_entries_path
       conceptio_design_follow_up_entry_path conceptio_design_plan_pdf_path
       conceptio_design_palette_export_path conceptio_design_planting_export_path].each do |helper|
      assert_not Rails.application.routes.url_helpers.respond_to?(helper),
        "#{helper} existe encore : une porte de la lentille survit au déménagement"
    end
  end

  # ISC-848 (epic #1014, Phase 4) — L'ÉDITEUR ET SES ENDPOINTS DE CANVAS ONT
  # QUITTÉ LA LENTILLE, et avec eux le dernier écran par design. L'éditeur est
  # devenu `/projects/:project_id/conception/editor` (même garde que l'analyse et
  # les devis) ; les gestes du canvas sont montés sous `/conception/…`, gardés
  # par « recording + projet ». Aucune redirection — décision Michael du
  # 2026-09-01, l'usage était encore confidentiel.
  test "les routes de l'éditeur et du canvas Conceptio ont disparu" do
    assert_route_absente("/conceptio/designs/#{@design.id}/conception")
    assert_route_absente("/conceptio/patches", method: :post)
    assert_route_absente("/conceptio/patches/1")
    assert_route_absente("/conceptio/canvas_features", method: :post)
    assert_route_absente("/conceptio/sketch_layers", method: :post)
    assert_route_absente("/conceptio/surveys", method: :post)
    assert_route_absente("/conceptio/patch_items", method: :post)
    assert_route_absente("/conceptio/palette_items/1", method: :patch)
    assert_route_absente("/conceptio/palette_items/1/variety")
    assert_route_absente("/conceptio/plant_markers", method: :post)
    assert_route_absente("/conceptio/plant_markers/destroy_all", method: :delete)
    assert_route_absente("/conceptio/data_layers", method: :patch)
    assert_route_absente("/conceptio/layer_preferences", method: :patch)
    assert_route_absente("/conceptio/versions")
    assert_route_absente("/conceptio/versions/1/restore", method: :post)
    assert_route_absente("/conceptio/role", method: :patch)
    assert_route_absente("/conceptio/annotations")
    assert_route_absente("/conceptio/nursery")

    %i[conceptio_design_conception_path conceptio_patches_path conceptio_patch_path
       conceptio_canvas_features_path conceptio_canvas_feature_path
       conceptio_sketch_layers_path conceptio_sketch_layer_path conceptio_surveys_path
       conceptio_patch_items_path conceptio_patch_item_path
       conceptio_palette_item_path variety_conceptio_palette_item_path
       conceptio_plant_markers_path conceptio_plant_marker_path
       destroy_all_conceptio_plant_markers_path conceptio_data_layers_path
       conceptio_versions_path conceptio_version_path restore_conceptio_version_path
       conceptio_role_path conceptio_annotations_path conceptio_annotation_path
       conceptio_layer_preferences_path conceptio_nursery_path].each do |helper|
      assert_not Rails.application.routes.url_helpers.respond_to?(helper),
        "#{helper} existe encore : une porte de la lentille survit au déménagement"
    end

    # …et le nouveau domicile répond bien, lui.
    assert Rails.application.routes.url_helpers.respond_to?(:project_conception_editor_path)
    assert Rails.application.routes.url_helpers.respond_to?(:conception_patches_path)
  end

  # ISC-849 — la lentille N'A PLUS AUCUNE route par design : le mouvement de
  # l'epic est terminé. Ce qui reste sous `/conceptio` tient en quatre écrans.
  test "la lentille se réduit à ses écrans transversaux" do
    chemins = Rails.application.routes.routes.map { |r| r.path.spec.to_s }
                   .select { |c| c == "/conceptio(.:format)" || c.start_with?("/conceptio/") }
                   .uniq.sort

    # 2026-10-27 (Michael) — « Stagiaires » rejoint la lentille : c'est encore un
    # écran transversal (les contacts invités du hub), pas un écran par design.
    # 2026-10-28 — « Reporting » (le portefeuille du Design Lab) aussi.
    assert_equal [ "/conceptio(.:format)", "/conceptio/designs(.:format)", "/conceptio/interns(.:format)",
                   "/conceptio/reporting(.:format)", "/conceptio/requests(.:format)", "/conceptio/settings(.:format)" ],
                 chemins,
                 "Conceptio est une lentille de coordination : Demandes, Projets, Réglages, et la racine"
  end

  # ISC-849 — les lignes de la lentille mènent à la page de l'outil du projet.
  test "les lignes de la lentille mènent à l'outil Conception du projet" do
    @design.update!(design_phase: "detailed_design")
    get conceptio_designs_path
    assert_select "[data-testid=design-row-link][href=?]", project_conception_path(@design)

    demande = Project.create!(hub: @hub, name: "Demande Chiny", kind: "design", creator: @user, access: "all_access")
    get conceptio_requests_path
    assert_select "[data-testid=request-name][href=?]", project_conception_path(demande)
  end

  # ISC-221 — la fiche montre la part de palette réellement rattachée au catalogue
  # Planto : une palette entièrement rattachée est chiffrable, le reste ne l'est pas.
  test "the sheet shows how much of the palette is catalogued" do
    species = Plant::Species.create!(latin_name: "Malus domestica", plant_type: "tree")
    variety = Plant::Variety.create!(species: species, latin_name: "Malus domestica 'Reinette'")
    tool = @design.install_tool!(kind: "palette", name: "Palette", creator: @user).root_recording
    Recording.compose!(bucket: @design, creator: @user, parent: tool,
                       recordable: PaletteItem.new(name: "x", strata: "canopy", variety: variety), title: "Pommier")
    Recording.compose!(bucket: @design, creator: @user, parent: tool,
                       recordable: PaletteItem.new(name: "Néflier", strata: "shrub"), title: "Néflier")

    get conception_tool_path(@design, creator: @user)

    assert_response :success
    assert_select "[data-testid=palette-count]", text: "2"
    assert_select "[data-testid=catalogued-ratio]", text: /1\/2/
  end

  # ISC-236 AMENDÉ le 2026-09-03 (#1059) — L'ÉTUDIANT N'A PLUS DE GRANT.
  #
  # Ce test disait : « un étudiant (User + grant conceptio) ne voit QUE les
  # designs où il est invité ». La règle était juste TANT QUE le grant
  # `conceptio` servait aux deux publics — designers ET étudiants du cursus.
  # Elle protégeait les seconds : leur ouvrir les trente-sept chantiers clients
  # (devis, prix, coordonnées) n'a jamais été l'intention.
  #
  # La décision de Michael du 2026-09-01 (epic #1014), livrée par #1052, a retiré
  # le terrain sous la règle : **un étudiant travaille son exercice par
  # l'appartenance à son projet, sans aucun grant**. Le grant `conceptio` est
  # devenu le droit de coordination de l'équipe design (#1059).
  #
  # Ce que ce banc-ci doit donc dire aujourd'hui, et qui reste vrai mot pour mot :
  # SANS GRANT, on ne voit que ses projets. C'est la vraie situation de l'étudiant.
  test "a student — no grant since #1052 — only reaches the design they are invited to" do
    student = User.create!(email_address: "etudiant@terranova.test", password: "password-etudiant-1", full_name: "Étudiante")
    Membership.create!(user: student, hub: @hub, role: "member")
    assert_not student.granted?("conceptio", hub: @hub), "depuis #1052, l'exercice s'ouvre sans grant"

    invite = Project.create!(hub: @hub, name: "Design du cursus", kind: "design", creator: @user,
                             access: "invite_only", design_phase: "detailed_design")
    invite.project_memberships.create!(user: student)
    secret = Project.create!(hub: @hub, name: "Design confidentiel", kind: "design", creator: @user,
                             access: "invite_only", design_phase: "detailed_design")

    sign_in_as student
    post switch_hub_path(@hub)

    # Son exercice s'ouvre — l'appartenance au projet suffit (ISC-933).
    get project_conception_path(invite)
    assert_response :redirect
    # Le chantier client d'à côté, non : ni la page, ni son existence.
    get project_conception_path(secret)
    assert_response :not_found
    # Et la lentille de coordination lui reste fermée : elle n'est pas pour lui.
    get conceptio_designs_path
    assert_redirected_to root_path
  end

  # Le pendant, et c'est le renversement : LA MÊME PERSONNE avec le grant est une
  # coordinatrice, et elle voit les deux chantiers. Le contrat complet
  # (lecture/écriture, bornes, contre-épreuve spine) vit dans
  # `conceptio_coordination_test.rb` ; ici on prouve juste que la lentille a
  # changé de sens sur exactement le décor où elle disait l'inverse.
  test "the same person, with the grant, coordinates every design of the hub" do
    coord = User.create!(email_address: "coord@terranova.test", password: "password-coord-1", full_name: "Coordinatrice")
    Membership.create!(user: coord, hub: @hub, role: "member")
    InterfaceGrant.create!(user: coord, hub: @hub, interface: "conceptio")
    Project.create!(hub: @hub, name: "Design confidentiel", kind: "design", creator: @user,
                    access: "invite_only", design_phase: "detailed_design")

    sign_in_as coord
    post switch_hub_path(@hub)
    get conceptio_designs_path

    assert_response :success
    assert_match "Design confidentiel", response.body
    assert_match "Jardin-forêt Dupont", response.body
  end
end
