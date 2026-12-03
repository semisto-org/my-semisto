require "test_helper"

# 7b.4-V1 T3 (ISC-493/494/497/498) — la composition d'un patch (quantités
# maîtres), le statut des specimens, le rail palette, l'onglet Patches
# (KPI + alertes + tableau) et la coupe de strates servie par le panneau.
class ConceptioCompositionTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @design = Project.create!(hub: @hub, name: "Jardin-forêt Dupont", kind: "design", creator: @user, access: "all_access")
    # Scène calée 10 m × 10 m ; patch plein écran = 100 m².
    @scene = Recording.compose!(bucket: @design, creator: @user,
                                recordable: Concept.new(width_m: 10, height_m: 10), title: "Concept")
    Tool.create!(project: @design, kind: "plan", root_recording: @scene, position: 99)
    @patch = Recording.compose!(bucket: @design, creator: @user, parent: @scene,
                                recordable: Patch.new(name: "Verger", vertices: [ [ 0, 0 ], [ 1, 0 ], [ 1, 1 ], [ 0, 1 ] ]),
                                title: "Verger")
    @cassis = compose_palette_item(name: "Ribes nigrum", common_name: "Cassissier", strata: "shrub", target_density: 0.5)

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def compose_palette_item(**attrs)
    Recording.compose!(bucket: @design, creator: @user,
                       recordable: PaletteItem.new(attrs), title: attrs[:name])
  end

  def compose_line(palette_item_recording, quantity:)
    Recording.compose!(bucket: @design, creator: @user, parent: @patch,
                       recordable: PatchItem.new(palette_item: palette_item_recording.recordable, quantity:), title: nil)
  end

  test "adding a specimen from the rail prefills the master quantity and reloads the panel" do
    assert_difference -> { PatchItem.count }, 1 do
      post conception_patch_items_path, params: { patch_recording_id: @patch.id, palette_item_id: @cassis.recordable.id }
    end
    assert_response :see_other
    assert_redirected_to conception_patch_path(@patch)
    line = PatchItem.last
    assert_equal 50, line.quantity # 0,5/m² × 100 m²

    follow_redirect!
    assert_select "[data-testid=composition-card-#{line.recording.id}]"
    assert_select "[data-testid=patch-quantity]", text: "50 plants"
  end

  test "the same specimen cannot be composed twice in one patch (spine guard)" do
    compose_line(@cassis, quantity: 10)
    assert_no_difference -> { PatchItem.count } do
      post conception_patch_items_path, params: { patch_recording_id: @patch.id, palette_item_id: @cassis.recordable.id }
    end
    assert_response :see_other
  end

  test "a specimen from another project is refused by the spine guard" do
    autre = Project.create!(hub: @hub, name: "Autre design", kind: "design", creator: @user, access: "all_access")
    etranger = Recording.compose!(bucket: autre, creator: @user,
                                  recordable: PaletteItem.new(name: "Étranger", strata: "shrub"), title: "Étranger")
    assert_no_difference -> { PatchItem.count } do
      post conception_patch_items_path, params: { patch_recording_id: @patch.id, palette_item_id: etranger.recordable.id }
    end
    assert_response :see_other
  end

  test "steppers update the master quantity and the panel shows the derived density" do
    line = compose_line(@cassis, quantity: 50)

    patch conception_patch_item_path(line), params: { patch_item: { quantity: 51 } }
    assert_redirected_to conception_patch_path(@patch)
    assert_equal 51, line.recordable.reload.quantity

    follow_redirect!
    assert_select "[data-testid=density-#{line.id}]", text: "0,51 /m²"
  end

  # Une zone tracée d'un clic de trop restait POUR TOUJOURS : pas de route, pas
  # de geste. Elle continuait à compter dans les KPI, à alerter, à partir dans
  # les exports et le devis.
  test "une zone se retire, et emmène sa composition et ses plants placés" do
    ligne = compose_line(@cassis, quantity: 3)
    marqueurs = 3.times.map do |i|
      Recording.compose!(bucket: @design, creator: @user, parent: @patch, title: nil,
                         recordable: PlantMarker.new(number: 90 + i, x: 0.2 + i * 0.1, y: 0.3,
                                                     palette_item: @cassis.recordable))
    end

    get conception_patch_path(@patch) # le panneau arrive par son frame
    assert_select "[data-testid=trash-patch]", 1
    assert_select "form[data-turbo-confirm*='3 plants']", 1

    delete conception_patch_path(@patch)
    assert_response :see_other

    assert_equal "trashed", @patch.reload.status
    assert_equal "trashed", ligne.reload.status, "la composition part avec la zone"
    marqueurs.each { |m| assert_equal "trashed", m.reload.status, "les plants placés aussi" }
    # Le `trashed_at` COMMUN est ce qui rend la restauration exacte.
    assert_equal [ @patch.trashed_at ], marqueurs.map { |m| m.reload.trashed_at }.uniq

    # Et l'addition du projet n'en compte plus un seul.
    assert_equal 0, PlantedQuantities.for(@design).total
    get project_conception_editor_path(@design, tab: "patches")
    assert_select "[data-testid=patch-row-#{@patch.id}]", 0
  end

  # La règle vit sur la SPINE (`Patch.trashes_children?`), pas dans l'écran :
  # la corbeille générique du projet et l'API polymorphe l'appliquent aussi,
  # sinon elles laissent des enfants ACTIFS sous un parent disparu — hors de la
  # corbeille, donc invisibles à qui voudrait les restaurer ou les purger.
  test "la corbeille générique et l'API emmènent aussi la composition" do
    ligne = compose_line(@cassis, quantity: 5)
    marqueur = Recording.compose!(bucket: @design, creator: @user, parent: @patch, title: nil,
                                  recordable: PlantMarker.new(number: 7, x: 0.3, y: 0.3,
                                                              palette_item: @cassis.recordable))

    @patch.trash! # le chemin de la corbeille générique
    assert_equal %w[trashed trashed], [ ligne.reload.status, marqueur.reload.status ]
    assert_equal 0, Recording.active.where(bucket: @design, recordable_type: %w[PatchItem PlantMarker]).count,
                 "aucun orphelin actif ne reste dans la spine"
  end

  # L'analyse de sol ne peut pas rester dans son tiroir : elle doit revenir au
  # moment où l'on compose des comestibles.
  test "un sol suspecté pollué remonte dans les alertes de l'éditeur, et mène à l'analyse" do
    get project_conception_editor_path(@design, tab: "patches")
    assert_select "[data-testid=alert-count-blocking]", text: /0/

    Recording.compose!(bucket: @design, creator: @user, title: "Bord de voirie",
                       recordable: SoilSample.new(location_label: "Bord de voirie", depth_cm: 30,
                                                  lab_status: "received", pollutant_flag: true))

    get project_conception_editor_path(@design, tab: "patches")
    assert_select "[data-testid=alert-count-blocking]", text: /1/
    assert_select "[data-testid=alert-row]", text: /Sol suspecté pollué — Bord de voirie/
    # L'alerte mène à l'endroit où on la lève.
    assert_select "[data-testid=alert-row] a[href=?]", project_analysis_path(@design, tab: "soil"), 1
  end

  # Le panneau montrait la part portée par chaque espèce, l'alerte parlait du
  # total de la strate : deux nombres sans rapport visible. Le récapitulatif par
  # strate donne au designer le nombre que la règle juge, et la ligne d'espèce
  # dit ce qu'elle est — une part.
  test "the panel shows the strata totals the density rule judges, not just per-species shares" do
    autre_arbustif = compose_palette_item(name: "Corylus avellana", common_name: "Noisetier", strata: "shrub")
    ligne = compose_line(@cassis, quantity: 12)  # 0,12/m²
    compose_line(autre_arbustif, quantity: 10)   # 0,10/m² → total strate 0,22/m², dans la plage 0,2–2

    get conception_patch_path(@patch)
    assert_select "[data-testid=strata-density-shrub]", text: /0,22 \/m².*plage 0,2–2/
    assert_select "[data-testid=strata-density-shrub] .text-amber-600", false,
                  "une strate dans sa plage ne s'alarme pas"
    assert_select "[data-testid=density-#{ligne.id}]", text: "0,12 /m²"
  end

  test "resizing the patch keeps the master quantities — only density moves (D5)" do
    line = compose_line(@cassis, quantity: 50) # 100 m² → 0,5/m²

    # Le patch rétrécit au quart (25 m²) : la quantité ne bouge pas, la
    # densité recalculée quadruple.
    patch conception_patch_path(@patch), params: { patch: { vertices: [ [ 0, 0 ], [ 0.5, 0 ], [ 0.5, 0.5 ], [ 0, 0.5 ] ] } }, as: :json
    assert_response :ok
    assert_equal 50, line.recordable.reload.quantity

    get conception_patch_path(@patch)
    assert_select "[data-testid=patch-quantity]", text: "50 plants"
    assert_select "[data-testid=density-#{line.id}]", text: "2 /m²"
  end

  test "removing a line trashes its recording after client-side confirmation" do
    line = compose_line(@cassis, quantity: 10)

    delete conception_patch_item_path(line)
    assert_redirected_to conception_patch_path(@patch)
    assert_equal "trashed", line.reload.status

    follow_redirect!
    assert_select "[data-testid=composition-card-#{line.id}]", count: 0
  end

  test "changing a specimen status feeds the rail and the status rule" do
    @patch.recordable.update!(state: "validated")
    compose_line(@cassis, quantity: 50)

    patch conception_palette_item_path(@cassis), params: { patch_recording_id: @patch.id, palette_item: { status: "discarded" } }
    assert_redirected_to conception_patch_path(@patch)
    assert @cassis.recordable.reload.discarded?

    # Écarté : il sort du rail Concept…
    get project_conception_editor_path(@design)
    assert_select "[data-testid=palette-rail] [data-palette-item-id='#{@cassis.recordable.id}']", count: 0

    # …et déclenche l'alerte bloquante canonique au dashboard.
    get project_conception_editor_path(@design, tab: "patches")
    assert_select "[data-testid=alert-count-blocking]", text: /1 Bloquant/
    assert_select "[data-testid=alert-row]", text: /Cassissier est écarté dans un patch validé\./
  end

  test "the patches dashboard shows KPI, table and project total on known numbers" do
    noyer = compose_palette_item(name: "Juglans regia", common_name: "Noyer", strata: "canopy", status: "validated")
    compose_line(@cassis, quantity: 50)
    compose_line(noyer, quantity: 2)

    get project_conception_editor_path(@design, tab: "patches")
    assert_response :success
    assert_select "[data-testid=patches-dashboard]"
    assert_select "[data-testid=kpi-patches] .text-2xl", text: "1"
    assert_select "[data-testid=kpi-area] .text-2xl", text: "100"
    assert_select "[data-testid=kpi-specimens] .text-2xl", text: "2"
    assert_select "[data-testid=kpi-plants] .text-2xl", text: "52"
    assert_select "[data-testid=patch-row-#{@patch.id}]" do
      assert_select "a[href=?]", project_conception_editor_path(@design, selected: @patch.id, zoom: 1)
    end
    assert_select "[data-testid=patches-total]", text: /Total projet/
    assert_select "[data-testid=alerts-empty]", text: "Conception cohérente — aucune alerte."
    # Les trois sorties de l'onglet mènent quelque part. « Chiffrer en devis »
    # était un bouton DÉSACTIVÉ promettant « la vague devis (D7) — prochaine
    # tranche », livrée depuis : il pointe sur le devis pré-rempli.
    assert_select "[data-testid=export-quote][href=?]",
                  new_project_quote_path(@design, from: "palette"), { count: 1 }
    assert_select "[data-testid=export-quote][disabled]", { count: 0 }
    assert_select "[data-testid=planting-xlsx]", { count: 1 }
    assert_select "[data-testid=planting-csv]", { count: 1 }
  end

  test "the scale warning appears for every patch of an uncalibrated scene" do
    @scene.recordable.update!(width_m: nil, height_m: nil)
    get project_conception_editor_path(@design, tab: "patches")
    assert_select "[data-testid=alert-count-warning]", text: /1 Avertissement/
    assert_select "[data-testid=alert-row]", text: /Surface non calée à l'échelle — quantités non fiables\./
  end

  test "the selection panel serves composition cards and the strata cut" do
    compose_line(@cassis, quantity: 50)

    get conception_patch_path(@patch)
    assert_response :success
    assert_select "[data-testid=composition]"
    assert_select "[data-testid=strata-cut-count]", text: "1 / 7 strates remplies"
    assert_select "[data-testid=strata-cut-missing]", text: /manque : Canopée, Arborée basse, Herbacée, Couvre-sol, Grimpantes, Rhizosphère/
    assert_select "[data-strata-band=shrub] [data-specimen-ref='#{@cassis.recordable.id}']"
    assert_select "[data-testid=composition-dropzone]", text: "Dépose un specimen ici"
  end

  test "an empty composition invites the drop with the canonical empty state" do
    get conception_patch_path(@patch)
    assert_select "[data-testid=composition-dropzone]", text: "Glisse un specimen de la palette ici pour composer ce patch."
    assert_select "[data-testid=strata-cut-count]", text: "0 / 7 strates remplies"
  end

  test "palette vide : la zone de dépôt le dit au lieu d'ordonner l'impossible" do
    # Sur le PREMIER patch d'un projet neuf, « Glisse un specimen de la palette
    # ici » s'affichait alors que la palette n'a rien à glisser — une consigne
    # impossible à suivre, muette sur l'endroit d'où viennent les specimens.
    @cassis.trash!

    get conception_patch_path(@patch)
    assert_response :success
    assert_select "[data-testid=composition-dropzone]",
                  text: /La palette du projet est encore vide/
    assert_select "[data-testid=composition-no-palette-cta][href=?]",
                  project_conception_editor_path(@design, tab: "palette"), { count: 1 },
                  "l'état vide doit MENER là où le geste se trouve"
  end

  test "un specimen écarté ne compte pas comme une palette" do
    # Le repli ne regarde pas le nombre de lignes mais ce qui est encore RETENU :
    # une palette dont tout est écarté n'a rien à glisser non plus.
    @cassis.recordable.update!(status: "discarded")

    get conception_patch_path(@patch)
    assert_select "[data-testid=composition-dropzone]", text: /La palette du projet est encore vide/
  end

  # #1059 (ISC-950) — CE TEST A CHANGÉ DE VERDICT, PAS D'INTENTION.
  #
  # Il exigeait 404 sur les quatre routes de composition d'un design dont le
  # porteur du grant n'est pas membre. Depuis le 2026-09-03, ce design lui est
  # VISIBLE (droit de coordination, ISC-948) : le refus ne peut plus être « ça
  # n'existe pas », il devient « tu ne l'écris pas ». Ce que le test protège est
  # inchangé, et c'est la dernière assertion qui le dit : la ligne de composition
  # n'a pas bougé d'un plant.
  test "composition routes from another design are refused, and change nothing" do
    Membership.find_or_create_by!(user: @user, hub: @hub).update_column(:role, "member")
    autre = Project.create!(hub: @hub, name: "Fermé", kind: "design", creator: users(:two), access: "invite_only")
    autre.project_memberships.find_or_create_by!(user: users(:two))
    # #1170 — le décor est posé par le membre du chantier fermé.
    patch_ferme, item_ferme, ligne = ecrire_en_tant_que(users(:two)) do
      scene = Recording.compose!(bucket: autre, creator: users(:two), recordable: Concept.new, title: "Concept")
      pf = Recording.compose!(bucket: autre, creator: users(:two), parent: scene,
                              recordable: Patch.new(name: "Secret", vertices: [ [ 0, 0 ], [ 1, 0 ], [ 1, 1 ] ]), title: "Secret")
      it = Recording.compose!(bucket: autre, creator: users(:two),
                              recordable: PaletteItem.new(name: "Caché", strata: "shrub"), title: "Caché")
      [ pf, it, Recording.compose!(bucket: autre, creator: users(:two), parent: pf,
                                   recordable: PatchItem.new(palette_item: it.recordable, quantity: 5), title: nil) ]
    end

    assert_no_difference -> { PatchItem.count } do
      post conception_patch_items_path, params: { patch_recording_id: patch_ferme.id, palette_item_id: item_ferme.recordable.id }
      assert_not response.successful?
      patch conception_patch_item_path(ligne), params: { patch_item: { quantity: 9 } }
      assert_not response.successful?
      delete conception_patch_item_path(ligne)
      assert_not response.successful?
      patch conception_palette_item_path(item_ferme), params: { patch_recording_id: patch_ferme.id, palette_item: { status: "discarded" } }
      assert_not response.successful?
    end
    assert_equal 5, ligne.recordable.reload.quantity
    assert_equal "proposed", item_ferme.recordable.reload.status
  end
end
