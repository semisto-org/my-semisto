require "test_helper"

# End-to-end web coverage for issue #27 "Public Links": authenticated members mint
# tokenised read-only links for a Document or a Message, anonymous visitors view them,
# the include-comments choice is honoured, deactivation kills the URL, and no write
# path or cross-hub leak is ever exposed through /public.
class PublicLinksWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
  end

  # ---- helpers ----------------------------------------------------------------

  def create_document(title: "Charte", body: "<div>Les règles du cercle</div>")
    post vault_documents_path(@vault), params: { document: { title: title, body: body } }
    Recording.where(recordable_type: "Document").order(:created_at).last
  end

  def create_message(title: "Bonjour", category: "Annonce", body: "<div>Salut l'équipe</div>")
    post message_board_messages_path(@board),
         params: { message: { title: title, category: category, body: body } }
    Recording.where(recordable_type: "Message").order(:created_at).last
  end

  def mint_link(recording, include_comments: false)
    assert_difference -> { PublicLink.count }, 1 do
      post public_links_path, params: { recording_id: recording.id, include_comments: include_comments ? "1" : "0" }
    end
    recording.reload.public_link
  end

  # ---- creation ---------------------------------------------------------------

  test "a member mints a public link from a Document" do
    doc = create_document
    link = mint_link(doc)
    assert link.present?
    assert link.active?
    assert_equal @user, link.creator
    assert_equal doc, link.recording
  end

  test "a member mints a public link from a Message" do
    msg = create_message
    link = mint_link(msg)
    assert link.present?
    assert_equal msg, link.recording
  end

  # ---- anonymous read-only access --------------------------------------------

  test "anonymous GET of a live token returns 200 with the read-only content" do
    doc = create_document(title: "Charte du cercle", body: "<div>Le texte du document</div>")
    link = mint_link(doc)
    sign_out

    get public_recording_path(link.token)
    assert_response :success
    assert_select "[data-testid=public-recording]"
    assert_select "h1", text: "Charte du cercle"
    assert_match "Le texte du document", response.body
  end

  test "anonymous access works for a Message too" do
    msg = create_message(title: "Réunion de juin", body: "<div>Rendez-vous lundi</div>")
    link = mint_link(msg)
    sign_out

    get public_recording_path(link.token)
    assert_response :success
    assert_select "h1", text: "Réunion de juin"
    assert_match "Rendez-vous lundi", response.body
  end

  # ---- include_comments toggle ------------------------------------------------

  test "include_comments=true surfaces the comments publicly" do
    doc = create_document
    doc.comment!(creator: @user, body: "<div>Un commentaire visible</div>")
    link = mint_link(doc, include_comments: true)
    sign_out

    get public_recording_path(link.token)
    assert_response :success
    assert_select "[data-testid=public-comments]"
    assert_match "Un commentaire visible", response.body
  end

  test "include_comments=false hides the comments publicly" do
    doc = create_document
    doc.comment!(creator: @user, body: "<div>Un commentaire caché</div>")
    link = mint_link(doc, include_comments: false)
    sign_out

    get public_recording_path(link.token)
    assert_response :success
    assert_select "[data-testid=public-comments]", count: 0
    assert_no_match(/Un commentaire caché/, response.body)
  end

  # ---- deactivation + regeneration -------------------------------------------

  test "deactivating a link makes its URL unreachable (404), reactivation restores it" do
    doc = create_document
    link = mint_link(doc)

    # deactivate via the authenticated management route
    patch public_link_path(link), params: { active: "0" }
    sign_out
    get public_recording_path(link.token)
    assert_response :not_found

    # reactivate restores access
    sign_in_as @user
    post switch_hub_path(@hub)
    patch public_link_path(link), params: { active: "1" }
    sign_out
    get public_recording_path(link.token)
    assert_response :success
  end

  test "an unknown token returns 404" do
    get public_recording_path("totally-unknown-token-xyz")
    assert_response :not_found
  end

  # ---- hub isolation ----------------------------------------------------------

  test "a token never exposes another recording nor another hub" do
    # Recording A in hub wallonie (current), with a public link.
    doc_a = create_document(title: "Doc du hub A")
    link_a = mint_link(doc_a)

    # Recording B in a DIFFERENT hub (catalunya), with its own link.
    other_hub = hubs(:catalunya)
    post switch_hub_path(other_hub)
    project_b = Project.create!(hub: other_hub, name: "Cercle CA", kind: "circle", creator: @user)
    project_b.project_memberships.create!(user: @user)
    vault_b = project_b.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    doc_b = Recording.compose!(bucket: project_b, creator: @user, parent: vault_b,
                               recordable: Document.new, title: "Doc du hub B SECRET")
    doc_b.recordable.update!(body: "<div>Contenu confidentiel du hub B</div>")

    sign_out

    # Token A resolves ONLY to recording A — never B, never B's hub content.
    get public_recording_path(link_a.token)
    assert_response :success
    assert_match "Doc du hub A", response.body
    assert_no_match(/Doc du hub B SECRET/, response.body)
    assert_no_match(/Contenu confidentiel du hub B/, response.body)
  end

  test "a member cannot mint a link for a recording outside their current hub" do
    # A recording living in catalunya while current hub is wallonie.
    other_hub = hubs(:catalunya)
    post switch_hub_path(other_hub)
    project_b = Project.create!(hub: other_hub, name: "Cercle CA", kind: "circle", creator: @user)
    project_b.project_memberships.create!(user: @user)
    vault_b = project_b.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    foreign = Recording.compose!(bucket: project_b, creator: @user, parent: vault_b,
                                 recordable: Document.new, title: "Étranger")

    # Switch back to wallonie and try to mint a link for the catalunya recording.
    post switch_hub_path(@hub)
    assert_no_difference -> { PublicLink.count } do
      post public_links_path, params: { recording_id: foreign.id }
    end
    # show_exceptions = :rescuable → in_hub miss raises RecordNotFound which is
    # rendered as a 404, not propagated to the test. Assert the 404 (no leak).
    assert_response :not_found
  end

  # ---- read-only by construction: no write path through /public ---------------

  test "the public viewer exposes no write route under /public" do
    doc = create_document
    link = mint_link(doc)
    sign_out

    # Only GET is routed for /public/:token. Under show_exceptions = :rescuable a
    # routing miss is rendered as a 404 rather than raised — assert the 404.
    %i[post put patch delete].each do |verb|
      process(verb, public_recording_path(link.token))
      assert_response :not_found, "#{verb.upcase} must not be routed under /public"
    end
  end

  test "the public controller does not inherit the authenticated stack" do
    refute Public::BaseController.ancestors.include?(ApplicationController),
           "Public::BaseController must not inherit ApplicationController (no auth/tenancy)"
    assert Public::BaseController.ancestors.include?(ActionController::Base)
  end

  # ── L'offre et la capacité doivent dire la même chose ──────────────────────

  # Quatre écrans montaient « Obtenir un lien public » alors que le rendu public
  # ne connaît que Document et Message. Sur un téléversement ou un lien cloud, le
  # bouton créait bien un lien — et l'URL envoyée à quelqu'un d'extérieur
  # répondait 404. La promesse se rompait chez le destinataire, jamais chez
  # l'auteur : personne ne pouvait le voir depuis l'application.
  #
  # Le lien cloud est construit dans une session Academy : sa page v1 redirige vers l'app React
  # pour tout autre projet, et reste servie pour une session Academy (écrans React clés par la
  # session). Côté React : `api_gestes_de_l_element_test.rb`.
  test "un type que le visiteur ne sait pas lire ne propose pas de lien public" do
    session = Project.create!(hub: @hub, name: "Session de taille", kind: "academy", creator: @user)
    session.project_memberships.create!(user: @user)
    coffre = session.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
    rec = Recording.compose!(bucket: session, creator: @user, parent: coffre,
                             recordable: CloudLink.new(url: "https://drive.example/x"),
                             title: "Le tableur")

    get cloud_link_path(rec)
    assert_response :success
    assert_select "[data-testid=public-link-control]", 0,
      "ne pas proposer un partage dont l'URL répondra 404 à celui qui la reçoit"
  end

  test "un document, lui, le propose toujours" do
    rec = create_document
    # La page d'un document est celle de l'app React (#294) : elle offre le partage quand les gestes de
    # l'élément le disent `shareable` (`GestesDeLElement.test.tsx` lit ce champ).
    get "/api/v1/recordings/#{rec.id}/gestures"
    assert_response :success
    assert JSON.parse(response.body)["shareable"]
  end

  # Filet : si le rendu public apprend un type, le bouton doit apparaître tout
  # seul — c'est pour ça que la vue lit la liste à la source au lieu de la copier.
  test "la liste des types partageables n'existe qu'à un seul endroit" do
    assert_equal %w[Document Message ScheduleEntry], Public::RecordingsController::VIEWABLE_TYPES
    refute_match "VIEWABLE_TYPES = ", File.read(Rails.root.join("app/views/public_links/_control.html.erb")),
      "la vue doit LIRE la liste, pas en tenir une copie"
  end
end
