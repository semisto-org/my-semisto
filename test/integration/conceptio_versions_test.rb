require "test_helper"

# 7b.4-V1 T7c (ISC-504) — les versions par les routes : sauvegarde nommée,
# timeline, renommage, restauration avec FILET (version auto d'abord),
# rôle lecteur bloqué, 404 étrangers.
class ConceptioVersionsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @design = Project.create!(hub: @hub, name: "Jardin-forêt Dupont", kind: "design", creator: @user, access: "all_access")
    @scene = Recording.compose!(bucket: @design, creator: @user,
                                recordable: Concept.new(width_m: 10, height_m: 10), title: "Concept")
    Tool.create!(project: @design, kind: "plan", root_recording: @scene, position: 99)
    @patch = Recording.compose!(bucket: @design, creator: @user, parent: @scene,
                                recordable: Patch.new(name: "Verger", vertices: [ [ 0, 0 ], [ 1, 0 ], [ 1, 1 ] ]), title: "Verger")

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "saving a version freezes the state and shows in the timeline with metrics" do
    assert_difference -> { DesignVersion.count }, 1 do
      post conception_versions_path, params: { design_id: @design.id, design_version: { name: "Première esquisse terrain", note: "Base après visite." } }
    end
    assert_equal "Version sauvegardée.", flash[:notice]
    version = DesignVersion.last
    assert_equal "named", version.kind
    assert_equal 1, version.metrics["patches"]

    get conception_versions_path(design_id: @design.id)
    assert_select "[data-testid=current-state]", text: /État courant/
    assert_select "[data-testid=version-card-#{version.recording.id}]", text: /Première esquisse terrain/
    assert_select "[data-testid=version-card-#{version.recording.id}]", text: /Nommée/
    assert_select "[data-testid=version-metrics-#{version.recording.id}]", text: "1 patches · 50 m² · 0 plants"
  end

  test "restoring nets the current state FIRST, then applies for everyone" do
    post conception_versions_path, params: { design_id: @design.id, design_version: { name: "V1" } }
    version = DesignVersion.last.recording

    @patch.recordable.update!(name: "Saccagé")
    assert_difference -> { DesignVersion.count }, 1 do # le filet auto
      post restore_conception_version_path(version)
    end
    filet = DesignVersion.order(:id).last
    assert_equal "auto", filet.kind
    assert_match(/Avant restauration/, filet.recording.title)
    assert_match(/est redevenue le plan courant/, flash[:notice])

    restored = @scene.children.active.where(recordable_type: "Patch").first
    assert_equal "Verger", restored.recordable.name
  end

  test "renaming updates the recording title" do
    post conception_versions_path, params: { design_id: @design.id, design_version: { name: "V brouillon" } }
    version = DesignVersion.last.recording
    patch conception_version_path(version), params: { design_version: { name: "Compositions validées" } }
    assert_equal "Compositions validées", version.reload.title
  end

  test "a reader can browse the timeline but never write" do
    post conception_versions_path, params: { design_id: @design.id, design_version: { name: "V1" } }
    version = DesignVersion.last.recording
    patch conception_role_path, params: { design_id: @design.id, role: "reader" }

    get conception_versions_path(design_id: @design.id)
    assert_response :success
    assert_no_difference -> { DesignVersion.count } do
      post conception_versions_path, params: { design_id: @design.id, design_version: { name: "V pirate" } }
      post restore_conception_version_path(version)
    end
  end

  # La timeline lit les versions PAR LEUR PARENT. Composée sans parent — ce que
  # l'API polymorphe permet — une version existe, occupe la corbeille, la
  # recherche et l'activité, mais aucun écran ne la montre et on ne peut plus la
  # restaurer. La garde vit donc sur la spine, pas sur le contrôleur.
  test "une version n'existe que sous la scène de son projet" do
    orpheline = Recording.new(bucket: @design, creator: @user, title: "Sans scène",
                              recordable: DesignVersion.new(kind: "named", snapshot: {}, metrics: {}))
    assert_not orpheline.save, "une version sans parent ne se compose pas"

    sous_patch = Recording.new(bucket: @design, creator: @user, parent: @patch, title: "Sous un patch",
                               recordable: DesignVersion.new(kind: "named", snapshot: {}, metrics: {}))
    assert_not sous_patch.save, "une version ne fige pas un patch"

    autre = Project.create!(hub: @hub, name: "Autre jardin", kind: "design", creator: @user, access: "all_access")
    scene_etrangere = Recording.compose!(bucket: autre, creator: @user, title: "Concept",
                                         recordable: Concept.new(width_m: 10, height_m: 10))
    croisee = Recording.new(bucket: @design, creator: @user, parent: scene_etrangere, title: "Croisée",
                            recordable: DesignVersion.new(kind: "named", snapshot: {}, metrics: {}))
    assert_not croisee.save, "une version ne fige pas la scène d'un autre projet"

    # Et le chemin normal reste ouvert.
    assert_difference -> { DesignVersion.count }, 1 do
      post conception_versions_path, params: { design_id: @design.id, design_version: { name: "Bonne version" } }
    end
    assert_equal @scene.id, Recording.where(recordable_type: "DesignVersion").last.parent_id
  end

  # #1059 (ISC-949/950) — la timeline est une LECTURE : elle s'ouvre sur un
  # chantier coordonné. Sauvegarder une version, non.
  test "versions of a coordinated design are read, never saved" do
    Membership.find_or_create_by!(user: @user, hub: @hub).update_column(:role, "member")
    autre = Project.create!(hub: @hub, name: "Fermé", kind: "design", creator: users(:two), access: "invite_only")
    autre.project_memberships.find_or_create_by!(user: users(:two))
    # La timeline se lit SUR une scène : sans outil `plan`, il n'y a rien à lire
    # et le refus ne dirait plus rien de la porte.
    # #1170 — le décor est posé par le membre du chantier fermé.
    ecrire_en_tant_que(users(:two)) { autre.install_tool!(kind: "plan", creator: users(:two)) }

    get conception_versions_path(design_id: autre.id)
    assert_response :success

    assert_no_difference -> { DesignVersion.count } do
      post conception_versions_path, params: { design_id: autre.id, name: "Version pirate" }
    end
    assert_not response.successful?
  end

  # #1089 (ISC-970→972) A RENDU CE REFUS UNIFORME, et c'est une bonne nouvelle.
  #
  # Quand #1059 a écrit cette probe, elle devait constater un écart : sur les
  # gestes du canvas — montés à plat, hors du bloc `designs` — le refus de GRANT
  # (302 vers `/`) tombait AVANT le scoping projet, là où les écrans par design
  # rendaient 404. Deux formes pour le même refus, selon la route.
  #
  # #1089 avait neutralisé le grant sur ces contrôleurs (`Conceptio::ProjectGoverned`) ;
  # la Phase 4 de l'epic #1014 (ISC-848) a retiré la cause plutôt que le symptôme —
  # ils sont sortis de la lentille (`Conception::BaseController`, sous `/conception/…`)
  # et le module a disparu avec. Le grant ne garde plus la porte, c'est le PROJET qui répond. La probe revient
  # donc à la seule réponse qui vaille — **404, ni membre ni porteur du grant,
  # partout**. C'est la question 1 de la règle écrite en tête de
  # `ConceptionEditorRole`.
  test "versions of another design are a 404 without membership nor grant" do
    etranger = User.create!(email_address: "etranger.versions@terranova.test", password: "password", full_name: "Éric Étranger")
    Membership.create!(user: etranger, hub: @hub, role: "member")
    autre = Project.create!(hub: @hub, name: "Fermé", kind: "design", creator: users(:two), access: "invite_only")

    sign_in_as etranger
    post switch_hub_path(@hub)
    get conception_versions_path(design_id: autre.id)
    assert_response :not_found
  end
end
