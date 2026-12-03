require "test_helper"

# 7b.4-V1 T7a (ISC-501) — les commentaires ancrés au plan : pose, fil de
# réponses SPINE (CommentsController standard), résoudre/rouvrir (retiré du
# plan, conservé aux archives), panneau filtré, page canonique, API.
class ConceptioAnnotationsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @design = Project.create!(hub: @hub, name: "Jardin-forêt Dupont", kind: "design", creator: @user, access: "all_access")
    @scene = Recording.compose!(bucket: @design, creator: @user, recordable: Concept.new, title: "Concept")
    Tool.create!(project: @design, kind: "plan", root_recording: @scene, position: 99)

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def compose_annotation(body: "Le châtaignier ira là ?", x: 0.3, y: 0.4, resolved: false)
    Recording.compose!(bucket: @design, creator: @user, parent: @scene,
                       recordable: Annotation.new(body:, x:, y:, resolved:), title: nil)
  end

  test "the comment tool anchors a thread and reopens the editor on it" do
    assert_difference -> { Annotation.count }, 1 do
      post conception_annotations_path, params: { concept_id: @scene.id, annotation: { body: "Sol acide ici ?", x: "0.42", y: "0.31" } }
    end
    rec = Annotation.last.recording
    assert_equal @scene.id, rec.parent_id
    assert_redirected_to project_conception_editor_path(@design, annotation: rec.id)

    follow_redirect!
    assert_select "[data-annotation-id='#{rec.id}']" # l'épingle est sur le plan
    # #1384 (ISC-1486) — le bouton n'est plus qu'une icône : le compte se lit
    # dans son nom accessible, et en pastille sur l'icône.
    assert_select "[data-testid=annotations-button][aria-label=?]", "Commentaires · 1"
    assert_select "[data-testid=annotations-button] [data-testid=annotations-count]", text: "1"
  end

  test "the thread panel serves body, spine replies and the reply composer" do
    rec = compose_annotation
    rec.comment!(creator: @user, body: "Oui, l'analyse le confirme.", mentioned: [])

    get conception_annotation_path(rec)
    assert_response :success
    assert_select "[data-testid=annotation-body]", text: "Le châtaignier ira là ?"
    assert_select "[data-testid=comment]", text: /l'analyse le confirme/
    assert_select "form[action=?]", annotation_comments_path(rec)

    # Une réponse passe par le CommentsController STANDARD (spine, mentions
    # héritées) et revient à la page canonique → l'éditeur, fil ouvert.
    assert_difference -> { Comment.count }, 1 do
      post annotation_comments_path(rec), params: { comment: { body: "On plante en novembre." } }
    end
    assert_redirected_to annotation_path(rec)
    follow_redirect!
    assert_redirected_to project_conception_editor_path(@design, annotation: rec.id)
  end

  test "resolving removes the pin from the plan, keeps the archives, reopening restores" do
    rec = compose_annotation

    patch conception_annotation_path(rec), params: { annotation: { resolved: "true" } }
    assert_redirected_to project_conception_editor_path(@design, annotation: nil)
    assert rec.recordable.reload.resolved?
    assert_equal "Fil résolu : masqué du plan, conservé aux archives.", flash[:notice]

    follow_redirect!
    assert_select "[data-annotation-id='#{rec.id}']", count: 0 # retiré du plan

    get conception_annotations_path(design_id: @design.id, filter: "resolved")
    assert_select "[data-testid=annotation-row-#{rec.id}]"

    patch conception_annotation_path(rec), params: { annotation: { resolved: "false" } }
    assert_not rec.recordable.reload.resolved?
    assert_equal "Fil rouvert : de retour sur le plan.", flash[:notice]
  end

  test "the panel filters open, resolved and mine" do
    open_rec = compose_annotation(body: "Ouvert")
    compose_annotation(body: "Résolu", resolved: true)
    autre = Recording.compose!(bucket: @design, creator: users(:two), parent: @scene,
                               recordable: Annotation.new(body: "D'un autre", x: 0.5, y: 0.5), title: nil)

    get conception_annotations_path(design_id: @design.id)
    assert_select "[data-testid^=annotation-row-]", count: 2 # les ouverts
    assert_select "[data-testid=annotation-row-#{open_rec.id}][data-annotation-x='0.3']"

    get conception_annotations_path(design_id: @design.id, filter: "mine")
    assert_select "[data-testid^=annotation-row-]", count: 2
    assert_select "[data-testid=annotation-row-#{autre.id}]", count: 0
  end

  test "the canonical page and the API serve the annotation like any recordable" do
    rec = compose_annotation
    get annotation_path(rec)
    assert_redirected_to project_conception_editor_path(@design, annotation: rec.id)

    # L'API polymorphe la sert par construction (ISC-510).
    token = ApiToken.create!(user: @user, hub: @hub, name: "t", scopes: [ "projecto" ])
    get "/api/v1/recordings/#{rec.id}", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :success
    assert_equal "Le châtaignier ira là ?", response.parsed_body.dig("recording", "annotation", "body")
  end

  # #1059 (ISC-949/950) — CE TEST A CHANGÉ DE VERDICT, PAS D'INTENTION.
  #
  # Il exigeait 404 sur un design dont le porteur du grant n'est pas membre.
  # Depuis le 2026-09-03 ce design lui est VISIBLE (droit de coordination) : il
  # lit le fil, il ne l'écrit pas. `Conceptio::AnnotationsController` était l'un
  # des deux trous d'écriture que l'issue nommait — ici, il est bouché.
  test "annotations of a coordinated design are read, never written" do
    Membership.find_or_create_by!(user: @user, hub: @hub).update_column(:role, "member")
    autre = Project.create!(hub: @hub, name: "Fermé", kind: "design", creator: users(:two), access: "invite_only")
    autre.project_memberships.find_or_create_by!(user: users(:two))
    # #1170 — le décor est écrit par son membre ; la personne connectée ne l'est
    # pas, et c'est précisément la question du banc.
    scene, rec = ecrire_en_tant_que(users(:two)) do
      s = Recording.compose!(bucket: autre, creator: users(:two), recordable: Concept.new, title: "Concept")
      [ s, Recording.compose!(bucket: autre, creator: users(:two), parent: s,
                              recordable: Annotation.new(body: "Secret", x: 0.5, y: 0.5), title: nil) ]
    end

    get conception_annotation_path(rec)
    assert_response :success

    assert_no_difference -> { Annotation.count } do
      patch conception_annotation_path(rec), params: { annotation: { resolved: "true" } }
      assert_not response.successful?
      post conception_annotations_path, params: { concept_id: scene.id, annotation: { body: "Piraté", x: 0.1, y: 0.1 } }
      assert_not response.successful?
    end
    assert_not rec.recordable.reload.resolved?, "résoudre le fil d'un autre reste refusé"
    assert_equal I18n.t("conceptio.editor.roles.coordination_read_only"), flash[:alert]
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
  test "ni membre ni porteur du grant, les annotations sont un 404" do
    etranger = User.create!(email_address: "etranger.annot@terranova.test", password: "password", full_name: "Éric Étranger")
    Membership.create!(user: etranger, hub: @hub, role: "member")
    autre = Project.create!(hub: @hub, name: "Fermé", kind: "design", creator: users(:two), access: "invite_only")
    scene = Recording.compose!(bucket: autre, creator: users(:two), recordable: Concept.new, title: "Concept")
    rec = Recording.compose!(bucket: autre, creator: users(:two), parent: scene,
                             recordable: Annotation.new(body: "Secret", x: 0.5, y: 0.5), title: nil)

    sign_in_as etranger
    post switch_hub_path(@hub)
    get conception_annotation_path(rec)
    assert_response :not_found
  end
end
